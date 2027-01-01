import type { IndexState } from '../types.ts';
import type { Address } from 'viem';
import { z } from 'zod';
import { RateLimiter } from '../auth.ts';
import { CommunityService } from '../community/service.ts';
import type { Deployment } from '../deployment-schema.ts';
import type { ChainReader } from '../indexer/chain.ts';
import type { Indexer } from '../indexer/indexer.ts';
import type { LogsSource } from '../logs/types.ts';
import type { MapService } from '../map/service.ts';
import { CATEGORIES, ENERGY_SOURCES } from '../metadata/schema.ts';
import type { ObjectStore } from '../metadata/object-store.ts';
import { resolveUri, type UriPolicy } from '../metadata/uri.ts';
import { PAYMENT_SYMBOLS } from '../types.ts';
import { toListingDto, toOrderDto, toSellerDto } from './dto.ts';
import { ApiError, corsHeaders, errorResponse, json, readBody } from './http.ts';
import { privateRoutes, type PrivateOptions } from './private.ts';
import { signedRequests } from './signed.ts';
import { channelRoutes } from '../channel/routes.ts';
import { indexHistory, usedCommitments } from '../channel/maintenance.ts';
import type { ChannelStore } from '../channel/store.ts';
import type { TradeCipher } from '../channel/crypto.ts';
import { admission, moderationOf, publicState, sellerReputation, type ModerationState } from '../compraventa/catalog.ts';
import type { TradeChain } from '../compraventa/chain.ts';
import { moderationState, type ModerationStore } from '../compraventa/moderation-store.ts';
import { moderationRoutes } from '../compraventa/routes.ts';
import type { P2PIndexer } from '../p2p/indexer.ts';
import { p2pRoutes } from '../p2p/routes.ts';
import { RULES_VERSION } from '../metadata/schema.ts';
import { listingsQuery, ordersQuery, searchListings } from './query.ts';
import { MAX_MEDIA_BYTES, MAX_METADATA_BYTES, MEDIA_TYPES, uploadMedia, uploadMetadata, type UploadDeps } from './upload.ts';

export interface ApiDeps {
  indexer: Indexer;
  chain: ChainReader;
  store: ObjectStore;
  deployment: Deployment;
  policy: UriPolicy;
  corsOrigins: string[];
  uploadsPerHour: number;
  /**
   * Cuentas cuyas publicaciones, comercio y pedidos no salen en los listados ni en las métricas (cuentas de prueba).
   * Tampoco entran en el ranking de comunidad.
   * Solo es presentación: la cadena no cambia y las consultas por id o por cuenta siguen respondiendo.
   */
  hiddenAccounts?: string[];
  /** Índice de logs crudos (sólo en el Worker). Sin él, `/v1/logs` responde 404. */
  logs?: LogsSource;
  /** Fase comunidad (RuleBook + ImpactLedger). Sin ella, `/v1/community/*` responde 404. */
  community?: CommunityService;
  /** Bóveda del QR y revisiones. Sin ella, `/v1/vault` y `/v1/reviews` responden 404. */
  private?: PrivateOptions;
  /** Mapa de reciclaje. Sin él, `/v1/map/*` responde 404. */
  map?: MapService;
  now?: () => number;
  /**
   * Compraventa activa: `deployment`, `indexer` y `chain` son los de los contratos nuevos. `legacy` es la V1, cuyos QR
   * siguen reclamándose (bóveda sin `?contract=`, con `private.chain` leyendo la V1).
   */
  compraventa?: {
    legacy: Deployment;
    moderation: ModerationStore;
    /** Lecturas de la bóveda sobre los contratos nuevos. */
    vaultChain: PrivateOptions['chain'];
  };
  p2p?: P2PIndexer;
  /** Canal privado y banco simulado (requiere `compraventa` o `p2p`). */
  channel?: { chain: TradeChain; store: ChannelStore; cipher: TradeCipher | null };
}

const address = z.string().regex(/^0x[0-9a-fA-F]{40}$/);

const communityQuery = z.object({
  limit: z.coerce.number().int().min(1).max(200).default(50),
  producer: address.optional(),
  attester: address.optional(),
  passportId: z.string().regex(/^\d{1,30}$/).optional(),
});

const coordinate = (max: number) => z.string().trim().min(1).transform(Number).pipe(z.number().min(-max).max(max));
const mapQuery = z.object({ lat: coordinate(90), lon: coordinate(180) });

const MAX_LOGS_LIMIT = 5000;
const logsQuery = z.object({ address: address.optional(), limit: z.coerce.number().int().min(1).max(MAX_LOGS_LIMIT).default(2000) });

/** Contexto de ejecución de Workers (en Node no se pasa). */
export interface RequestContext {
  waitUntil(job: Promise<unknown>): void;
}

/** Handler Fetch-API (sirve en Node, Workers, Bun o Deno). */
export function createApi(deps: ApiDeps): (req: Request, ctx?: RequestContext) => Promise<Response> {
  const now = deps.now ?? (() => Math.floor(Date.now() / 1000));
  const hidden = new Set((deps.hiddenAccounts ?? []).map((a) => a.toLowerCase()));
  const shown = (a: string) => !hidden.has(a.toLowerCase());
  /** Estado sin las cuentas ocultas, para listados y métricas. */
  const visible = (s: IndexState): IndexState =>
    hidden.size === 0
      ? s
      : {
          ...s,
          listings: Object.fromEntries(Object.entries(s.listings).filter(([, l]) => shown(l.seller))),
          merchants: Object.fromEntries(Object.entries(s.merchants).filter(([, m]) => shown(m.address))),
          orders: Object.fromEntries(Object.entries(s.orders).filter(([, o]) => shown(o.seller) && shown(o.buyer))),
        };
  const upload: UploadDeps = {
    indexer: deps.indexer,
    chain: deps.chain,
    store: deps.store,
    policy: deps.policy,
    // Holgado respecto a la cuota por cuenta: varias personas pueden compartir una misma conexión.
    perIp: new RateLimiter(deps.uploadsPerHour * 3),
    perIpInvalid: new RateLimiter(deps.uploadsPerHour * 3),
    perAddress: new RateLimiter(deps.uploadsPerHour),
    global: new RateLimiter(deps.uploadsPerHour * 20),
    now,
  };

  const cv = deps.compraventa;
  upload.compraventa = !!cv;
  const vaultRoutes = (options: PrivateOptions, d: Deployment) =>
    privateRoutes({ ...options, indexer: deps.indexer, policy: deps.policy, chainId: deps.deployment.chainId, productNft: d.ProductNFT, catalog: deps.deployment.ToKleanCatalog, hidden, now });
  const extra = deps.private ? vaultRoutes(deps.private, cv ? cv.legacy : deps.deployment) : undefined;
  const extraNew = deps.private && cv ? vaultRoutes({ ...deps.private, chain: cv.vaultChain }, deps.deployment) : undefined;

  const chainId = deps.deployment.chainId;
  const ordersScope = cv ? { chainId, contract: deps.deployment.ToKleanMarketplace.toLowerCase() } : undefined;
  const p2pAddress = deps.deployment.P2PEscrow?.toLowerCase();
  const tradesScope = deps.p2p && p2pAddress ? { chainId, contract: p2pAddress } : undefined;
  const listingsScope = { chainId, contract: deps.deployment.ToKleanCatalog?.toLowerCase() ?? '' };
  const channel = deps.channel;
  const authorize = channel
    ? signedRequests({
        chainId,
        now,
        useNonce: (id, expires, t) => channel.store.useNonce(id, expires, t),
        verifySignature: (a, m, s) => channel.chain.verifySignature(a, m, s),
      })
    : undefined;
  const moderation = cv && channel && authorize ? moderationRoutes({ indexer: deps.indexer, chain: channel.chain, store: cv.moderation, scope: listingsScope, authorize, now, fingerprint: channel.cipher ? (a) => channel.cipher!.fingerprint(a) : undefined }) : undefined;
  const privateData = channel && authorize ? channelRoutes({ ...channel, orders: ordersScope, trades: tradesScope, authorize, now, history: indexHistory(deps.indexer, deps.p2p), usedCommitments: () => usedCommitments(deps.p2p) }) : undefined;
  const p2p =
    deps.p2p && p2pAddress
      ? p2pRoutes({ indexer: deps.p2p, contract: p2pAddress, hidden, now, suspended: (a) => !!cv && deps.indexer.state.merchants[a.toLowerCase()]?.status === 'suspended' })
      : undefined;

  const loadModeration = () => moderationState(cv!.moderation, listingsScope);
  /** Publicación con los campos de la compraventa (admisión y moderación). */
  const listingDto = (l: IndexState['listings'][string], m: ModerationState | undefined) => ({
    ...toListingDto(l, deps.indexer.state, deps.policy),
    ...(m ? { admission: admission(l), moderation: moderationOf(l, m) } : {}),
  });

  async function route(req: Request, url: URL, ctx?: RequestContext): Promise<Response> {
    const { state } = deps.indexer;
    const path = url.pathname.replace(/\/+$/, '') || '/';
    const params = Object.fromEntries(url.searchParams);
    const method = req.method;
    const cache = 'public, max-age=5, stale-while-revalidate=30';

    if (method === 'GET' && path === '/health') {
      const lag = Math.max(0, deps.indexer.head - state.lastBlock);
      return json({
        ok: true,
        ready: deps.indexer.ready,
        chainId: state.chainId,
        lastBlock: state.lastBlock,
        head: deps.indexer.head,
        lagBlocks: lag,
        listings: Object.keys(state.listings).length,
        orders: Object.keys(state.orders).length,
        merchants: Object.keys(state.merchants).length,
        ...(deps.p2p ? { p2p: { ready: deps.p2p.ready, lastBlock: deps.p2p.state.lastBlock } } : {}),
      });
    }

    if (method === 'GET' && path === '/v1/config') {
      const features = extra?.features ?? { vault: false, reviews: false };
      return json(
        {
          chainId: deps.deployment.chainId,
          ...(cv
            ? {
                legacy: {
                  registry: cv.legacy.ToKleanMerchantRegistry,
                  catalog: cv.legacy.ToKleanCatalog,
                  marketplace: cv.legacy.ToKleanMarketplace,
                  ...(cv.legacy.ProductNFT ? { productNFT: cv.legacy.ProductNFT } : {}),
                },
                compraventa: { schema: 'toklean.listing/2', rulesVersion: RULES_VERSION },
              }
            : {}),
          contracts: {
            token: deps.deployment.ToKleanToken,
            products: deps.deployment.CircularProductNFT,
            registry: deps.deployment.ToKleanMerchantRegistry,
            catalog: deps.deployment.ToKleanCatalog,
            marketplace: deps.deployment.ToKleanMarketplace,
            ...(deps.deployment.ProductNFT ? { productNFT: deps.deployment.ProductNFT } : {}),
            ...(cv && deps.deployment.ProductImpact ? { productImpact: deps.deployment.ProductImpact } : {}),
            ...(p2p ? { p2p: deps.deployment.P2PEscrow } : {}),
            ...(deps.community ? { ruleBook: deps.community.deps.addresses.ruleBook, impactLedger: deps.community.deps.addresses.impactLedger } : {}),
          },
          ...(deps.community?.deps.startBlock !== undefined ? { communityStartBlock: deps.community.deps.startBlock } : {}),
          paymentTokens: PAYMENT_SYMBOLS,
          categories: CATEGORIES,
          energySources: ENERGY_SOURCES,
          features: cv || p2p ? { ...features, compraventa: !!cv, p2p: !!p2p, privateChannel: !!channel?.cipher } : features,
          uploads: { maxMediaBytes: MAX_MEDIA_BYTES, mediaTypes: MEDIA_TYPES, maxMetadataBytes: MAX_METADATA_BYTES, durable: deps.store.durable },
        },
        {},
        cache,
      );
    }

    if (extra && (path.startsWith('/v1/vault/') || path === '/v1/reviews' || path.startsWith('/v1/reviews/'))) {
      // Bóveda: sin `contract` es la V1. Revisiones: siempre el catálogo activo.
      const wantsNew = !path.startsWith('/v1/vault/') || (!!params.contract && params.contract.toLowerCase() === deps.deployment.ProductNFT?.toLowerCase());
      const res = await ((wantsNew && extraNew) || extra).handle(req, path, params);
      if (res) return res;
    }

    if (moderation) {
      const res = await moderation(req, path, params);
      if (res) return res;
    }
    if (privateData) {
      const res = await privateData(req, path);
      if (res) return res;
    }
    if (p2p) {
      const res = p2p(req, path, params);
      if (res) return res;
    }

    if (method === 'GET' && path === '/v1/map/points') {
      if (!deps.map) throw new ApiError(404, 'not_found', 'Este backend no sirve el mapa');
      const q = mapQuery.parse(params);
      const body = await deps.map.points(q.lat, q.lon, req.headers.get('cf-connecting-ip'));
      return json(body, {}, body.stale ? 'public, max-age=60' : 'public, max-age=300');
    }

    if (method === 'GET' && path === '/v1/map/stats') {
      if (!deps.map) throw new ApiError(404, 'not_found', 'Este backend no sirve el mapa');
      return json(await deps.map.stats(), {}, 'public, max-age=3600');
    }

    if (method === 'GET' && path === '/v1/logs') {
      if (!deps.logs) throw new ApiError(404, 'not_found', 'Este backend no indexa logs');
      const q = logsQuery.parse(params);
      return json(await deps.logs.page({ address: q.address, limit: q.limit }), {}, cache);
    }

    if (method === 'GET' && path.startsWith('/v1/community/')) {
      const c = deps.community;
      if (!c) throw new ApiError(404, 'not_found', 'Este backend no indexa la fase comunidad');
      const q = communityQuery.parse(params);
      const meta = (d: { lastBlock: number; truncated: boolean }) => ({ lastBlock: d.lastBlock, truncated: d.truncated });

      // Reglas vigentes: se leen del contrato (autoritativo), con el URI del documento que sólo vive en el evento.
      if (path === '/v1/community/rules') {
        const [rules, d] = await Promise.all([c.readRules(20), c.data()]);
        const uris = new Map(d.events.filter((e) => e.name === 'RulesPublished').map((e) => [e.args.version, e.args.uri]));
        return json(
          { activeVersion: rules.active, versionCount: rules.count, versions: rules.versions.map((v) => ({ ...v, uri: uris.get(String(v.version)) ?? null, active: v.version === rules.active })) },
          {},
          cache,
        );
      }

      if (path === '/v1/community/ranking') {
        const d = await c.data();
        // Las cuentas ocultas salen antes de ordenar, para que las posiciones queden correlativas.
        const events = d.events.filter((e) => e.name !== 'Finalized' || shown(e.args.producer!));
        return json({ items: CommunityService.ranking(events, q.limit), ...meta(d) }, {}, cache);
      }

      // Puntos por cuenta: el total finalizado se lee del contrato; el detalle sale de los eventos.
      const pts = /^\/v1\/community\/points\/(0x[0-9a-fA-F]{40})$/.exec(path);
      if (pts) {
        const addr = pts[1] as Address;
        const key = addr.toLowerCase();
        const [points, d] = await Promise.all([c.readPoints(addr), c.data()]);
        const mine = d.events.filter((e) => e.name === 'Finalized' && e.args.producer?.toLowerCase() === key);
        const claimed = d.events.filter((e) => e.name === 'RecClaimed' && e.args.producer?.toLowerCase() === key);
        const sum = (xs: typeof mine, k: string) => xs.reduce((t, e) => t + BigInt(e.args[k] ?? '0'), 0n).toString();
        return json(
          { address: addr, points: points.toString(), finalizedPassports: mine.length, recClaims: claimed.length, pointsConverted: sum(claimed, 'pointsConverted'), recMinted: sum(claimed, 'recMinted'), ...meta(d) },
          {},
          cache,
        );
      }

      // Atestaciones y desafíos: línea de tiempo de eventos y estado por pasaporte (orientativo; el contrato manda).
      if (path === '/v1/community/attestations') {
        const d = await c.data();
        const lc = (v?: string) => v?.toLowerCase();
        const passports = [...CommunityService.summarize(d.events).values()]
          .filter((p) => (!q.passportId || p.passportId === q.passportId) && (!q.producer || p.producer?.toLowerCase() === lc(q.producer)) && (!q.attester || p.attester?.toLowerCase() === lc(q.attester)))
          .sort((a, b) => b.events[b.events.length - 1]!.block - a.events[a.events.length - 1]!.block)
          .slice(0, q.limit)
          .map((p) => ({ ...p, events: p.events.slice().reverse() }));
        return json({ items: passports, ...meta(d) }, {}, cache);
      }

      // Eventos que conviene vigilar: reglas publicadas, apelaciones y cambios de roles.
      if (path === '/v1/community/alerts') {
        const d = await c.data();
        return json({ items: d.events.filter(CommunityService.isAlert).slice(0, q.limit), ...meta(d) }, {}, cache);
      }
      throw new ApiError(404, 'not_found', 'Ruta inexistente');
    }

    if (method === 'GET' && path === '/v1/listings') {
      const q = listingsQuery.parse(params);
      if (!cv) return json(searchListings(visible(state), q, deps.policy), {}, cache);
      const m = await loadModeration();
      const page = searchListings(publicState(visible(state), m), q, deps.policy);
      return json({ ...page, items: page.items.map((i) => ({ ...i, admission: admission(state.listings[i.id]!), moderation: moderationOf(state.listings[i.id]!, m) })) }, {}, cache);
    }

    const listingId = /^\/v1\/listings\/(\d{1,9})$/.exec(path);
    if (method === 'GET' && listingId) {
      const l = state.listings[Number(listingId[1])];
      if (!l) throw new ApiError(404, 'not_found', 'Publicación inexistente');
      return json(listingDto(l, cv ? await loadModeration() : undefined), {}, cache);
    }

    const seller = /^\/v1\/sellers\/(0x[0-9a-fA-F]{40})\/(listings|reputation)$/.exec(path);
    if (cv && method === 'GET' && seller) {
      const addr = seller[1]!;
      if (seller[2] === 'reputation') return json(sellerReputation(state, addr, hidden), {}, cache);
      const m = await loadModeration();
      const items = Object.values(state.listings)
        .filter((l) => l.seller.toLowerCase() === addr.toLowerCase())
        .sort((a, b) => b.id - a.id)
        .map((l) => listingDto(l, m));
      return json({ items }, {}, cache);
    }

    if (method === 'GET' && path === '/v1/merchants') {
      const status = z.enum(['approved', 'pending', 'suspended']).default('approved').parse(params.status);
      const items = Object.values(visible(state).merchants)
        .filter((m) => m.status === status)
        .sort((a, b) => b.completedSales - a.completedSales || b.ratingAvg - a.ratingAvg)
        .map((m) => toSellerDto(m.address, m, deps.policy));
      return json({ items }, {}, cache);
    }

    const merchant = /^\/v1\/merchants\/(0x[0-9a-fA-F]{40})$/.exec(path);
    if (method === 'GET' && merchant) {
      const addr = merchant[1]!;
      const m = state.merchants[addr.toLowerCase()];
      if (!m) throw new ApiError(404, 'not_found', 'Comercio inexistente');
      const listings = Object.values(state.listings).filter((l) => l.seller.toLowerCase() === addr.toLowerCase() && l.status !== 'closed');
      return json({ ...toSellerDto(addr, m, deps.policy), description: m.profile?.description ?? null, website: m.profile?.website ?? null, tagline: m.profile?.tagline ?? null, bannerUrl: m.profile?.banner ? (resolveUri(m.profile.banner, deps.policy)?.url ?? null) : null, links: m.profile?.links ?? [], shippingPolicy: m.profile?.shippingPolicy ?? null, returnPolicy: m.profile?.returnPolicy ?? null, since: m.since, listings: listings.length, ...(cv ? { reputation: sellerReputation(state, addr, hidden) } : {}) }, {}, cache);
    }

    if (method === 'GET' && path === '/v1/orders') {
      const q = ordersQuery.parse(params);
      const all = Object.values(state.orders)
        .filter((o) => (!q.buyer || o.buyer.toLowerCase() === q.buyer.toLowerCase()) && (!q.seller || o.seller.toLowerCase() === q.seller.toLowerCase()) && (!q.status || o.status === q.status))
        .sort((a, b) => b.id - a.id);
      const offset = q.cursor ? Number(q.cursor) : 0;
      const items = all.slice(offset, offset + q.limit).map((o) => toOrderDto(o, state, deps.policy));
      return json({ items, total: all.length, nextCursor: offset + q.limit < all.length ? String(offset + q.limit) : null });
    }

    const order = /^\/v1\/orders\/(\d{1,9})$/.exec(path);
    if (method === 'GET' && order) {
      const o = state.orders[Number(order[1])];
      if (!o) throw new ApiError(404, 'not_found', 'Pedido inexistente');
      return json(toOrderDto(o, state, deps.policy));
    }

    const account = /^\/v1\/accounts\/(0x[0-9a-fA-F]{40})$/.exec(path);
    if (method === 'GET' && account) {
      const addr = address.parse(account[1]) as `0x${string}`;
      const key = addr.toLowerCase();
      const claimable = await deps.chain.readClaimable(addr);
      const orders = Object.values(state.orders);
      return json({
        address: addr,
        merchant: state.merchants[key] ? toSellerDto(addr, state.merchants[key], deps.policy) : null,
        claimable: Object.fromEntries(Object.entries(claimable).map(([id, v]) => [id, v.toString()])),
        orders: { asBuyer: orders.filter((o) => o.buyer.toLowerCase() === key).length, asSeller: orders.filter((o) => o.seller.toLowerCase() === key).length },
        listings: Object.values(state.listings).filter((l) => l.seller.toLowerCase() === key).length,
      });
    }

    if (method === 'GET' && path === '/v1/stats') {
      const pub = visible(state);
      const volume: Record<string, bigint> = {};
      let completed = 0;
      for (const o of Object.values(pub.orders)) {
        if (o.status !== 'completed') continue;
        completed++;
        volume[o.paymentSymbol] = (volume[o.paymentSymbol] ?? 0n) + BigInt(o.amount);
      }
      const listings = Object.values(pub.listings);
      return json(
        {
          merchants: Object.values(pub.merchants).filter((m) => m.status === 'approved').length,
          listings: listings.length,
          availableListings: listings.filter((l) => l.available).length,
          cleanVerifiedListings: listings.filter((l) => l.cleanVerified).length,
          orders: Object.keys(pub.orders).length,
          completedOrders: completed,
          volume: Object.fromEntries(Object.entries(volume).map(([k, v]) => [k, v.toString()])),
        },
        {},
        cache,
      );
    }

    // Indexa ya mismo (la app lo llama justo después de una transacción). Las llamadas concurrentes comparten una
    // sola sincronización (ver Indexer.sync), así que no hace falta limitarlas aquí.
    if (method === 'POST' && path === '/v1/sync') {
      const [r] = await Promise.all([deps.indexer.sync(), deps.p2p?.sync()]);
      return json({ ok: true, lastBlock: r.to, head: r.head });
    }

    // ---- subidas (firmadas por la wallet) y archivos del almacenamiento local
    if (method === 'POST' && path === '/v1/media') {
      return json(await uploadMedia(upload, req, await readBody(req, MAX_MEDIA_BYTES)), { status: 201 });
    }
    if (method === 'POST' && path === '/v1/metadata') {
      return json(await uploadMetadata(upload, req, url.searchParams.get('kind'), await readBody(req, MAX_METADATA_BYTES)), { status: 201 });
    }
    const file = /^\/v1\/(media|metadata)\/([a-f0-9]{64})$/.exec(path);
    if (method === 'GET' && file) {
      const kind = file[1] as 'media' | 'metadata';
      const found = await deps.store.get(kind, file[2]!);
      if (!found) throw new ApiError(404, 'not_found', 'Archivo inexistente');
      return new Response(found.bytes, {
        headers: {
          'content-type': found.contentType,
          'cache-control': 'public, max-age=31536000, immutable',
          'x-content-type-options': 'nosniff',
          'content-security-policy': "default-src 'none'; sandbox",
          'cross-origin-resource-policy': 'cross-origin',
        },
      });
    }

    throw new ApiError(404, 'not_found', 'Ruta inexistente');
  }

  return async (req, ctx) => {
    const url = new URL(req.url);
    const cors = corsHeaders(req.headers.get('origin'), deps.corsOrigins);
    if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });

    let res: Response;
    try {
      res = await route(req, url, ctx);
    } catch (e) {
      if (e instanceof ApiError) res = errorResponse(e);
      else if (e instanceof z.ZodError) {
        res = errorResponse(new ApiError(400, 'invalid_query', 'Parámetros inválidos', e.issues.map((i) => ({ path: i.path.join('.'), message: i.message }))));
      } else {
        console.error('[api] error inesperado', e);
        res = errorResponse(new ApiError(500, 'internal', 'Error interno'));
      }
    }
    for (const [k, v] of Object.entries(cors)) res.headers.set(k, v);
    return res;
  };
}
