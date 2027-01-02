/**
 * Funciones puras de alineación entre `wrangler.toml` y `deployments/<chainId>.json`, y del humo posterior al
 * despliegue. Sin E/S: las usan `check-alignment.ts`, `deploy-worker.ts` y las pruebas.
 */

/** Ventana de logs que conserva el RPC público (~10.000 bloques); se deja margen. */
export const RPC_WINDOW = 8000;

/** Variables de texto de `[vars]` en wrangler.toml (sólo `CLAVE = "valor"`; los comentarios se ignoran). */
export function parseVars(toml: string): Record<string, string> {
  const vars: Record<string, string> = {};
  let inVars = false;
  for (const raw of toml.split('\n')) {
    const line = raw.trim();
    if (line.startsWith('[')) {
      inVars = line === '[vars]';
      continue;
    }
    if (!inVars || line.startsWith('#')) continue;
    const m = /^([A-Z0-9_]+)\s*=\s*"([^"]*)"/.exec(line);
    if (m?.[1] !== undefined) vars[m[1]] = m[2] ?? '';
  }
  return vars;
}

export type Deployments = Record<string, string | number>;

const same = (a: string | undefined, b: string | number | undefined) =>
  a !== undefined && b !== undefined && a.toLowerCase() === String(b).toLowerCase();

/** [variable de wrangler.toml, clave en deployments] que deben ser la misma dirección. */
export const ADDRESS_VARS: Array<[string, string]> = [
  ['TOKLEAN_TOKEN', 'ToKleanToken'],
  ['CIRCULAR_PRODUCT_NFT', 'CircularProductNFT'],
  ['MERCHANT_REGISTRY', 'ToKleanMerchantRegistry'],
  ['CATALOG', 'ToKleanCatalog'],
  ['MARKETPLACE', 'ToKleanMarketplace'],
  ['RULE_BOOK', 'RuleBook'],
  ['IMPACT_LEDGER', 'ImpactLedger'],
  ['PRODUCT_NFT', 'ProductNFT'],
];

/** Bloques opcionales: si el Worker define una de sus variables, deben estar todas y coincidir con deployments. */
export const OPTIONAL_BLOCKS: Array<{ addresses: Array<[string, string]>; start: [string, string]; logged: string[] }> = [
  {
    addresses: [
      ['OPEN_SELLER_REGISTRY', 'OpenSellerRegistry'],
      ['CATALOG_V2', 'ToKleanCatalogV2'],
      ['MARKETPLACE_V2', 'ToKleanMarketplaceV2'],
      ['PRODUCT_IMPACT_V2', 'ProductImpactV2'],
      ['PRODUCT_NFT_V2', 'ProductNFTV2'],
    ],
    start: ['COMPRAVENTA_START_BLOCK', 'compraventaStartBlock'],
    logged: ['ToKleanMarketplaceV2', 'ProductImpactV2', 'ProductNFTV2'],
  },
  { addresses: [['P2P_ESCROW', 'P2PEscrow']], start: ['P2P_START_BLOCK', 'p2pStartBlock'], logged: [] },
];

const blockVars = (b: (typeof OPTIONAL_BLOCKS)[number]) => [...b.addresses.map(([v]) => v), b.start[0]];

/** Contratos cuyos logs lee el frontend: todos deben estar en LOGS_ADDRESSES. */
export const LOGGED_CONTRACTS = [
  'TreeNFT',
  'RecyclingIdeaNFT',
  'RecyclingBatchNFT',
  'CleanupActionNFT',
  'CircularProductNFT',
  'LivingProduct',
  'RuleBook',
  'ImpactLedger',
  'ProductNFT',
  'ProductImpact',
  'ToKleanMarketplace',
];

export interface Report {
  errors: string[];
  warnings: string[];
}

export function checkAlignment(toml: string, dep: Deployments): Report {
  const v = parseVars(toml);
  const errors: string[] = [];
  const warnings: string[] = [];

  if (!same(v.CHAIN_ID, dep.chainId)) errors.push(`CHAIN_ID=${v.CHAIN_ID} pero deployments.chainId=${dep.chainId}`);

  for (const [variable, key] of ADDRESS_VARS) {
    const expected = dep[key];
    if (expected === undefined) {
      if (v[variable]) errors.push(`${variable} está en wrangler.toml pero ${key} no existe en deployments`);
      continue;
    }
    if (!same(v[variable], expected)) errors.push(`${variable}=${v[variable] ?? '(falta)'} pero deployments.${key}=${expected}`);
  }

  const logs = (v.LOGS_ADDRESSES ?? '').split(',').map((s) => s.trim().toLowerCase()).filter(Boolean);
  for (const name of LOGGED_CONTRACTS) {
    const addr = dep[name];
    if (addr === undefined) {
      warnings.push(`deployments no tiene ${name}: no se puede comprobar su presencia en LOGS_ADDRESSES`);
      continue;
    }
    if (!logs.includes(String(addr).toLowerCase())) errors.push(`LOGS_ADDRESSES no incluye ${name} (${addr})`);
  }
  for (const block of OPTIONAL_BLOCKS) {
    if (!blockVars(block).some((name) => v[name])) {
      if (block.addresses.some(([, key]) => dep[key] !== undefined)) warnings.push(`deployments tiene ${block.addresses[0]![1]} pero el Worker no lo activa`);
      continue;
    }
    for (const [variable, key] of block.addresses) {
      if (!same(v[variable], dep[key])) errors.push(`${variable}=${v[variable] ?? '(falta)'} pero deployments.${key}=${dep[key] ?? '(falta)'}`);
    }
    const [variable, key] = block.start;
    const have = v[variable];
    if (!have || !/^\d+$/.test(have)) errors.push(`falta ${variable} o no es un número`);
    else if (dep[key] === undefined || Number(have) < Number(dep[key])) errors.push(`${variable}=${have} es anterior al despliegue (${key}=${dep[key] ?? '(falta)'})`);
    for (const name of block.logged) {
      if (dep[name] !== undefined && !logs.includes(String(dep[name]).toLowerCase())) errors.push(`LOGS_ADDRESSES no incluye ${name} (${dep[name]})`);
    }
  }
  const known = new Set(Object.values(dep).filter((x): x is string => typeof x === 'string').map((x) => x.toLowerCase()));
  for (const a of logs) if (!known.has(a)) errors.push(`LOGS_ADDRESSES contiene ${a}, que no está en deployments`);

  // Un start block del Worker puede estar ADELANTADO respecto al despliegue (decisión consciente, ver AGENTS.md §5.2),
  // pero nunca antes del despliegue del contrato.
  const startChecks: Array<[string, string]> = [
    ['MARKETPLACE_START_BLOCK', 'marketplaceStartBlock'],
    ['COMMUNITY_START_BLOCK', 'communityStartBlock'],
  ];
  for (const [variable, key] of startChecks) {
    const have = v[variable];
    const min = dep[key];
    if (have === undefined) {
      if (min !== undefined && key === 'communityStartBlock' && v.RULE_BOOK) errors.push(`falta ${variable} con RULE_BOOK configurado`);
      continue;
    }
    if (!/^\d+$/.test(have)) errors.push(`${variable}="${have}" no es un número`);
    else if (min !== undefined && Number(have) < Number(min)) errors.push(`${variable}=${have} es anterior al despliegue (${key}=${min})`);
  }
  if (Boolean(v.RULE_BOOK) !== Boolean(v.IMPACT_LEDGER)) errors.push('RULE_BOOK e IMPACT_LEDGER deben definirse juntos');
  if (!v.CORS_ORIGINS?.includes('https://toklean.cl')) warnings.push('CORS_ORIGINS no incluye https://toklean.cl');

  return { errors, warnings };
}

/** Avisos de start blocks más atrás de la ventana del RPC respecto a la cabeza (el índice partiría de cero y se atascaría). */
export function startBlockWarnings(toml: string, head: number, window = RPC_WINDOW): string[] {
  const v = parseVars(toml);
  const out: string[] = [];
  for (const name of ['MARKETPLACE_START_BLOCK', 'COMMUNITY_START_BLOCK', 'LOGS_START_BLOCK', 'COMPRAVENTA_START_BLOCK', 'P2P_START_BLOCK']) {
    const n = Number(v[name]);
    if (!v[name] || !Number.isFinite(n)) continue;
    if (head - n > window) {
      out.push(
        `${name}=${n} está ${head - n} bloques por detrás de la cabeza (${head}), más que la ventana del RPC (~${window}). ` +
          'Si el índice parte de cero (D1 nueva o cursor perdido) el RPC fallará al leer logs viejos y se atascará sin errores. ' +
          'Verifica antes que no haya eventos relevantes y adelántalo (AGENTS.md §5.2); con cursor ya avanzado no pasa nada.',
      );
    }
  }
  return out;
}

const EXPECTED_CONFIG_CONTRACTS: Array<[string, string]> = [
  ['token', 'ToKleanToken'],
  ['products', 'CircularProductNFT'],
  ['registry', 'ToKleanMerchantRegistry'],
  ['catalog', 'ToKleanCatalog'],
  ['marketplace', 'ToKleanMarketplace'],
  ['ruleBook', 'RuleBook'],
  ['impactLedger', 'ImpactLedger'],
];

/** Lo que `/v1/config` debe informar: con la compraventa activa, sus contratos ocupan los lugares de la V1. */
export function effectiveDeployments(toml: string, dep: Deployments): Deployments {
  if (!parseVars(toml).OPEN_SELLER_REGISTRY) return dep;
  return {
    ...dep,
    ToKleanMerchantRegistry: dep.OpenSellerRegistry!,
    ToKleanCatalog: dep.ToKleanCatalogV2!,
    ToKleanMarketplace: dep.ToKleanMarketplaceV2!,
  };
}

/** Compara la respuesta de `/v1/config` con deployments. Devuelve los problemas (vacío = coincide). */
export function verifyConfig(config: unknown, dep: Deployments): string[] {
  const problems: string[] = [];
  const c = config as { chainId?: number; contracts?: Record<string, string>; communityStartBlock?: number } | undefined;
  if (!c || typeof c !== 'object') return ['/v1/config no devolvió un objeto'];
  if (c.chainId !== dep.chainId) problems.push(`/v1/config.chainId=${c.chainId} pero deployments=${dep.chainId}`);
  for (const [key, name] of EXPECTED_CONFIG_CONTRACTS) {
    const expected = dep[name];
    const got = c.contracts?.[key];
    if (expected === undefined) {
      if (got) problems.push(`/v1/config.contracts.${key} existe pero deployments no tiene ${name}`);
    } else if (!same(got, expected)) problems.push(`/v1/config.contracts.${key}=${got ?? '(falta)'} pero deployments.${name}=${expected}`);
  }
  if (dep.communityStartBlock !== undefined && c.communityStartBlock !== undefined && c.communityStartBlock < Number(dep.communityStartBlock))
    problems.push(`/v1/config.communityStartBlock=${c.communityStartBlock} es anterior a deployments (${dep.communityStartBlock})`);
  return problems;
}

export function verifyStats(stats: unknown): string[] {
  const s = stats as Record<string, unknown> | undefined;
  if (!s || typeof s !== 'object') return ['/v1/stats no devolvió un objeto'];
  return ['merchants', 'listings', 'orders'].filter((k) => typeof s[k] !== 'number').map((k) => `/v1/stats.${k} no es numérico`);
}

export function verifyRules(rules: unknown): string[] {
  const r = rules as { activeVersion?: unknown; versions?: unknown } | undefined;
  if (!r || typeof r !== 'object') return ['/v1/community/rules no devolvió un objeto'];
  const problems: string[] = [];
  if (r.activeVersion === undefined) problems.push('/v1/community/rules sin activeVersion');
  if (!Array.isArray(r.versions)) problems.push('/v1/community/rules sin versions[]');
  return problems;
}
