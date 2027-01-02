import { generatePrivateKey, privateKeyToAccount, type PrivateKeyAccount } from 'viem/accounts';
import { parseEther, zeroHash, type Address, type Hex } from 'viem';
import { beforeEach, describe, expect, it } from 'vitest';
import { createApi } from '../src/api/router.ts';
import { authHeader, signedHeader, signedMessage, uploadMessage, type SignedAction } from '../src/auth.ts';
import { TradeCipher } from '../src/channel/crypto.ts';
import { maintain } from '../src/channel/maintenance.ts';
import { commitmentOf } from '../src/channel/simulated.ts';
import { MemoryChannelStore, type ChannelStore } from '../src/channel/store.ts';
import type { OnchainOrder, OnchainTrade, RoleName, TradeChain } from '../src/compraventa/chain.ts';
import { MemoryModerationStore, type ModerationStore } from '../src/compraventa/moderation-store.ts';
import { compraventaDeployment, type Deployment } from '../src/deployment-schema.ts';
import type { ChainReader } from '../src/indexer/chain.ts';
import { Indexer } from '../src/indexer/indexer.ts';
import { MemorySnapshotStore } from '../src/indexer/snapshot.ts';
import type { JsonFetcher } from '../src/metadata/fetch.ts';
import { RULES_VERSION, sha256Hex } from '../src/metadata/schema.ts';
import { FileStore } from '../src/metadata/store.ts';
import type { P2PLog, P2PReader, RawOffer, RawTrade } from '../src/p2p/chain.ts';
import { MemoryP2PStore, P2PIndexer, type P2PState } from '../src/p2p/indexer.ts';
import { accountHistory, referencePrice } from '../src/p2p/views.ts';
import { D1ChannelStore } from '../worker/d1-channel-store.ts';
import { D1IndexStore } from '../worker/d1-index-store.ts';
import { D1ModerationStore } from '../worker/d1-moderation-store.ts';
import { readConfig, type Env } from '../worker/env.ts';
import { CID, FakeChain, listingMeta, listingRaw, orderRaw, POLICY, tinyPng, uriHash } from './helpers.ts';
import { sqliteD1 } from './sqlite-d1.ts';

const A = (n: number) => `0x${n.toString(16).padStart(40, '0')}` as Address;
const CHAIN_ID = 11155111;
const NOW = 1_800_000_000;

const V1: Deployment = {
  chainId: CHAIN_ID,
  ToKleanToken: A(1),
  CircularProductNFT: A(2),
  ToKleanMerchantRegistry: A(3),
  ToKleanCatalog: A(4),
  ToKleanMarketplace: A(5),
  marketplaceStartBlock: 1,
  ProductNFT: A(6),
  OpenSellerRegistry: A(13),
  ToKleanCatalogV2: A(14),
  ToKleanMarketplaceV2: A(15),
  ProductImpactV2: A(17),
  ProductNFTV2: A(16),
  compraventaStartBlock: 1,
  P2PEscrow: A(20),
  p2pStartBlock: 1,
};

const seller = privateKeyToAccount(generatePrivateKey());
const buyer = privateKeyToAccount(generatePrivateKey());
const moderator = privateKeyToAccount(generatePrivateKey());
const admin = privateKeyToAccount(generatePrivateKey());
const arbiter = privateKeyToAccount(generatePrivateKey());
const other = privateKeyToAccount(generatePrivateKey());

const meta2 = (over: Record<string, unknown> = {}) => ({
  schema: 'toklean.listing/2',
  offer: 'used',
  name: 'Silla de madera',
  description: 'Silla usada en buen estado.',
  image: `ipfs://${CID}`,
  category: 'home',
  condition: 'good',
  defects: [],
  declaration: { ownItem: true, notProhibited: true, rulesVersion: RULES_VERSION, sellerType: 'occasional' },
  ...over,
});

class FakeP2P implements P2PReader {
  head = 100n;
  logs: P2PLog[] = [];
  offers = new Map<number, RawOffer>();
  trades = new Map<number, RawTrade>();
  async getBlockNumber() {
    return this.head;
  }
  async getBlockTimestamp(b: bigint) {
    return NOW - 1000 + Number(b);
  }
  async getLogs(from: bigint, to: bigint) {
    return this.logs.filter((l) => l.blockNumber >= from && l.blockNumber <= to);
  }
  async readOffer(id: number) {
    return this.offers.get(id)!;
  }
  async readTrade(id: number) {
    return this.trades.get(id)!;
  }
  emit(block: number, name: string, args: Record<string, unknown>) {
    this.logs.push({ name, args, blockNumber: BigInt(block), logIndex: this.logs.length });
  }
}

const rawOffer = (over: Partial<RawOffer> = {}): RawOffer => ({
  maker: seller.address,
  side: 'sell',
  status: 'active',
  paymentWindow: 3600,
  remaining: parseEther('100').toString(),
  priceMilli: '1000000',
  minClp: 1000,
  maxClp: 200000,
  payoutCommitment: zeroHash,
  ...over,
});
const rawTrade = (over: Partial<RawTrade> = {}): RawTrade => ({
  buyer: buyer.address,
  seller: seller.address,
  clp: 30000,
  status: 'awaiting_payment',
  deadline: NOW + 3600,
  tkln: parseEther('30').toString(),
  offerId: 1,
  payoutCommitment: zeroHash,
  receiptCommitment: zeroHash,
  ...over,
});

let clock: number;
let chain: FakeChain;
let indexer: Indexer;
let p2pChain: FakeP2P;
let p2p: P2PIndexer;
let api: ReturnType<typeof createApi>;
let channel: ChannelStore;
let moderation: ModerationStore;
let orders: Map<number, OnchainOrder>;
let trades: Map<number, OnchainTrade>;
let listings: Map<number, { seller: Address; metadataHash: Hex }>;
let roles: Map<string, RoleName[]>;
let rulesFrom: Map<string, number>;
let tradeChain: TradeChain;
const metadata = new Map<string, unknown>();

const STORES: Array<[string, () => { channel: ChannelStore; moderation: ModerationStore }]> = [
  ['memoria', () => ({ channel: new MemoryChannelStore(), moderation: new MemoryModerationStore() })],
  [
    'D1 (SQLite)',
    () => {
      const db = sqliteD1() as never;
      return { channel: new D1ChannelStore(db), moderation: new D1ModerationStore(db) };
    },
  ],
];

function setup(stores: { channel: ChannelStore; moderation: ModerationStore }, cipher: TradeCipher | null = new TradeCipher(new Uint8Array(32).fill(9))) {
  clock = NOW;
  chain = new FakeChain();
  p2pChain = new FakeP2P();
  ({ channel, moderation } = stores);
  orders = new Map();
  trades = new Map();
  listings = new Map();
  roles = new Map([
    [moderator.address.toLowerCase(), ['moderator']],
    [admin.address.toLowerCase(), ['admin']],
    [arbiter.address.toLowerCase(), ['arbiter', 'p2pArbiter']],
  ]);
  tradeChain = {
    listing: async (id) => listings.get(id) ?? null,
    order: async (id) => orders.get(id) ?? null,
    trade: async (id) => trades.get(id) ?? null,
    hasRole: async (r, a) => !!roles.get(a.toLowerCase())?.includes(r),
    rulesFrom: async (a) => rulesFrom.get(a.toLowerCase()) ?? 0,
    verifySignature: async () => false,
  };
  rulesFrom = new Map();
  const deployment = compraventaDeployment(V1)!;
  const fetchJson: JsonFetcher = async (uri) => metadata.get(uri);
  indexer = new Indexer({ chain, chainId: CHAIN_ID, startBlock: 1, snapshots: new MemorySnapshotStore(), fetchJson, policy: POLICY, compraventa: true, now: () => clock });
  p2p = new P2PIndexer({ reader: p2pChain, chainId: CHAIN_ID, startBlock: 1, store: new MemoryP2PStore() });
  const vaultChain = {} as never;
  api = createApi({
    indexer,
    chain,
    store: new FileStore('/nonexistent', POLICY.baseUrl),
    deployment,
    policy: POLICY,
    corsOrigins: ['*'],
    uploadsPerHour: 100,
    now: () => clock,
    p2p,
    channel: { chain: tradeChain, store: channel, cipher },
    compraventa: { legacy: V1, moderation, vaultChain },
  });
}

async function call(method: string, path: string, who?: PrivateKeyAccount, action?: SignedAction, id = 0, payload?: unknown) {
  const body = payload === undefined ? undefined : payload instanceof Uint8Array ? payload : new TextEncoder().encode(JSON.stringify(payload));
  const headers: Record<string, string> = {};
  if (who && action) {
    const fields = { action, chainId: CHAIN_ID, id, ...(body ? { sha256: sha256Hex(body) } : {}), nonce: generatePrivateKey().slice(2, 34), expires: clock + 60 };
    headers.authorization = signedHeader(who.address, fields.expires, fields.nonce, await who.signMessage({ message: signedMessage(fields) }));
  }
  const res = await api(new Request(`http://api.test${path}`, { method, headers, body: body as never }));
  return { status: res.status, body: (await res.json()) as any };
}
const get = (path: string) => call('GET', path);

let nextBlock = 10;
/** Publica en la cadena falsa: sólo `ListingCreated`, como un vendedor sin perfil. */
async function publish(id: number, meta: unknown, over: Parameters<typeof listingRaw>[2] = {}) {
  const uri = `ipfs://${'b'.repeat(45)}${id}`;
  metadata.set(uri, meta);
  chain.listings.set(id, listingRaw(id, uri, { seller: seller.address, ...over }));
  listings.set(id, { seller: seller.address, metadataHash: uriHash(uri) });
  chain.emit(nextBlock, 'catalog', 'ListingCreated', { listingId: BigInt(id), seller: seller.address, metadataURI: uri });
  chain.head = BigInt(nextBlock + 2);
  nextBlock++;
  await indexer.sync();
  return uriHash(uri);
}

beforeEach(() => {
  nextBlock = 10;
  metadata.clear();
});

describe.each(STORES)('compraventa (%s)', (_name, stores) => {
  beforeEach(() => setup(stores()));

  it('config: contratos activos, V1 aparte y reglas', async () => {
    const { body } = await get('/v1/config');
    expect(body.contracts).toMatchObject({ registry: A(13), catalog: A(14), marketplace: A(15), productNFT: A(16), p2p: A(20) });
    expect(body.legacy).toMatchObject({ catalog: A(4), productNFT: A(6) });
    expect(body.features).toMatchObject({ compraventa: true, p2p: true, privateChannel: true });
    expect(body.compraventa.rulesVersion).toBe(RULES_VERSION);
  });

  it('lista sólo lo admitido y crea al vendedor sin registro', async () => {
    chain.setMerchant(seller.address, 2, { since: 0 });
    await publish(1, meta2());
    await publish(2, listingMeta()); // listing/1
    await publish(3, meta2(), { kind: 1 }); // servicio
    await publish(4, meta2({ offer: 'circular', condition: undefined, defects: undefined })); // sin pasaporte
    await publish(5, meta2({ offer: 'circular' }), { hasProduct: true, productTokenId: 1n });
    const { body } = await get('/v1/listings');
    expect(body.items.map((i: any) => i.id).sort()).toEqual([1, 5]);
    expect(body.items.find((i: any) => i.id === 1)).toMatchObject({ offer: 'used', defects: [], declaration: { sellerType: 'occasional' }, sustainability: null });
    expect((await get('/v1/listings?offer=circular')).body.items).toHaveLength(1);
    expect((await get('/v1/listings/4')).body.admission).toEqual({ admitted: false, missing: ['passport'] });
    expect((await get('/v1/listings/2')).body.admission.missing).toContain('metadata_v2');
    expect((await get(`/v1/sellers/${seller.address}/listings`)).body.items).toHaveLength(5);
    expect(indexer.state.merchants[seller.address.toLowerCase()]?.status).toBe('approved');

    // Una edición con pasaporte vinculado admite la circular.
    chain.emit(nextBlock, 'productNft', 'EditionCreated', { editionId: 4n, passportId: 7n });
    chain.head = BigInt(nextBlock + 2);
    await indexer.sync();
    expect((await get('/v1/listings/4')).body.admission.admitted).toBe(true);
  });

  it('un pasaporte con edición en la V1 no cuenta; una venta chica no da reputación', async () => {
    (chain as ChainReader).readLegacyEditions = async (ids) => ids.map((id) => id === '1' || id === '7');
    const circular = meta2({ offer: 'circular', condition: undefined, defects: undefined });
    await publish(1, circular, { hasProduct: true, productTokenId: 1n, cleanVerified: true });
    await publish(2, circular);
    await publish(3, circular, { hasProduct: true, productTokenId: 2n });
    chain.emit(nextBlock, 'productNft', 'EditionCreated', { editionId: 2n, passportId: 7n });
    chain.orders.set(1, orderRaw(1, 3, { status: 2, amount: parseEther('4') }));
    chain.emit(nextBlock, 'market', 'OrderCreated', { orderId: 1n, listingId: 3n });
    chain.head = BigInt(nextBlock + 2);
    await indexer.sync();
    expect((await get('/v1/listings')).body.items.map((i: any) => i.id)).toEqual([3]);
    for (const id of [1, 2]) expect((await get(`/v1/listings/${id}`)).body.admission.missing).toContain('passport_used');
    expect((await get('/v1/listings/1')).body.cleanVerified).toBe(false);
    expect((await get(`/v1/sellers/${seller.address}/reputation`)).body).toMatchObject({ completedSales: 0, counterparties: 0 });
  });

  it('filtro de términos, denuncias, moderación y apelación', async () => {
    const hash = await publish(1, meta2({ name: 'Pistola de agua' }));
    expect((await get('/v1/listings')).body.items).toHaveLength(0);
    expect((await get('/v1/listings/1')).body.moderation).toMatchObject({ status: 'in_review', terms: ['weapons'] });

    const decision = { action: 'show', category: 'other', reason: 'juguete', metadataHash: hash };
    expect((await call('POST', '/v1/moderation/listings/1', other, 'moderation.decide', 1, decision)).body.error.code).toBe('not_moderator');
    roles.set(seller.address.toLowerCase(), ['moderator']);
    expect((await call('POST', '/v1/moderation/listings/1', seller, 'moderation.decide', 1, decision)).body.error.code).toBe('self_review');
    expect((await call('POST', '/v1/moderation/listings/1', moderator, 'moderation.decide', 1, decision)).status).toBe(201);
    expect((await get('/v1/listings')).body.items).toHaveLength(1);

    const report = { category: 'misleading', text: 'no es lo que dice' };
    expect((await call('POST', '/v1/moderation/listings/1/reports', other, 'report.submit', 1, report)).status).toBe(201);
    expect((await call('POST', '/v1/moderation/listings/1/reports', other, 'report.submit', 1, report)).body.error.code).toBe('already_reported');
    expect((await get('/v1/listings')).body.items).toHaveLength(1);

    clock += 10;
    expect((await call('POST', '/v1/moderation/listings/1', moderator, 'moderation.decide', 1, { ...decision, action: 'hide', category: 'misleading' })).status).toBe(201);
    expect((await get('/v1/listings')).body.items).toHaveLength(0);
    expect((await get('/v1/listings/1')).body.moderation).toMatchObject({ status: 'hidden', reason: 'juguete' });

    expect((await call('POST', '/v1/moderation/listings/1/appeal', seller, 'moderation.appeal', 1, { text: 'es un juguete' })).status).toBe(201);
    expect((await call('POST', '/v1/moderation/listings/1/appeal', seller, 'moderation.appeal', 1, { text: 'otra' })).body.error.code).toBe('already_appealed');
    const queue = await call('POST', '/v1/moderation/queue', moderator, 'moderation.queue', 0);
    expect(queue.body.items[0].appeal.text).toBe('es un juguete');
    // El cuerpo exacto que envía la web (toklean-front, `tradeApi.resolveAppeal`): sin `category`.
    const resolution = { action: 'show', reason: 'revisado', metadataHash: hash };
    expect((await call('POST', '/v1/moderation/listings/1/appeal/resolve', moderator, 'moderation.resolve', 1, resolution)).body.error.code).toBe('same_reviewer');
    expect((await call('POST', '/v1/moderation/listings/1/appeal/resolve', admin, 'moderation.resolve', 1, resolution)).status).toBe(201);
    expect((await get('/v1/listings')).body.items).toHaveLength(1);

    const log = (await get('/v1/moderation/log')).body;
    expect(log.items).toHaveLength(3);
    expect(log.items[0]).toMatchObject({ kind: 'appeal', category: 'misleading', reason: 'revisado' });
    expect(JSON.stringify(log)).not.toContain('no es lo que dice');
    expect(JSON.stringify(log).toLowerCase()).not.toContain(other.address.toLowerCase());
    await moderation.anonymizeReports(clock + 1);
    expect((await moderation.reports({ chainId: CHAIN_ID, contract: A(14) }))[0]).toMatchObject({ text: '' });
    expect((await call('POST', '/v1/moderation/listings/1/reports', other, 'report.submit', 1, report)).status).toBe(409);
  });

  it('subida listing/2 sin aprobación; suspendida y listing/1 rechazadas', async () => {
    const upload = async (payload: unknown) => {
      const bytes = new TextEncoder().encode(JSON.stringify(payload));
      const auth = authHeader(seller.address, clock, await seller.signMessage({ message: uploadMessage('metadata', sha256Hex(bytes), clock) }));
      const res = await api(new Request('http://api.test/v1/metadata?kind=listing', { method: 'POST', headers: { authorization: auth }, body: bytes }));
      return { status: res.status, body: (await res.json()) as any };
    };
    expect((await upload(listingMeta())).status).toBe(422);
    expect((await upload(meta2({ condition: undefined }))).status).toBe(422);
    expect((await upload(meta2({ category: 'electronics', condition: 'for_parts' }))).status).toBe(422);
    expect((await upload(meta2({ sustainability: { co2eKg: 1 } }))).status).toBe(422);
    chain.setMerchant(seller.address, 4);
    expect((await upload(meta2())).body.error.code).toBe('seller_suspended');
  });

  it('reputación: un voto por comprador y sin pares recíprocos', async () => {
    const order = (id: number, b: Address, s: Address) => {
      chain.orders.set(id, orderRaw(id, 1, { buyer: b, seller: s, status: 2, rated: true }));
      chain.emit(nextBlock, 'market', 'OrderCreated', { orderId: BigInt(id), listingId: 1n });
      chain.emit(nextBlock, 'market', 'Rated', { orderId: BigInt(id), score: id === 2 ? 3 : 5 });
    };
    await publish(1, meta2());
    order(1, buyer.address, seller.address);
    order(2, buyer.address, seller.address);
    order(3, other.address, seller.address);
    order(4, seller.address, other.address); // recíproco con `other`
    chain.head = BigInt(nextBlock + 2);
    await indexer.sync();
    const { body } = await get(`/v1/sellers/${seller.address}/reputation`);
    expect(body).toMatchObject({ completedSales: 3, counterparties: 1, ratingAvg: 3, ratingCount: 1 });
    expect((await get(`/v1/sellers/${arbiter.address}/reputation`)).body).toMatchObject({ hasHistory: false, ratingAvg: null });
  });

  it('canal privado de un pedido: datos generados, permisos, árbitro, borrado', async () => {
    const order: OnchainOrder = { buyer: buyer.address, seller: seller.address, status: 'paid' };
    orders.set(1, order);
    const write = (who: PrivateKeyAccount, payload: unknown) => call('POST', '/v1/private/orders/1', who, 'order.write', 1, payload);
    const read = (who: PrivateKeyAccount) => call('POST', '/v1/private/orders/1/read', who, 'order.read', 1);

    // No se admite ninguna dirección escrita por el usuario.
    expect((await write(buyer, { type: 'delivery', street: 'Mi calle 123' })).status).toBe(422);
    expect((await write(buyer, { type: 'chat', text: 'hola' })).status).toBe(422);
    expect((await write(other, { type: 'delivery' })).body.error.code).toBe('not_party');
    expect((await write(seller, { type: 'delivery' })).body.error.code).toBe('not_buyer');
    const delivery = await write(buyer, { type: 'delivery' });
    expect((await write(buyer, { type: 'delivery' })).body.error.code).toBe('already_submitted');
    expect(delivery.body.data.simulated).toBe(true);
    expect((await read(seller)).body.delivery).toEqual(delivery.body.data);
    expect((await read(buyer)).body.delivery).toBeNull();
    expect((await read(other)).body.error.code).toBe('not_party');
    expect((await read(arbiter)).body.error.code).toBe('no_open_dispute');

    order.status = 'disputed';
    expect((await write(buyer, { type: 'evidence', text: 'llegó rota' })).status).toBe(201);
    const image = (bytes: Uint8Array, n = 0) => call('POST', `/v1/private/orders/1/evidence/${n}`, buyer, 'order.write', 1, bytes);
    expect((await image(tinyPng([1], [['eXIf', [1, 2]]]))).body.error.code).toBe('exif_present');
    expect((await image(tinyPng([5]))).status).toBe(201);
    const seen = await read(arbiter);
    expect(seen.body.evidence[0]).toMatchObject({ text: 'llegó rota', images: [{ slot: 0, contentType: 'image/png', base64: Buffer.from(tinyPng([5])).toString('base64') }] });
    expect((await get('/v1/private/orders/1/access')).body.items).toHaveLength(1);

    order.status = 'completed';
    expect((await read(seller)).body.error.code).toBe('record_closed');
    const scope = { chainId: CHAIN_ID, contract: A(15) };
    const run = () => maintain({ chain: tradeChain, store: channel, moderation, orders: scope, indexer, now: clock });
    await run();
    expect(await channel.find(scope, { context: 'order' })).toHaveLength(3);
    clock += 31 * 86_400;
    await run();
    expect(await channel.find(scope, { context: 'order' })).toHaveLength(3); // hubo disputa: 180 días
    clock += 150 * 86_400;
    await run();
    expect(await channel.find(scope, { context: 'order' })).toHaveLength(0);
  });

  it('una fila copiada a otro pedido no descifra; firma de un solo uso; borrado a pedido', async () => {
    orders.set(1, { buyer: buyer.address, seller: seller.address, status: 'paid' });
    orders.set(2, { buyer: buyer.address, seller: seller.address, status: 'paid' });
    await call('POST', '/v1/private/orders/1', buyer, 'order.write', 1, { type: 'delivery' });
    const scope = { chainId: CHAIN_ID, contract: A(15) };
    const [row] = await channel.find(scope, { context: 'order', ref: 1 });
    await channel.insert(scope, { ...row!, ref: 2 });
    expect((await call('POST', '/v1/private/orders/2/read', seller, 'order.read', 2)).status).toBe(503);

    const fields = { action: 'order.read' as const, chainId: CHAIN_ID, id: 1, nonce: 'a'.repeat(32), expires: clock + 60 };
    const authorization = signedHeader(seller.address, fields.expires, fields.nonce, await seller.signMessage({ message: signedMessage(fields) }));
    const again = () => api(new Request('http://api.test/v1/private/orders/1/read', { method: 'POST', headers: { authorization } }));
    expect((await again()).status).toBe(200);
    expect((await again()).status).toBe(401);

    const erase = () => call('POST', '/v1/private/orders/1/erase', buyer, 'order.erase', 1);
    expect((await erase()).body.error.code).toBe('record_open');
    orders.get(1)!.status = 'completed';
    expect((await erase()).status).toBe(200);
    expect(await channel.find(scope, { context: 'order', ref: 1 })).toHaveLength(0);
  });

  it('borrado primero, pasos aislados e imagen sola como disputa', async () => {
    const scope = { chainId: CHAIN_ID, contract: A(15) };
    const order = (id: number): OnchainOrder => ({ buyer: buyer.address, seller: seller.address, status: 'disputed', id }) as never;
    for (const id of [1, 2]) {
      orders.set(id, order(id));
      expect((await call('POST', `/v1/private/orders/${id}/evidence/0`, buyer, 'order.write', id, tinyPng([id]))).status).toBe(201);
    }
    orders.get(1)!.status = 'completed';
    orders.get(2)!.status = 'completed';
    expect((await call('POST', '/v1/private/orders/1/erase', buyer, 'order.erase', 1)).body.error.code).toBe('record_open');
    const read = tradeChain.order;
    tradeChain.order = async (id) => {
      if (id === 1) throw new Error('rpc caído');
      return read(id);
    };
    const run = () => maintain({ chain: tradeChain, store: channel, moderation, orders: scope, indexer, now: clock });
    await run();
    clock += 31 * 86_400;
    await run();
    const [two] = await channel.find(scope, { context: 'order', ref: 2 });
    expect(two!.expiresAt).toBe(NOW + 180 * 86_400);
    clock += 200 * 86_400;
    await run(); // el pedido 1 sigue fallando y no impide borrar
    expect(await channel.find(scope, { context: 'order', ref: 2 })).toHaveLength(0);
    expect(await channel.find(scope, { context: 'order', ref: 1 })).toHaveLength(1);
  });

  it('árbitro P2P nuevo no lee; tope de datos de cobro sin usar; limpieza', async () => {
    trades.set(1, { ...rawTrade({ status: 'disputed' }) } as never);
    rulesFrom.set(arbiter.address.toLowerCase(), clock + 100);
    const read = () => call('POST', '/v1/private/trades/1/read', arbiter, 'trade.read', 1);
    expect((await read()).body.error.code).toBe('not_party');
    clock += 100;
    expect((await read()).status).toBe(200);

    const payout = () => call('POST', '/v1/p2p/payout', seller, 'payout.create', 0);
    const first = (await payout()).body.commitment as Hex;
    for (let i = 0; i < 4; i++) expect((await payout()).status).toBe(201);
    expect((await payout()).body.error.code).toBe('too_many_payouts');
    // Uno usado en la cadena deja de contar y sobrevive a la limpieza.
    p2pChain.offers.set(1, rawOffer({ payoutCommitment: first }));
    p2pChain.emit(10, 'OfferCreated', { offerId: 1n, amount: 1n });
    await p2p.sync();
    expect((await payout()).status).toBe(201);
    clock += 8 * 86_400;
    const scope = { chainId: CHAIN_ID, contract: A(20) };
    await maintain({ chain: tradeChain, store: channel, trades: scope, indexer, p2p, now: clock });
    expect((await channel.find(scope, { context: 'payout' })).map((r) => r.commitment)).toEqual([first]);
  });

  it('banco simulado: datos de cobro comprometidos, cinco casos y número reutilizado', async () => {
    const payout = await call('POST', '/v1/p2p/payout', seller, 'payout.create', 0);
    expect(commitmentOf(payout.body.salt, payout.body.data)).toBe(payout.body.commitment);
    expect(JSON.parse(payout.body.data)).toMatchObject({ account: expect.stringMatching(/^SIM-/), chainId: CHAIN_ID, contract: A(20), seller: seller.address.toLowerCase() });
    const trade = (id: number): OnchainTrade => ({ ...rawTrade(), payoutCommitment: payout.body.commitment, receiptCommitment: zeroHash, clp: 30000, id }) as never;
    for (let i = 1; i <= 5; i++) trades.set(i, trade(i));
    const send = (id: number, payload: unknown, who = buyer) => call('POST', `/v1/private/trades/${id}/transfer`, who, 'trade.write', id, payload);
    const read = (id: number, who: PrivateKeyAccount) => call('POST', `/v1/private/trades/${id}/read`, who, 'trade.read', id);

    expect((await read(1, other)).status).toBe(403);
    expect((await read(1, buyer)).body.payout).toMatchObject({ commitment: payout.body.commitment, salt: payout.body.salt, data: payout.body.data });
    expect((await call('POST', '/v1/private/trades/1', seller, 'trade.write', 1, { type: 'payout' })).body.error.code).toBe('payout_locked');
    expect((await send(1, { case: 'correct' }, seller)).body.error.code).toBe('not_buyer');

    const cases = ['correct', 'partial', 'third_party', 'no_credit', 'reversed'];
    const numbers: string[] = [];
    for (const [i, c] of cases.entries()) {
      const r = await send(i + 1, { case: c });
      expect(commitmentOf(r.body.salt, r.body.data)).toBe(r.body.commitment);
      numbers.push(r.body.operationNumber);
    }
    expect((await send(2, { case: 'correct', operationNumber: numbers[0] })).body.error.code).toBe('receipt_reused');
    expect((await send(1, { case: 'correct', operationNumber: numbers[0] })).body.operationNumber).toBe(numbers[0]);

    const statement = () => call('POST', '/v1/private/bank/statement', seller, 'bank.read', 0);
    let entries = (await statement()).body.entries;
    expect(entries.map((e: any) => e.operationNumber).sort()).toEqual([numbers[0], numbers[1], numbers[2], numbers[4]].sort());
    expect(entries.find((e: any) => e.operationNumber === numbers[1]).clp).toBe(24000);
    const declared = (await read(3, seller)).body.payer.holder;
    expect(entries.find((e: any) => e.operationNumber === numbers[2]).from).not.toBe(declared);
    expect((await read(4, seller)).body.receipts).toHaveLength(1);
    clock += 130;
    entries = (await statement()).body.entries;
    expect(entries.filter((e: any) => e.kind === 'reversal')).toMatchObject([{ operationNumber: numbers[4], clp: -30000 }]);

    // Vencido el plazo sin declarar el pago, no se muestran los datos de cobro.
    clock += 3600;
    expect((await read(1, buyer)).body.payout).toBeNull();
  });

  it('sin clave, el canal responde 503', async () => {
    setup(stores(), null);
    orders.set(1, { buyer: buyer.address, seller: seller.address, status: 'paid' });
    expect((await call('POST', '/v1/private/orders/1', buyer, 'order.write', 1, { type: 'delivery' })).body.error.code).toBe('private_channel_unavailable');
  });
});

describe('índice P2P', () => {
  beforeEach(() => setup(STORES[0]![1]()));

  /** Operación `i` liberada entre dos cuentas propias, a `price`. */
  function released(i: number, price: string, b: Address, s: Address) {
    p2pChain.offers.set(i, rawOffer({ maker: s, priceMilli: price }));
    p2pChain.trades.set(i, rawTrade({ buyer: b, seller: s, offerId: i, status: 'released' }));
    p2pChain.emit(10 * i, 'OfferCreated', { offerId: BigInt(i), amount: parseEther('100') });
    p2pChain.emit(10 * i, 'TradeOpened', { tradeId: BigInt(i), offerId: BigInt(i) });
    p2pChain.emit(10 * i, 'TradeStatusChanged', { tradeId: BigInt(i), status: 1 });
    p2pChain.emit(10 * i + 1, 'TradeStatusChanged', { tradeId: BigInt(i), status: 3 });
  }

  it('ofertas, operaciones, historial y precio de referencia', async () => {
    for (let i = 1; i <= 4; i++) released(i, String(i * 1000), A(100 + i), A(200 + i));
    p2pChain.head = 45n;
    await p2p.sync();
    expect((await get('/v1/p2p/reference')).body).toMatchObject({ priceMilli: null, trades: 4 });
    released(5, '5000', A(105), A(205));
    released(6, '9000', A(101), A(201)); // mismo par: vale la última
    p2pChain.head = 200n;
    await p2p.sync();
    expect((await get('/v1/p2p/reference')).body).toMatchObject({ simulated: true, priceMilli: '4000', trades: 5, buyers: 5, sellers: 5 });

    const offers = (await get('/v1/p2p/offers?side=sell')).body;
    expect(offers.total).toBe(6);
    expect(offers.items.find((o: any) => o.id === 5)).toMatchObject({ amount: parseEther('100').toString(), referenceDeviationPct: 25 });
    expect((await get(`/v1/p2p/trades?account=${A(101)}`)).body.items).toHaveLength(2);
    expect((await get('/v1/p2p/trades/1')).body).toMatchObject({ status: 'released', code: expect.stringMatching(/^TK-/), closedAt: NOW - 1000 + 11 });
    expect((await get(`/v1/p2p/accounts/${A(101)}`)).body).toMatchObject({ finished: 2, counterparties: 1, lostDisputes: 0 });
    expect((await get('/v1/p2p/trades/99')).status).toBe(404);
  });

  it('no cuentan los montos chicos ni lo liberado sin pago; las disputas cedidas sí se anotan; alerta', async () => {
    const lines: string[] = [];
    const own = new P2PIndexer({ reader: p2pChain, chainId: CHAIN_ID, startBlock: 1, store: new MemoryP2PStore(), log: (m) => lines.push(m) });
    const run = (id: number, clp: number, statuses: number[], final: OnchainTrade['status']) => {
      p2pChain.offers.set(id, rawOffer());
      p2pChain.trades.set(id, rawTrade({ offerId: id, clp, status: final }));
      p2pChain.emit(10 * id, 'TradeOpened', { tradeId: BigInt(id), offerId: BigInt(id) });
      for (const s of statuses) p2pChain.emit(10 * id + 1, 'TradeStatusChanged', { tradeId: BigInt(id), status: s });
    };
    run(1, 4999, [1, 3], 'released'); // monto chico
    run(2, 30000, [3], 'released'); // nunca pasó por Paid
    run(3, 30000, [1, 2, 3], 'released'); // el vendedor cede
    run(4, 30000, [1, 2, 4], 'cancelled'); // el comprador cede
    p2pChain.head = 100n;
    await own.sync();
    expect(accountHistory(own.state, seller.address)).toMatchObject({ finished: 2, counterparties: 1, concededDisputes: 1, lostDisputes: 0 });
    expect(accountHistory(own.state, buyer.address)).toMatchObject({ concededDisputes: 1 });
    expect(referencePrice(own.state, new Set(), NOW)).toMatchObject({ trades: 1 });
    expect(lines.filter((l) => l.startsWith('ALERT disputa abierta'))).toHaveLength(2);
  });

  it('el estado sobrevive en D1 y no se mezcla entre contratos', async () => {
    const db = sqliteD1() as never;
    released(1, '1000', A(101), A(201));
    await p2p.sync();
    const a = new D1IndexStore<P2PState>(db, 'p2p:a', ['offers', 'trades']);
    await a.save(p2p.state);
    expect(await new D1IndexStore<P2PState>(db, 'p2p:a', ['offers', 'trades']).load()).toEqual(p2p.state);
    expect(await new D1IndexStore<P2PState>(db, 'p2p:b', ['offers', 'trades']).load()).toBeNull();
  });
});

describe('activación del Worker', () => {
  const env: Env = {
    DB: {} as never,
    RPC_URL: 'https://rpc.test',
    CHAIN_ID: String(CHAIN_ID),
    MARKETPLACE_START_BLOCK: '1',
    TOKLEAN_TOKEN: A(1),
    CIRCULAR_PRODUCT_NFT: A(2),
    MERCHANT_REGISTRY: A(3),
    CATALOG: A(4),
    MARKETPLACE: A(5),
    PRODUCT_NFT: A(6),
  };
  const compraventa = { OPEN_SELLER_REGISTRY: A(13), CATALOG_V2: A(14), MARKETPLACE_V2: A(15), PRODUCT_IMPACT_V2: A(17), PRODUCT_NFT_V2: A(16), COMPRAVENTA_START_BLOCK: '50' };

  it('sin direcciones nuevas queda como antes', () => {
    const c = readConfig(env);
    expect(c.legacy).toBeUndefined();
    expect(c.deployment.ToKleanCatalog).toBe(A(4));
    expect(c.deployment.P2PEscrow).toBeUndefined();
  });
  it('con las seis variables usa los contratos nuevos y conserva la V1', () => {
    const c = readConfig({ ...env, ...compraventa });
    expect(c.deployment).toMatchObject({ ToKleanCatalog: A(14), ProductNFT: A(16), marketplaceStartBlock: 50 });
    expect(c.legacy).toMatchObject({ ToKleanCatalog: A(4), ProductNFT: A(6) });
  });
  it('una configuración a medias falla', () => {
    expect(() => readConfig({ ...env, CATALOG_V2: A(14) })).toThrow(/incompleta/);
    expect(() => readConfig({ ...env, P2P_ESCROW: A(20) })).toThrow(/P2P_START_BLOCK/);
  });
});
