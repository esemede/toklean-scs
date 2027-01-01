import type { D1Database } from '@cloudflare/workers-types';
import { z } from 'zod';
import { compraventaDeployment, parseDeployment, type Deployment } from '../src/deployment-schema.ts';
import { parseRegions, type Region } from '../src/map/region.ts';

/** Bindings y variables del Worker (ver wrangler.toml). Los secretos se definen con `wrangler secret put`. */
export interface Env {
  DB: D1Database;
  /** Secreto: URL del RPC (puede llevar una API key). */
  RPC_URL: string;
  /** Secreto: JWT de Pinata. Sin él las subidas fallan (no hay disco donde guardarlas). */
  PINATA_JWT?: string;
  /** Opcional: base de la API de Pinata (sólo pruebas). */
  PINATA_API_URL?: string;
  /** Clave del keeper (opcional). */
  KEEPER_PRIVATE_KEY?: string;
  /** Secreto: 32 bytes en base64 que cifran las llaves de la bóveda del QR. Perderlo las deja ilegibles. */
  VAULT_KEY?: string;
  /** Secreto: clave anterior, sólo para descifrar durante una rotación. */
  VAULT_KEY_PREVIOUS?: string;
  /** ProductNFT (NFT como producto): activa la bóveda del QR. */
  PRODUCT_NFT?: string;

  /** Secreto opcional: 32 bytes en base64 (distinto de VAULT_KEY) que cifran el canal privado. */
  TRADE_DATA_KEY?: string;
  /** Secreto: clave anterior, sólo para descifrar durante una rotación. */
  TRADE_DATA_KEY_PREVIOUS?: string;
  /** Compraventa (las seis juntas o ninguna). */
  OPEN_SELLER_REGISTRY?: string;
  CATALOG_V2?: string;
  MARKETPLACE_V2?: string;
  PRODUCT_IMPACT_V2?: string;
  PRODUCT_NFT_V2?: string;
  COMPRAVENTA_START_BLOCK?: string;
  /** Intercambio P2P (las dos o ninguna). */
  P2P_ESCROW?: string;
  P2P_START_BLOCK?: string;

  CHAIN_ID: string;
  MARKETPLACE_START_BLOCK: string;
  TOKLEAN_TOKEN: string;
  CIRCULAR_PRODUCT_NFT: string;
  MERCHANT_REGISTRY: string;
  CATALOG: string;
  MARKETPLACE: string;
  /** Fase comunidad (opcionales): RuleBook, ImpactLedger y su bloque de despliegue. */
  RULE_BOOK?: string;
  IMPACT_LEDGER?: string;
  COMMUNITY_START_BLOCK?: string;

  CORS_ORIGINS?: string;
  /** Zonas que sirve el mapa: `sur,oeste,norte,este` separadas por `;` (sin definir: Chile). */
  MAP_REGIONS?: string;
  ALLOWED_HOSTS?: string;
  IPFS_GATEWAY?: string;
  /** Gateways de respaldo para descargar metadata (coma, en orden). Sin definir: sólo IPFS_GATEWAY. */
  IPFS_GATEWAYS?: string;
  CONFIRMATIONS?: string;
  UPLOADS_PER_HOUR?: string;
  HIDDEN_ACCOUNTS?: string;
  MAX_CHUNKS_PER_RUN?: string;
  MAX_ENRICH_PER_RUN?: string;
  /** Contratos cuyos logs crudos se indexan para el frontend (coma). Requiere LOGS_START_BLOCK. */
  LOGS_ADDRESSES?: string;
  /** Primer bloque del índice de logs: antes de él no debe haber eventos que le interesen a la app. */
  LOGS_START_BLOCK?: string;
  KEEPER_AUTO_RELEASE?: string;
  KEEPER_AUTO_WITHDRAW?: string;
}

const csv = (v?: string) =>
  (v ?? '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);

const int = (v: string | undefined, fallback: number) => {
  const n = Number(v ?? fallback);
  if (!Number.isInteger(n) || n < 0) throw new Error(`variable numérica inválida: ${v}`);
  return n;
};

const envSchema = z.object({
  RPC_URL: z.url(),
  PINATA_JWT: z.string().optional(),
});

export interface WorkerConfig {
  /** Cuentas de prueba fuera de listados y métricas. */
  hiddenAccounts: string[];
  rpcUrl: string;
  /** Deployment activo: el de la compraventa si está configurada, si no la V1. */
  deployment: Deployment;
  /** La V1, cuando la compraventa está activa. */
  legacy?: Deployment;
  tradeDataKey?: string;
  tradeDataKeyPrevious?: string;
  pinataJwt?: string;
  pinataApiUrl?: string;
  vaultKey?: string;
  vaultKeyPrevious?: string;
  keeperKey?: `0x${string}`;
  gateway: string;
  fetchGateways: string[];
  allowedHosts: string[];
  corsOrigins: string[];
  mapRegions: Region[];
  confirmations: number;
  uploadsPerHour: number;
  maxChunksPerRun: number;
  maxEnrichPerRun: number;
  keeperAutoRelease: boolean;
  keeperAutoWithdraw: boolean;
  /** Índice de logs crudos; `undefined` si no está configurado. */
  logs?: { addresses: `0x${string}`[]; startBlock: number };
}

export function readConfig(env: Env): WorkerConfig {
  const base = envSchema.parse({ RPC_URL: env.RPC_URL, PINATA_JWT: env.PINATA_JWT });
  const deployment = parseDeployment({
    chainId: int(env.CHAIN_ID, 0),
    ToKleanToken: env.TOKLEAN_TOKEN,
    CircularProductNFT: env.CIRCULAR_PRODUCT_NFT,
    ToKleanMerchantRegistry: env.MERCHANT_REGISTRY,
    ToKleanCatalog: env.CATALOG,
    ToKleanMarketplace: env.MARKETPLACE,
    marketplaceStartBlock: int(env.MARKETPLACE_START_BLOCK, 0),
    RuleBook: env.RULE_BOOK || undefined,
    ImpactLedger: env.IMPACT_LEDGER || undefined,
    communityStartBlock: env.COMMUNITY_START_BLOCK ? int(env.COMMUNITY_START_BLOCK, 0) : undefined,
    ProductNFT: env.PRODUCT_NFT || undefined,
    OpenSellerRegistry: env.OPEN_SELLER_REGISTRY || undefined,
    ToKleanCatalogV2: env.CATALOG_V2 || undefined,
    ToKleanMarketplaceV2: env.MARKETPLACE_V2 || undefined,
    ProductImpactV2: env.PRODUCT_IMPACT_V2 || undefined,
    ProductNFTV2: env.PRODUCT_NFT_V2 || undefined,
    compraventaStartBlock: env.COMPRAVENTA_START_BLOCK ? int(env.COMPRAVENTA_START_BLOCK, 0) : undefined,
    P2PEscrow: env.P2P_ESCROW || undefined,
    p2pStartBlock: env.P2P_START_BLOCK ? int(env.P2P_START_BLOCK, 0) : undefined,
  });
  if ((deployment.P2PEscrow === undefined) !== (deployment.p2pStartBlock === undefined)) throw new Error('P2P_ESCROW y P2P_START_BLOCK deben definirse juntas');
  const active = compraventaDeployment(deployment);
  return {
    rpcUrl: base.RPC_URL,
    deployment: active ?? deployment,
    legacy: active ? deployment : undefined,
    tradeDataKey: env.TRADE_DATA_KEY || undefined,
    tradeDataKeyPrevious: env.TRADE_DATA_KEY_PREVIOUS || undefined,
    pinataJwt: base.PINATA_JWT || undefined,
    pinataApiUrl: env.PINATA_API_URL || undefined,
    vaultKey: env.VAULT_KEY || undefined,
    vaultKeyPrevious: env.VAULT_KEY_PREVIOUS || undefined,
    keeperKey: env.KEEPER_PRIVATE_KEY ? (env.KEEPER_PRIVATE_KEY as `0x${string}`) : undefined,
    gateway: env.IPFS_GATEWAY ?? 'https://gateway.pinata.cloud/ipfs/',
    fetchGateways: csv(env.IPFS_GATEWAYS),
    allowedHosts: csv(env.ALLOWED_HOSTS),
    corsOrigins: csv(env.CORS_ORIGINS),
    mapRegions: parseRegions(env.MAP_REGIONS),
    hiddenAccounts: csv(env.HIDDEN_ACCOUNTS),
    confirmations: int(env.CONFIRMATIONS, 2),
    uploadsPerHour: int(env.UPLOADS_PER_HOUR, 60),
    maxChunksPerRun: int(env.MAX_CHUNKS_PER_RUN, 5),
    maxEnrichPerRun: int(env.MAX_ENRICH_PER_RUN, 20),
    keeperAutoRelease: env.KEEPER_AUTO_RELEASE === 'true',
    keeperAutoWithdraw: env.KEEPER_AUTO_WITHDRAW === 'true',
    logs: readLogs(env),
  };
}

function readLogs(env: Env): WorkerConfig['logs'] {
  const addresses = csv(env.LOGS_ADDRESSES);
  if (addresses.length === 0 && !env.LOGS_START_BLOCK) return undefined;
  if (addresses.length === 0 || !env.LOGS_START_BLOCK) throw new Error('LOGS_ADDRESSES y LOGS_START_BLOCK deben definirse juntas');
  for (const a of addresses) if (!/^0x[0-9a-fA-F]{40}$/.test(a)) throw new Error(`LOGS_ADDRESSES: dirección inválida ${a}`);
  return { addresses: addresses as `0x${string}`[], startBlock: int(env.LOGS_START_BLOCK, 0) };
}
