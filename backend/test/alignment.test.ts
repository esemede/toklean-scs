import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { checkAlignment, parseVars, startBlockWarnings, verifyConfig, verifyRules, verifyStats } from '../scripts/alignment-lib.ts';

const A = (n: number) => `0x${n.toString(16).padStart(40, '0')}`;
const dep = {
  chainId: 1,
  ToKleanToken: A(1), CircularProductNFT: A(2), ToKleanMerchantRegistry: A(3), ToKleanCatalog: A(4), ToKleanMarketplace: A(5),
  TreeNFT: A(6), RecyclingIdeaNFT: A(7), RecyclingBatchNFT: A(8), CleanupActionNFT: A(9), LivingProduct: A(10),
  RuleBook: A(11), ImpactLedger: A(12), ProductNFT: A(13), ProductImpact: A(14), marketplaceStartBlock: 100, communityStartBlock: 200,
};
const logs = [6, 7, 8, 9, 2, 10, 11, 12, 13, 14, 5].map(A).join(',');
const toml = (over: Record<string, string> = {}) => {
  const v: Record<string, string> = {
    CHAIN_ID: '1', TOKLEAN_TOKEN: A(1), CIRCULAR_PRODUCT_NFT: A(2), MERCHANT_REGISTRY: A(3), CATALOG: A(4), MARKETPLACE: A(5),
    RULE_BOOK: A(11), IMPACT_LEDGER: A(12), PRODUCT_NFT: A(13), MARKETPLACE_START_BLOCK: '150', COMMUNITY_START_BLOCK: '200',
    LOGS_ADDRESSES: logs, CORS_ORIGINS: 'https://toklean.cl', ...over,
  };
  return `name = "x"\n[vars]\n# comentario\n${Object.entries(v).map(([k, x]) => `${k} = "${x}"`).join('\n')}\n`;
};

describe('checkAlignment', () => {
  it('coincide', () => expect(checkAlignment(toml(), dep).errors).toEqual([]));
  it('detecta dirección distinta', () => expect(checkAlignment(toml({ MARKETPLACE: A(99) }), dep).errors[0]).toMatch(/MARKETPLACE/));
  it('ignora mayúsculas/minúsculas', () => expect(checkAlignment(toml({ MARKETPLACE: A(5).toUpperCase().replace('0X', '0x') }), dep).errors).toEqual([]));
  it('exige todos los contratos en LOGS_ADDRESSES', () => {
    const r = checkAlignment(toml({ LOGS_ADDRESSES: [6, 7, 8, 9, 2, 10, 11].map(A).join(',') }), dep);
    expect(r.errors.join()).toMatch(/ImpactLedger/);
  });
  it.each([['ProductNFT', 13], ['ProductImpact', 14], ['ToKleanMarketplace', 5]] as const)('exige %s en LOGS_ADDRESSES', (name, n) => {
    const sin = logs.split(',').filter((a) => a !== A(n)).join(',');
    expect(checkAlignment(toml({ LOGS_ADDRESSES: sin }), dep).errors.join()).toContain(`no incluye ${name}`);
  });
  it('rechaza direcciones desconocidas en LOGS_ADDRESSES', () => {
    expect(checkAlignment(toml({ LOGS_ADDRESSES: `${logs},${A(77)}` }), dep).errors.join()).toMatch(/no está en deployments/);
  });
  it('start block anterior al despliegue es error; adelantado, no', () => {
    expect(checkAlignment(toml({ MARKETPLACE_START_BLOCK: '50' }), dep).errors.join()).toMatch(/anterior/);
    expect(checkAlignment(toml({ MARKETPLACE_START_BLOCK: '9999' }), dep).errors).toEqual([]);
  });
  it('chain distinta', () => expect(checkAlignment(toml({ CHAIN_ID: '2' }), dep).errors.join()).toMatch(/CHAIN_ID/));
  it('el wrangler.toml y deployments reales del repo coinciden', () => {
    const t = readFileSync(new URL('../wrangler.toml', import.meta.url), 'utf8');
    const d = JSON.parse(readFileSync(new URL('../../deployments/11155111.json', import.meta.url), 'utf8'));
    expect(checkAlignment(t, d).errors).toEqual([]);
  });
});

describe('parseVars / startBlockWarnings', () => {
  it('sólo lee [vars]', () => expect(parseVars('[a]\nX = "1"\n[vars]\nY = "2"\n# Z = "3"')).toEqual({ Y: '2' }));
  it('avisa si el start block queda atrás de la ventana', () => {
    const w = startBlockWarnings(toml({ MARKETPLACE_START_BLOCK: '1000', COMMUNITY_START_BLOCK: '19000' }), 20000);
    expect(w).toHaveLength(1);
    expect(w[0]).toMatch(/MARKETPLACE_START_BLOCK/);
    expect(startBlockWarnings(toml({ MARKETPLACE_START_BLOCK: '15000', COMMUNITY_START_BLOCK: '15000' }), 20000)).toEqual([]);
  });
});

describe('humo post-despliegue', () => {
  const cfg = { chainId: 1, contracts: { token: A(1), products: A(2), registry: A(3), catalog: A(4), marketplace: A(5), ruleBook: A(11), impactLedger: A(12) }, communityStartBlock: 200 };
  it('config correcta', () => expect(verifyConfig(cfg, dep)).toEqual([]));
  it('config con dirección vieja', () => expect(verifyConfig({ ...cfg, contracts: { ...cfg.contracts, marketplace: A(9) } }, dep).join()).toMatch(/marketplace/));
  it('config sin comunidad cuando deployments la tiene', () => {
    const { ruleBook: _r, ...rest } = cfg.contracts;
    expect(verifyConfig({ ...cfg, contracts: rest }, dep).join()).toMatch(/ruleBook/);
  });
  it('stats y rules', () => {
    expect(verifyStats({ merchants: 1, listings: 0, orders: 0 })).toEqual([]);
    expect(verifyStats({})).toHaveLength(3);
    expect(verifyRules({ activeVersion: 1, versions: [] })).toEqual([]);
    expect(verifyRules({})).toHaveLength(2);
  });
});
