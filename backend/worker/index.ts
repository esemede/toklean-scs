/**
 * Backend del marketplace como Cloudflare Worker (plan gratuito). Mismo núcleo que `src/server.ts` (Node):
 *  - `fetch`: la API pública (catálogo, pedidos, subidas firmadas). Lee el índice desde D1 con una caché de pocos segundos.
 *  - `scheduled` (cron cada minuto): indexa los bloques nuevos, descarga la metadata pendiente y, si hay keeper,
 *    libera pedidos vencidos y empuja los fondos a sus dueños.
 */
import { createPublicClient, createWalletClient, http, type PublicClient } from 'viem';
import { privateKeyToAccount } from 'viem/accounts';
import { viemCommunityChain } from '../src/community/chain.ts';
import { alertLine, decodeAll, isAlert } from '../src/community/events.ts';
import { CommunityService } from '../src/community/service.ts';
import { createApi } from '../src/api/router.ts';
import { RateLimiter } from '../src/auth.ts';
import { viemChainReader, type ChainReader } from '../src/indexer/chain.ts';
import { Indexer } from '../src/indexer/indexer.ts';
import { keeperTick, viemTxSender, type TxSender } from '../src/keeper.ts';
import { viemRawLogReader } from '../src/logs/chain.ts';
import { LogIndex } from '../src/logs/log-index.ts';
import { MapService } from '../src/map/service.ts';
import { createJsonFetcher } from '../src/metadata/fetch.ts';
import type { ObjectStore, StoredObject } from '../src/metadata/object-store.ts';
import { PinataStore } from '../src/metadata/pinata.ts';
import type { UriPolicy } from '../src/metadata/uri.ts';
import { D1LogStore } from './d1-log-store.ts';
import { D1MapStore } from './d1-map-store.ts';
import { D1SnapshotStore } from './d1-snapshot.ts';
import { D1VaultStore } from './d1-vault-store.ts';
import { viemVaultChain } from '../src/vault/chain.ts';
import { readConfig, type Env } from './env.ts';
import { tradeCipher } from '../src/channel/key.ts';
import { maintain } from '../src/channel/maintenance.ts';
import { viemTradeChain } from '../src/compraventa/chain.ts';
import { viemP2PReader } from '../src/p2p/chain.ts';
import { P2PIndexer, type P2PState } from '../src/p2p/indexer.ts';
import type { IndexState } from '../src/types.ts';
import { D1ChannelStore } from './d1-channel-store.ts';
import { D1IndexStore } from './d1-index-store.ts';
import { D1ModerationStore } from './d1-moderation-store.ts';

/** Cuánto tiempo puede reutilizarse el índice leído desde D1 antes de releerlo. */
const REFRESH_MS = 15_000;

interface App {
  indexer: Indexer;
  api: ReturnType<typeof createApi>;
  chain: ChainReader;
  tx?: TxSender;
  logIndex?: LogIndex;
  keeper: { release: boolean; withdraw: boolean };
  loadedAt: number;
  p2p?: P2PIndexer;
  maintenance?: () => Promise<void>;
}

/** Sin Pinata no hay dónde guardar archivos: las subidas responden error en vez de perderse. */
const unavailableStore: ObjectStore = {
  durable: false,
  async put(): Promise<StoredObject> {
    throw new Error('almacenamiento de archivos no configurado (falta el secreto PINATA_JWT)');
  },
  async get() {
    return null;
  },
};

/** Una instancia por isolate: las peticiones y el cron que caen en el mismo isolate comparten el índice en memoria. */
let app: App | undefined;

function build(env: Env): App {
  const cfg = readConfig(env);
  const client: PublicClient = createPublicClient({ transport: http(cfg.rpcUrl, { batch: true }) });
  const cv = !!cfg.legacy;
  const chain = viemChainReader(client, cfg.deployment, cv, cfg.legacy?.ProductNFT);
  // En Workers las URIs http sólo son propias del backend en desarrollo; los archivos viven en IPFS.
  const policy: UriPolicy = { gateway: cfg.gateway, fetchGateways: cfg.fetchGateways, baseUrl: 'https://backend.invalid', allowedHosts: cfg.allowedHosts };
  const indexer = new Indexer({
    chain,
    chainId: cfg.deployment.chainId,
    startBlock: cfg.deployment.marketplaceStartBlock,
    // La compraventa usa filas propias: los ids de la V1 no se mezclan y volver atrás no pierde nada.
    snapshots: cv
      ? new D1IndexStore<IndexState>(env.DB, `compraventa:${cfg.deployment.ToKleanCatalog.toLowerCase()}`, ['merchants', 'listings', 'orders'])
      : new D1SnapshotStore(env.DB),
    compraventa: cv,
    fetchJson: createJsonFetcher({ policy }),
    policy,
    confirmations: cfg.confirmations,
    maxChunksPerRun: cfg.maxChunksPerRun,
    maxEnrichPerRun: cfg.maxEnrichPerRun,
    log: (m) => console.log(m),
  });

  let tx: TxSender | undefined;
  if (cfg.keeperKey) {
    const wallet = createWalletClient({ account: privateKeyToAccount(cfg.keeperKey), transport: http(cfg.rpcUrl, { batch: true }) });
    tx = viemTxSender(client, wallet, cfg.deployment.ToKleanMarketplace, false);
  }

  const d = cfg.deployment;
  const community = d.RuleBook && d.ImpactLedger ? { ruleBook: d.RuleBook, impactLedger: d.ImpactLedger } : undefined;
  const logIndex = cfg.logs
    ? new LogIndex({
        reader: viemRawLogReader(client, cfg.logs.addresses),
        store: new D1LogStore(env.DB),
        startBlock: cfg.logs.startBlock,
        addresses: cfg.logs.addresses,
        confirmations: cfg.confirmations,
        maxChunksPerRun: cfg.maxChunksPerRun,
        log: (m) => console.log(m),
        // Alertas: líneas "ALERT ..." en los logs del Worker (wrangler tail / Workers Logs) para eventos sensibles.
        onNewLogs: community ? (logs) => decodeAll(logs, community).filter(isAlert).forEach((e) => console.log(alertLine(e))) : undefined,
      })
    : undefined;
  const communityService =
    community && logIndex
      ? new CommunityService({ addresses: community, startBlock: d.communityStartBlock, logs: logIndex, chain: viemCommunityChain(client, community.ruleBook, community.impactLedger) })
      : undefined;

  const p2pAddress = d.P2PEscrow;
  const p2p = p2pAddress
    ? new P2PIndexer({
        reader: viemP2PReader(client, p2pAddress),
        chainId: d.chainId,
        startBlock: d.p2pStartBlock!,
        store: new D1IndexStore<P2PState>(env.DB, `p2p:${p2pAddress.toLowerCase()}`, ['offers', 'trades']),
        confirmations: cfg.confirmations,
        maxChunksPerRun: cfg.maxChunksPerRun,
        log: (m) => console.log(m),
      })
    : undefined;
  const moderationStore = new D1ModerationStore(env.DB);
  const channel =
    cv || p2p
      ? { chain: viemTradeChain(client, d, cv), store: new D1ChannelStore(env.DB), cipher: tradeCipher(cfg.tradeDataKey, cfg.tradeDataKeyPrevious, cfg.vaultKey) }
      : undefined;
  const maintenance = channel
    ? () =>
        maintain({
          chain: channel.chain,
          store: channel.store,
          moderation: cv ? moderationStore : undefined,
          orders: cv ? { chainId: d.chainId, contract: d.ToKleanMarketplace.toLowerCase() } : undefined,
          trades: p2pAddress ? { chainId: d.chainId, contract: p2pAddress.toLowerCase() } : undefined,
          indexer,
          p2p,
          now: Math.floor(Date.now() / 1000),
        })
    : undefined;

  const api = createApi({
    p2p,
    channel,
    compraventa: cfg.legacy ? { legacy: cfg.legacy, moderation: moderationStore, vaultChain: viemVaultChain(client, d) } : undefined,
    indexer,
    chain,
    store: cfg.pinataJwt ? new PinataStore(cfg.pinataJwt, fetch, cfg.pinataApiUrl) : unavailableStore,
    deployment: cfg.deployment,
    policy,
    corsOrigins: cfg.corsOrigins,
    hiddenAccounts: cfg.hiddenAccounts,
    uploadsPerHour: cfg.uploadsPerHour,
    logs: logIndex,
    community: communityService,
    map: new MapService({ store: new D1MapStore(env.DB), regions: cfg.mapRegions, log: (m) => console.log(m) }),
    private: { chain: viemVaultChain(client, cfg.legacy ?? d), store: new D1VaultStore(env.DB), vaultKey: cfg.vaultKey, vaultKeyPrevious: cfg.vaultKeyPrevious },
    // Límite de subidas por isolate (no global): suficiente para frenar abusos simples.
    now: () => Math.floor(Date.now() / 1000),
  });
  return { indexer, api, chain, tx, logIndex, p2p, maintenance, keeper: { release: cfg.keeperAutoRelease, withdraw: cfg.keeperAutoWithdraw }, loadedAt: 0 };
}

async function getApp(env: Env): Promise<App> {
  if (!app) app = build(env);
  return app;
}

/** Recarga el índice si quedó viejo (otra instancia pudo indexar) y no hay una sincronización en curso aquí. */
async function fresh(a: App): Promise<void> {
  if (a.indexer.busy || Date.now() - a.loadedAt < REFRESH_MS) return;
  await a.indexer.init();
  if (a.p2p && !a.p2p.busy) await a.p2p.init();
  a.loadedAt = Date.now();
}

/** Índice del marketplace (y keeper). */
async function indexMarketplace(a: App): Promise<void> {
  // Partimos del estado guardado (por si la API lo actualizó desde otra instancia) antes de indexar.
  await a.indexer.init();
  a.loadedAt = Date.now();
  const r = await a.indexer.sync();
  console.log(`indexado hasta ${r.to} (cabeza ${r.head}, ${r.events} eventos)`);

  if (a.tx && a.indexer.ready && (a.keeper.release || a.keeper.withdraw)) {
    const report = await keeperTick({
      indexer: a.indexer,
      chain: a.chain,
      tx: a.tx,
      autoRelease: a.keeper.release,
      autoWithdraw: a.keeper.withdraw,
      maxActions: 5,
      log: (m) => console.log(m),
    });
    for (const e of report.errors) console.log(`keeper: ${e}`);
    if (report.released.length || report.withdrawn.length) await a.indexer.persist();
  }
}

/** Cada parte corre aunque la otra falle (un RPC que falla en una no debe frenar a la otra); los errores se relanzan al final. */
async function tick(env: Env): Promise<void> {
  const a = await getApp(env);
  const errors: unknown[] = [];
  const run = async (name: string, job: () => Promise<void>) => {
    try {
      await job();
    } catch (e) {
      console.log(`ALERT ${name}: error ${e instanceof Error ? e.message : String(e)}`);
      errors.push(e);
    }
  };
  await run('marketplace', () => indexMarketplace(a));
  if (a.logIndex) {
    const logIndex = a.logIndex;
    await run('logs', async () => {
      const r = await logIndex.sync();
      console.log(`logs indexados hasta ${r.to} (cabeza ${r.head}, ${r.logs} nuevos)`);
    });
  }
  if (a.p2p) {
    const p2p = a.p2p;
    await run('p2p', async () => {
      if (!p2p.busy) await p2p.init();
      const r = await p2p.sync();
      console.log(`p2p indexado hasta ${r.to} (cabeza ${r.head})`);
    });
  }
  if (a.maintenance) await run('retención', a.maintenance);
  if (errors.length > 0) throw new AggregateError(errors, `${errors.length} tarea(s) del cron fallaron`);
}

export default {
  async fetch(req: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const a = await getApp(env);
    await fresh(a);
    return a.api(req, ctx);
  },

  async scheduled(_event: ScheduledController, env: Env, ctx: ExecutionContext): Promise<void> {
    ctx.waitUntil(tick(env));
  },
};

export { RateLimiter };
