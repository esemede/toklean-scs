import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { keccak256, toBytes, type Address, type Hex } from 'viem';
import { generatePrivateKey, privateKeyToAccount, type PrivateKeyAccount } from 'viem/accounts';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { createApi } from '../src/api/router.ts';
import { signedHeader, signedMessage, type SignedAction } from '../src/auth.ts';
import type { Deployment } from '../src/deployments.ts';
import { Indexer } from '../src/indexer/indexer.ts';
import { MemorySnapshotStore } from '../src/indexer/snapshot.ts';
import { listingMetadataSchema, sha256Hex } from '../src/metadata/schema.ts';
import type { ListingRecord } from '../src/types.ts';
import type { VaultChain } from '../src/vault/chain.ts';
import { VaultCipher } from '../src/vault/crypto.ts';
import { MemoryVaultStore, type Scope, type VaultStore } from '../src/vault/store.ts';
import { D1VaultStore } from '../worker/d1-vault-store.ts';
import { FakeChain, listingMeta, POLICY } from './helpers.ts';

const { DatabaseSync } = createRequire(import.meta.url)('node:sqlite') as typeof import('node:sqlite');

/** D1 mínimo sobre SQLite real: ejecuta el SQL y la migración de producción. */
function sqliteD1() {
  const db = new DatabaseSync(':memory:');
  db.exec(readFileSync(new URL('../worker/migrations/0003_vault_reviews.sql', import.meta.url), 'utf8'));
  const statement = (sql: string, args: any[] = []) => ({
    bind: (...a: any[]) => statement(sql, a),
    run: async () => ({ meta: { changes: Number(db.prepare(sql).run(...args).changes) } }),
    all: async () => ({ results: db.prepare(sql).all(...args) }),
  });
  return { prepare: (sql: string) => statement(sql), batch: async (stmts: { run(): Promise<unknown> }[]) => Promise.all(stmts.map((s) => s.run())) };
}

const CHAIN_ID = 11155111;
const NOW = 1_800_000_000;
const EDITION = 1;
const VAULT_KEY = Buffer.alloc(32, 7).toString('base64');
const HASH = keccak256(toBytes('ipfs://declaracion'));
const ZERO = '0x0000000000000000000000000000000000000000' as Address;
const NFT: Scope = { chainId: CHAIN_ID, contract: '0x00000000000000000000000000000000000000ff' };

const seller = privateKeyToAccount(generatePrivateKey());
const buyer = privateKeyToAccount(generatePrivateKey());
const other = privateKeyToAccount(generatePrivateKey());
const admin = privateKeyToAccount(generatePrivateKey());

const deployment: Deployment = {
  chainId: CHAIN_ID,
  ToKleanToken: ZERO,
  CircularProductNFT: ZERO,
  ToKleanMerchantRegistry: ZERO,
  ToKleanCatalog: ZERO,
  ToKleanMarketplace: ZERO,
  marketplaceStartBlock: 1,
  ProductNFT: '0x00000000000000000000000000000000000000ff',
};

const production = { lotUnits: 10, energy: [{ source: 'solar', kWh: 12.5 }], materials: [{ name: 'PET', grams: 900, recycledPct: 80 }], evidence: [] };

type OrderState = NonNullable<Awaited<ReturnType<VaultChain['order']>>>;

function fakeChain(unitCount = 3) {
  const keys = Array.from({ length: unitCount }, () => generatePrivateKey());
  const state = {
    keys,
    units: keys.map((k) => ({ key: privateKeyToAccount(k).address as Address, claimed: false })),
    orders: new Map<number, OrderState>(),
    claimed: new Map<number, number>(),
    metadataHash: HASH as Hex,
    contractSigners: new Set<string>(),
  };
  const chain: VaultChain = {
    listing: async (id) => (id === EDITION ? { seller: seller.address, metadataHash: state.metadataHash } : null),
    edition: async (id) => (id === EDITION ? { supply: unitCount } : null),
    units: async (_e, units) => units.map((u) => ({ ...state.units[u]! })),
    order: async (id) => state.orders.get(id) ?? null,
    claimedOfOrder: async (id) => state.claimed.get(id) ?? 0,
    orderStates: async (ids) =>
      ids.map((id) => {
        const o = state.orders.get(id);
        return o ? { status: o.status, qty: o.qty, claimed: state.claimed.get(id) ?? 0 } : null;
      }),
    isReviewer: async (a) => a.toLowerCase() === admin.address.toLowerCase() || a.toLowerCase() === seller.address.toLowerCase(),
    verifySignature: async (a) => state.contractSigners.has(a.toLowerCase()),
  };
  const order = (id: number, over: Partial<OrderState> = {}) => state.orders.set(id, { listingId: EDITION, buyer: buyer.address, qty: 1, status: 'shipped', ...over });
  return { state, chain, order };
}

interface Opts {
  store?: VaultStore;
  vaultKey?: string | undefined;
  vaultKeyPrevious?: string;
  dep?: Deployment;
  units?: number;
  hidden?: string[];
}

/** Global: varios `setup` comparten almacén y no deben repetir nonce. */
let nonces = 0;

function setup(o: Opts = {}) {
  const f = fakeChain(o.units);
  const clock = { now: NOW };
  const indexer = new Indexer({ chain: new FakeChain(), chainId: CHAIN_ID, startBlock: 1, snapshots: new MemorySnapshotStore(), fetchJson: async () => ({}), policy: POLICY });
  const api = createApi({
    indexer,
    chain: new FakeChain(),
    store: { durable: false, put: async () => ({ id: '', uri: '' }), get: async () => null },
    deployment: o.dep ?? deployment,
    policy: POLICY,
    corsOrigins: ['https://toklean.cl'],
    uploadsPerHour: 10,
    hiddenAccounts: o.hidden,
    private: { chain: f.chain, store: o.store ?? new MemoryVaultStore(), vaultKey: 'vaultKey' in o ? o.vaultKey : VAULT_KEY, vaultKeyPrevious: o.vaultKeyPrevious },
    now: () => clock.now,
  });

  async function headers(who: PrivateKeyAccount, action: SignedAction, id: number, body?: string, over: { expires?: number; nonce?: string; chainId?: number; address?: Address; signature?: Hex } = {}) {
    const expires = over.expires ?? clock.now + 240;
    const nonce = over.nonce ?? (++nonces).toString(16).padStart(32, '0');
    const signature =
      over.signature ??
      (await who.signMessage({ message: signedMessage({ action, chainId: over.chainId ?? CHAIN_ID, id, ...(body !== undefined ? { sha256: sha256Hex(body) } : {}), nonce, expires }) }));
    return { authorization: signedHeader(over.address ?? who.address, expires, nonce, signature) };
  }
  async function call(method: string, path: string, init: { headers?: Record<string, string>; body?: string } = {}) {
    const res = await api(new Request(`http://x${path}`, { method, ...init }));
    return { status: res.status, body: (await res.json()) as any, res };
  }
  const deliver = async (units: number[], who = seller, keys = f.state.keys) => {
    const body = JSON.stringify({ items: units.map((unit) => ({ unit, key: keys[unit] })) });
    return call('POST', `/v1/vault/${EDITION}`, { body, headers: await headers(who, 'vault.deliver', EDITION, body) });
  };
  /** Carga las unidades 0..n-1 en tandas del máximo permitido. */
  const deliverAll = async (n: number) => {
    for (let s = 0; s < n; s += 10) expect((await deliver(Array.from({ length: Math.min(10, n - s) }, (_, i) => s + i))).status).toBe(200);
  };
  const reveal = async (orderId: number, who = buyer) => call('POST', `/v1/vault/orders/${orderId}/reveal`, { headers: await headers(who, 'vault.reveal', orderId) });
  const listing = (over: Partial<ListingRecord> = {}): ListingRecord => {
    const l = { id: EDITION, seller: seller.address, status: 'active', metadataHash: f.state.metadataHash, metadataStatus: 'ok', metadata: listingMeta({ production }), ...over } as ListingRecord;
    indexer.state.listings[l.id] = l;
    return l;
  };
  const review = async (who: PrivateKeyAccount, input: Record<string, unknown> = {}) => {
    const body = JSON.stringify({ decision: 'approved', metadataHash: f.state.metadataHash, ...input });
    return call('POST', `/v1/reviews/${EDITION}`, { body, headers: await headers(who, 'review.submit', EDITION, body) });
  };
  return { ...f, api, clock, call, headers, deliver, deliverAll, reveal, listing, review, indexer };
}

afterEach(() => vi.restoreAllMocks());

const stores: [string, () => VaultStore][] = [
  ['memoria', () => new MemoryVaultStore()],
  ['D1 (SQLite)', () => new D1VaultStore(sqliteD1() as never)],
];

describe.each(stores)('bóveda del QR, almacén %s', (_name, store) => {
  it('el vendedor carga, el comprador revela, repetir devuelve lo mismo y el estado no expone llaves', async () => {
    const t = setup({ store: store() });
    const up = await t.deliver([0, 1, 2]);
    expect(up.body).toEqual({ editionId: 1, stored: 3, units: [0, 1, 2] });
    t.order(5, { qty: 2 });
    const first = await t.reveal(5);
    expect(first.status).toBe(200);
    expect(first.res.headers.get('cache-control')).toBe('no-store');
    expect(first.body).toMatchObject({ orderId: 5, editionId: 1, qty: 2, claimed: 0, missing: 0 });
    expect(first.body.units).toEqual([0, 1].map((unit) => ({ editionId: 1, unit, key: t.state.keys[unit] })));
    expect((await t.reveal(5)).body.units).toEqual(first.body.units);

    const pub = await t.call('GET', '/v1/vault/1');
    expect(pub.body).toMatchObject({ digital: true, total: 3, assigned: 2, available: 1 });
    for (const k of t.state.keys) expect(JSON.stringify(pub.body)).not.toContain(k.slice(2));
  });

  it('dos pedidos simultáneos nunca comparten unidad', async () => {
    const t = setup({ store: store(), units: 3 });
    await t.deliver([0, 1, 2]);
    t.order(1, { qty: 2 });
    t.order(2, { qty: 2 });
    const [a, b, again] = await Promise.all([t.reveal(1), t.reveal(2), t.reveal(1)]);
    const units = [...a!.body.units, ...b!.body.units].map((u: any) => u.unit);
    expect(new Set(units).size).toBe(units.length);
    expect(units).toHaveLength(3);
    expect(again!.body.units).toEqual(a!.body.units);
    expect(a!.body.missing + b!.body.missing).toBe(1);
  });

  it('sin unidades libres responde 409; el reembolso libera y revoca', async () => {
    const t = setup({ store: store(), units: 1 });
    await t.deliver([0]);
    t.order(1);
    t.order(2);
    expect((await t.reveal(1)).status).toBe(200);
    expect((await t.reveal(2)).body.error.code).toBe('units_unavailable');
    t.order(1, { status: 'refunded' });
    // El pedido 2 recupera la unidad sin que el 1 vuelva a pedir nada.
    expect((await t.reveal(2)).body.units[0].unit).toBe(0);
    const revoked = await t.reveal(1);
    expect(revoked.body.error).toMatchObject({ code: 'order_not_deliverable', details: { status: 'refunded' } });
  });

  it('repone una unidad reclamada por otro o con la llave rotada, y descuenta lo que ya reclamó el comprador', async () => {
    const t = setup({ store: store(), units: 4 });
    await t.deliver([0, 1, 2, 3]);
    t.order(1, { qty: 2 });
    await t.reveal(1);
    t.state.units[0]!.claimed = true; // alguien más la gastó
    t.state.units[1]!.key = privateKeyToAccount(generatePrivateKey()).address; // rotada sin volver a subir
    expect((await t.reveal(1)).body.units.map((u: any) => u.unit)).toEqual([2, 3]);
    expect((await t.call('GET', '/v1/vault/1')).body.units.map((u: any) => u.status)).toEqual(['unusable', 'available', 'assigned', 'assigned']);

    t.state.units[2]!.claimed = true;
    t.state.claimed.set(1, 1);
    const after = await t.reveal(1);
    expect(after.body).toMatchObject({ claimed: 1, missing: 0 });
    expect(after.body.units.map((u: any) => u.unit)).toEqual([3]);
  });

  it('salta muchas unidades bajas ya reclamadas con el QR físico', async () => {
    const t = setup({ store: store(), units: 50 });
    await t.deliverAll(50);
    for (let i = 0; i < 45; i++) t.state.units[i]!.claimed = true;
    t.order(1);
    expect((await t.reveal(1)).body.units.map((u: any) => u.unit)).toEqual([45]);
  });

  it('volver a subir una llave rotada conserva la asignación', async () => {
    const t = setup({ store: store(), units: 2 });
    await t.deliver([0, 1]);
    t.order(1);
    await t.reveal(1);
    const key = generatePrivateKey();
    t.state.keys[0] = key;
    t.state.units[0]!.key = privateKeyToAccount(key).address;
    expect((await t.deliver([0])).status).toBe(200);
    expect((await t.reveal(1)).body.units).toEqual([{ editionId: 1, unit: 0, key }]);
  });

  it('el nonce es de un solo uso', async () => {
    const t = setup({ store: store() });
    await t.deliver([0]);
    t.order(1);
    const h = await t.headers(buyer, 'vault.reveal', 1);
    expect((await t.call('POST', '/v1/vault/orders/1/reveal', { headers: h })).status).toBe(200);
    const replay = await t.call('POST', '/v1/vault/orders/1/reveal', { headers: h });
    expect(replay.status).toBe(401);
    expect(replay.body.error.code).toBe('auth_replay');
  });
});

describe('bóveda del QR: adversarial', () => {
  it('pedido ajeno, sin enviar, en disputa o inexistente', async () => {
    const t = setup();
    await t.deliver([0, 1, 2]);
    t.order(1);
    expect((await t.reveal(1, other)).body.error.code).toBe('not_buyer');
    expect((await t.reveal(1, seller)).status).toBe(403);
    for (const status of ['paid', 'disputed', 'resolved'] as const) {
      t.order(1, { status });
      expect((await t.reveal(1)).body.error.code).toBe('order_not_deliverable');
    }
    expect((await t.reveal(99)).status).toBe(404);
    t.order(2, { listingId: 7 });
    expect((await t.reveal(2)).body.error.code).toBe('no_edition');
    expect((await t.call('GET', '/v1/vault/1')).body.assigned).toBe(0);
  });

  it('firmas: de otro, vencida, demasiado larga, de otra acción, red o id, y sin cabecera', async () => {
    const t = setup();
    await t.deliver([0]);
    t.order(1);
    const attempt = async (headers: Record<string, string>) => (await t.call('POST', '/v1/vault/orders/1/reveal', { headers })).body.error.code;
    expect(await attempt({})).toBe('auth_missing');
    expect(await attempt({ authorization: 'ToKlean x' })).toBe('auth_format');
    // `other` firma diciendo ser el comprador.
    expect(await attempt(await t.headers(other, 'vault.reveal', 1, undefined, { address: buyer.address }))).toBe('auth_signature');
    expect(await attempt(await t.headers(buyer, 'vault.reveal', 1, undefined, { expires: NOW - 1 }))).toBe('auth_expired');
    expect(await attempt(await t.headers(buyer, 'vault.reveal', 1, undefined, { expires: NOW + 301 }))).toBe('auth_expired');
    expect(await attempt(await t.headers(buyer, 'vault.reveal', 2))).toBe('auth_signature');
    expect(await attempt(await t.headers(buyer, 'review.submit', 1))).toBe('auth_signature');
    expect(await attempt(await t.headers(buyer, 'vault.reveal', 1, undefined, { chainId: 137 }))).toBe('auth_signature');
    // El cuerpo cambiado invalida la firma.
    const body = JSON.stringify({ items: [{ unit: 1, key: t.state.keys[1] }] });
    const swapped = await t.call('POST', '/v1/vault/1', { body: body.replace('"unit":1', '"unit":2'), headers: await t.headers(seller, 'vault.deliver', 1, body) });
    expect(swapped.body.error.code).toBe('auth_signature');
  });

  it('wallet de contrato (ERC-1271)', async () => {
    const t = setup();
    await t.deliver([0]);
    const safe = '0x000000000000000000000000000000000000beef' as Address;
    t.order(1, { buyer: safe });
    const headers = await t.headers(buyer, 'vault.reveal', 1, undefined, { address: safe, signature: `0x${'ab'.repeat(130)}` });
    expect((await t.call('POST', '/v1/vault/orders/1/reveal', { headers })).body.error.code).toBe('auth_signature');
    t.state.contractSigners.add(safe);
    const ok = await t.headers(buyer, 'vault.reveal', 1, undefined, { address: safe, signature: `0x${'ab'.repeat(130)}` });
    expect((await t.call('POST', '/v1/vault/orders/1/reveal', { headers: ok })).status).toBe(200);
  });

  it('carga: sólo el vendedor, llaves que coinciden, unidades válidas y todo o nada', async () => {
    const t = setup();
    expect((await t.deliver([0], other)).body.error.code).toBe('not_seller');
    const wrong = [t.state.keys[0]!, generatePrivateKey()];
    expect((await t.deliver([0, 1], seller, wrong)).body.error).toMatchObject({ code: 'key_mismatch', details: { unit: 1 } });
    expect((await t.deliver([3], seller, [...t.state.keys, generatePrivateKey()])).body.error.code).toBe('unknown_unit');
    t.state.units[2]!.claimed = true;
    expect((await t.deliver([2])).body.error.code).toBe('unit_claimed');
    expect((await t.deliver([0, 0])).body.error.code).toBe('invalid_body');
    expect((await t.deliver([0], seller, [`0x${'f'.repeat(64)}`])).body.error.code).toBe('invalid_body');
    expect((await t.call('GET', '/v1/vault/1')).body.digital).toBe(false);
  });

  it('sin VAULT_KEY responde 503 y sin ProductNFT 404', async () => {
    for (const vaultKey of [undefined, 'corta']) {
      vi.spyOn(console, 'error').mockImplementation(() => {});
      const t = setup({ vaultKey });
      expect((await t.deliver([0])).body.error.code).toBe('vault_unavailable');
      expect((await t.reveal(1)).status).toBe(503);
      expect((await t.call('GET', '/v1/vault/1')).status).toBe(503);
      expect((await t.call('GET', '/v1/config')).body.features).toEqual({ vault: false, reviews: true });
    }
    const t = setup({ dep: { ...deployment, ProductNFT: undefined } });
    expect((await t.deliver([0])).status).toBe(404);
  });

  it('las llaves quedan cifradas, atadas a su unidad, y no se registran ni en errores', async () => {
    const store = new MemoryVaultStore();
    const logs: unknown[] = [];
    for (const m of ['log', 'error', 'warn'] as const) vi.spyOn(console, m).mockImplementation((...a) => void logs.push(...a));
    const t = setup({ store });
    await t.deliver([0, 1]);
    t.order(1);
    await t.reveal(1);
    const [row] = await store.orderUnits(NFT, 1);
    expect(JSON.stringify(row)).not.toContain(t.state.keys[0]!.slice(2));
    const cipher = new VaultCipher(new Uint8Array(32).fill(7));
    expect(await cipher.open(row!, NFT, 1, 0)).toBe(t.state.keys[0]);
    await expect(cipher.open(row!, NFT, 1, 1)).rejects.toThrow();
    await expect(cipher.open(row!, { ...NFT, chainId: 137 }, 1, 0)).rejects.toThrow();
    await expect(cipher.open(row!, { ...NFT, contract: ZERO }, 1, 0)).rejects.toThrow();

    store.editionUnits = async () => {
      throw new Error(`fallo con ${t.state.keys[0]}`);
    };
    expect((await t.call('GET', '/v1/vault/1')).status).toBe(500);
    expect(logs.join(' ')).not.toContain(t.state.keys[0]!.slice(2));
  });

  it('limita por IP (una red IPv6 /64 es un solo cliente)', async () => {
    const t = setup();
    await t.deliver([0]);
    t.order(1);
    const attempt = async (ip: string) => t.call('POST', '/v1/vault/orders/1/reveal', { headers: { ...(await t.headers(buyer, 'vault.reveal', 99999)), 'cf-connecting-ip': ip } });
    // Firma que no cuadra: gasta el cupo por IP y el de verificaciones de contrato.
    for (let i = 0; i < 30; i++) expect((await attempt(`2001:db8:0:1::${i}`)).status).toBe(401);
    expect((await attempt('2001:db8::1:0:0:0:99')).status).toBe(429);
    for (let i = 0; i < 89; i++) await attempt('2001:db8:0:1::5');
    const good = async (ip: string) => t.call('POST', '/v1/vault/orders/1/reveal', { headers: { ...(await t.headers(buyer, 'vault.reveal', 1)), 'cf-connecting-ip': ip } });
    expect((await good('2001:db8:0:1:ffff::1')).status).toBe(429);
    expect((await good('2001:db8:0:2::1')).status).toBe(200);
  });

  it('el cupo de ERC-1271 es aparte: agotarlo no afecta a las cuentas normales', async () => {
    const t = setup();
    await t.deliver([0]);
    t.order(1);
    let last = 0;
    for (let i = 0; i < 501; i++) {
      const headers = await t.headers(other, 'vault.reveal', 1, undefined, { address: buyer.address, signature: `0x${'ab'.repeat(130)}` });
      last = (await t.call('POST', '/v1/vault/orders/1/reveal', { headers })).status;
    }
    expect(last).toBe(429);
    expect((await t.reveal(1)).status).toBe(200);
  });

  it('el cupo global no se gasta sin firma válida ni sin permiso', async () => {
    const t = setup();
    await t.deliver([0]);
    t.order(1);
    t.listing();
    for (let i = 0; i < 2001; i++) await t.call('POST', '/v1/vault/orders/1/reveal', { headers: { 'cf-connecting-ip': `2001:db8::${(i % 20).toString(16)}` } });
    for (let w = 0; w < 40; w++) {
      const stranger = privateKeyToAccount(generatePrivateKey());
      for (let i = 0; i < 55; i++) expect((await t.reveal(1, stranger)).status).toBe(403);
    }
    expect((await t.reveal(1)).status).toBe(200);
    expect((await t.review(admin)).status).toBe(201);
  }, 60_000);

  it('el nonce sólo se consume si hay permiso', async () => {
    const t = setup();
    await t.deliver([0]);
    t.order(1, { buyer: other.address });
    const h = await t.headers(buyer, 'vault.reveal', 1);
    expect((await t.call('POST', '/v1/vault/orders/1/reveal', { headers: h })).body.error.code).toBe('not_buyer');
    t.order(1);
    expect((await t.call('POST', '/v1/vault/orders/1/reveal', { headers: h })).status).toBe(200);
    expect((await t.call('POST', '/v1/vault/orders/1/reveal', { headers: h })).body.error.code).toBe('auth_replay');
  });

  it('carga como máximo 10 unidades por petición', async () => {
    const t = setup({ units: 11 });
    expect((await t.deliver(Array.from({ length: 11 }, (_, i) => i))).body.error.code).toBe('invalid_body');
  });

  it('rota VAULT_KEY: la anterior sólo descifra, y sin ella responde 503', async () => {
    vi.spyOn(console, 'error').mockImplementation(() => {});
    const store = new MemoryVaultStore();
    const next = Buffer.alloc(32, 9).toString('base64');
    const a = setup({ store, units: 2 });
    await a.deliver([0]);
    const open = async (vaultKeyPrevious?: string) => {
      const b = setup({ store, units: 2, vaultKey: next, vaultKeyPrevious });
      b.state.units.splice(0, 2, ...a.state.units);
      b.order(1);
      return b.reveal(1);
    };
    expect((await open()).body.error.code).toBe('vault_unavailable');
    expect((await open(VAULT_KEY)).body.units[0].key).toBe(a.state.keys[0]);
  });
});

describe.each(stores)('bóveda del QR: regresiones, almacén %s', (_name, store) => {
  it('una unidad retenida por quien reclamó con el QR físico vuelve a quedar libre', async () => {
    for (const revisits of [true, false]) {
      const t = setup({ store: store(), units: 2 });
      await t.deliver([0, 1]);
      t.order(1);
      t.order(2, { buyer: other.address });
      expect((await t.reveal(1)).body.units.map((u: any) => u.unit)).toEqual([0]);
      t.state.units[1]!.claimed = true;
      t.state.claimed.set(1, 1);
      t.order(1, { status: 'completed' });
      // Libera tanto si el primer comprador vuelve a consultar como si no.
      if (revisits) expect((await t.reveal(1)).body).toMatchObject({ units: [], missing: 0 });
      expect((await t.reveal(2, other)).body.units.map((u: any) => u.unit)).toEqual([0]);
    }
  });

  it('un reclamo parcial libera el excedente del pedido', async () => {
    const t = setup({ store: store(), units: 3 });
    await t.deliver([0, 1, 2]);
    t.order(1, { qty: 2 });
    await t.reveal(1);
    t.state.units[2]!.claimed = true;
    t.state.claimed.set(1, 1);
    expect((await t.reveal(1)).body.units.map((u: any) => u.unit)).toEqual([0]);
    expect((await t.call('GET', '/v1/vault/1')).body).toMatchObject({ assigned: 1 });
  });

  it('al asignar, libera el exceso de otro pedido aunque no vuelva a revelar', async () => {
    const t = setup({ store: store(), units: 3 });
    await t.deliver([0, 1, 2]);
    t.order(1, { qty: 2 });
    t.order(2, { buyer: other.address });
    await t.reveal(1);
    t.state.units[2]!.claimed = true; // reclamada por el comprador 1 con el QR físico
    t.state.claimed.set(1, 1);
    expect((await t.reveal(2, other)).body.units.map((u: any) => u.unit)).toEqual([1]);
    expect((await t.reveal(1)).body.units.map((u: any) => u.unit)).toEqual([0]);
  });

  it('no libera nada si lo reclamado por otro pedido era una de sus propias unidades', async () => {
    const t = setup({ store: store(), units: 2 });
    await t.deliver([0, 1]);
    t.order(1, { qty: 2 });
    t.order(2, { buyer: other.address });
    await t.reveal(1);
    t.state.units[0]!.claimed = true;
    t.state.claimed.set(1, 1);
    expect((await t.reveal(2, other)).body.error.code).toBe('units_unavailable');
    expect((await t.reveal(1)).body.units.map((u: any) => u.unit)).toEqual([1]);
  });

  it('recorre más de 90 pedidos para recuperar unidades', async () => {
    const t = setup({ store: store(), units: 101 });
    await t.deliverAll(100);
    for (let id = 1; id <= 100; id++) {
      t.order(id);
      await t.reveal(id);
      // Cupo por cuenta: 60/h.
      if (id % 25 === 0) t.clock.now += 3600;
    }
    t.order(100, { status: 'refunded' });
    t.order(101);
    expect((await t.reveal(101)).body.units.map((u: any) => u.unit)).toEqual([99]);
  });

  it('una lectura atrasada de la llave no inutiliza la unidad', async () => {
    const t = setup({ store: store(), units: 1 });
    await t.deliver([0]);
    t.order(1);
    const key = t.state.units[0]!.key;
    t.state.units[0]!.key = ZERO;
    expect((await t.reveal(1)).body.error.code).toBe('units_retry');
    expect((await t.call('GET', '/v1/vault/1')).body.units).toEqual([{ unit: 0, status: 'available' }]);
    t.state.units[0]!.key = key;
    expect((await t.reveal(1)).status).toBe(200);
  });

  it('con demasiadas unidades gastadas pide reintentar y en la siguiente entrega', async () => {
    const t = setup({ store: store(), units: 120 });
    for (let s = 0; s < 120; s += 10) {
      await t.deliver(Array.from({ length: 10 }, (_, i) => s + i));
      t.clock.now += 100;
    }
    for (let i = 0; i < 110; i++) t.state.units[i]!.claimed = true;
    t.order(1);
    expect((await t.reveal(1)).body.error.code).toBe('units_retry');
    expect((await t.reveal(1)).body.units[0].unit).toBe(110);
  });

  it('otro ProductNFT o Catalog no ve las filas del anterior', async () => {
    const shared = store();
    const a = setup({ store: shared, units: 1 });
    await a.deliver([0]);
    a.order(1);
    await a.reveal(1);
    a.listing();
    await a.review(admin);
    const next = '0x00000000000000000000000000000000000000ee' as Address;
    const b = setup({ store: shared, units: 1, dep: { ...deployment, ProductNFT: next, ToKleanCatalog: next } });
    expect((await b.call('GET', '/v1/vault/1')).body.digital).toBe(false);
    expect((await b.deliver([0])).status).toBe(200);
    b.order(2);
    expect((await b.reveal(2)).body.units[0].key).toBe(b.state.keys[0]);
    b.listing();
    expect((await b.call('GET', '/v1/reviews/1')).body.review).toBeNull();
  });

  it('los GET públicos tienen caché corta y reveal nunca', async () => {
    const t = setup({ store: store() });
    t.listing();
    await t.deliver([0]);
    t.order(1);
    for (const path of ['/v1/vault/1', '/v1/reviews', '/v1/reviews/1']) {
      expect((await t.call('GET', path)).res.headers.get('cache-control')).toBe('public, max-age=5');
    }
    expect((await t.reveal(1)).res.headers.get('cache-control')).toBe('no-store');
  });
});

describe.each(stores)('revisiones, almacén %s', (_name, store) => {
  it('pendiente, aprobada, obsoleta si cambia la metadata', async () => {
    const t = setup({ store: store() });
    t.listing();
    expect((await t.call('GET', '/v1/reviews/1')).body).toMatchObject({ status: 'pending', stale: false, review: null, hasDeclaration: true });
    await t.review(admin, { decision: 'needs_info', note: 'falta evidencia' });
    const done = await t.review(admin);
    expect(done.status).toBe(201);
    expect(done.body).toMatchObject({ status: 'approved', stale: false, review: { decision: 'approved', reviewer: admin.address.toLowerCase(), createdAt: NOW } });
    const list = await t.call('GET', '/v1/reviews?status=approved');
    expect(list.body).toMatchObject({ total: 1, counts: { approved: 1, pending: 0 } });
    expect(list.body.items[0].listing.production).toEqual(production);

    t.listing({ metadataHash: keccak256(toBytes('otra')) });
    expect((await t.call('GET', '/v1/reviews/1')).body).toMatchObject({ status: 'pending', stale: true, review: { decision: 'approved' } });
    expect((await t.call('GET', '/v1/reviews?status=pending')).body.total).toBe(1);
    expect((await t.call('GET', '/v1/reviews?status=approved')).body.total).toBe(0);
  });
});

describe('revisiones: permisos y validaciones', () => {
  it('rechaza a quien no es revisor, la auto-revisión, hash distinto, sin indexar y sin declaración', async () => {
    const t = setup();
    t.listing();
    expect((await t.review(other)).body.error.code).toBe('not_reviewer');
    expect((await t.review(seller)).body.error.code).toBe('self_review');
    expect((await t.review(admin, { metadataHash: keccak256(toBytes('vieja')) })).body.error.code).toBe('metadata_changed');
    expect((await t.review(admin, { decision: 'certified' })).body.error.code).toBe('invalid_body');
    expect((await t.review(admin, { note: 'x'.repeat(1001) })).body.error.code).toBe('invalid_body');
    t.listing({ metadataStatus: 'pending', metadata: null });
    expect((await t.review(admin)).body.error.code).toBe('not_indexed');
    t.listing({ metadata: listingMeta() as never });
    expect((await t.review(admin)).body.error.code).toBe('no_declaration');
    expect((await t.call('GET', '/v1/reviews')).body.total).toBe(0);
  });

  it('las cuentas ocultas no salen en el listado', async () => {
    const t = setup({ hidden: [seller.address] });
    t.listing();
    expect((await t.call('GET', '/v1/reviews')).body.total).toBe(0);
    expect((await t.call('GET', '/v1/reviews/1')).status).toBe(200);
  });
});

describe('declaración de producción', () => {
  const parse = (p: unknown) => listingMetadataSchema.safeParse(listingMeta({ production: p })).success;
  it('es opcional y tiene límites', () => {
    expect(listingMetadataSchema.safeParse(listingMeta()).success).toBe(true);
    expect(parse(production)).toBe(true);
    expect(parse({ ...production, period: { from: '2026-01-01', to: '2026-02-01' }, evidence: [{ label: 'Boleta', uri: 'https://e.cl/b.pdf' }] })).toBe(true);
    expect(parse({ ...production, lotUnits: 0 })).toBe(false);
    expect(parse({ ...production, energy: [] })).toBe(false);
    expect(parse({ ...production, energy: [{ source: 'nuclear', kWh: 1 }] })).toBe(false);
    expect(parse({ ...production, energy: [{ source: 'grid', kWh: -1 }] })).toBe(false);
    expect(parse({ ...production, materials: [{ name: 'PET', grams: 1, recycledPct: 101 }] })).toBe(false);
    expect(parse({ ...production, evidence: [{ label: 'x', uri: 'javascript:alert(1)' }] })).toBe(false);
    expect(parse({ ...production, period: { from: '2026-02-01', to: '2026-01-01' } })).toBe(false);
    expect(parse({ ...production, certified: true })).toBe(false);
  });

  it('materiales y proceso: sin caracteres invisibles; el proceso admite saltos de línea', () => {
    const ok = (over: Record<string, unknown>) => listingMetadataSchema.safeParse(listingMeta({ production: { ...production, ...over } as never })).success;
    const material = production.materials[0]!;
    expect(ok({ processDescription: 'Lavado\nMolido\r\nPrensado', materials: [{ ...material, origin: 'Valparaíso' }] })).toBe(true);
    for (const bad of ['\u202E', '\u200B', '\u3164', '\t', '\u2028']) {
      expect(ok({ materials: [{ ...material, name: `PE${bad}T` }] })).toBe(false);
      expect(ok({ materials: [{ ...material, origin: `Chi${bad}le` }] })).toBe(false);
      expect(ok({ processDescription: `a${bad}b` })).toBe(false);
    }
    expect(ok({ materials: [{ ...material, name: 'P\nET' }] })).toBe(false);
  });

  it('evidencia: sólo ipfs con CID o https a un dominio público, sin caracteres invisibles', () => {
    const uri = (u: string) => parse({ ...production, evidence: [{ label: 'x', uri: u }] });
    expect(uri(`ipfs://${'a'.repeat(59)}/boleta.pdf`)).toBe(true);
    for (const bad of [
      'https://toklean.cl@evil.example/x',
      'https://u:p@e.cl/',
      'https://127.0.0.1/',
      'https://0x7f.1/',
      'https://2130706433/',
      'https://[::1]/',
      'https://localhost/',
      'https://localhost./',
      'https://a.localhost/',
      'ipfs://../../x',
      'https://"><img/src=x>',
      'https://e.cl/\u202Egpj',
      'http://e.cl/',
      'javascript:alert(1)',
    ]) {
      expect(uri(bad), bad).toBe(false);
    }
    for (const label of ['a\u202Efdp', 'a\u200Bb', 'a\u0000b', '\u3164']) {
      expect(parse({ ...production, evidence: [{ label, uri: 'https://e.cl/' }] }), JSON.stringify(label)).toBe(false);
    }
  });
});
