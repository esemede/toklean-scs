/**
 * Rutas con estado propio: bóveda de entrega del QR y revisión de declaraciones (contrato en docs/API-VAULT-REVIEWS.md).
 * Aquí viajan llaves privadas: no se registran cuerpos, llaves ni mensajes de error de librerías.
 */
import type { Address, Hex } from 'viem';
import { privateKeyToAccount } from 'viem/accounts';
import { z } from 'zod';
import { AuthError, ipKey, parseSignedHeader, RateLimiter, verifySignedRequest, type SignedAction } from '../auth.ts';
import type { Indexer } from '../indexer/indexer.ts';
import { sha256Hex } from '../metadata/schema.ts';
import type { UriPolicy } from '../metadata/uri.ts';
import type { ListingRecord } from '../types.ts';
import type { VaultChain } from '../vault/chain.ts';
import { parseVaultKey, VaultCipher } from '../vault/crypto.ts';
import { DECISIONS, type Review, type Scope, type UnitState, type VaultRow, type VaultStore } from '../vault/store.ts';
import { toListingDto } from './dto.ts';
import { ApiError, json, readBody } from './http.ts';

/** Cada unidad cuesta derivar una dirección y cifrar: 10 mantiene la CPU acotada en Workers. */
export const MAX_VAULT_ITEMS = 10;
const MAX_VAULT_BYTES = 16 * 1024;
const MAX_REVIEW_BYTES = 8 * 1024;
const PER_ADDRESS_PER_HOUR = 60;
const PER_IP_PER_HOUR = 120;
const GLOBAL_PER_HOUR = 2000;
/** Verificaciones ERC-1271/6492 (cada una cuesta una llamada al RPC): cupo propio. */
const CONTRACT_PER_IP_PER_HOUR = 30;
const CONTRACT_GLOBAL_PER_HOUR = 500;
const PUBLIC_CACHE = 'public, max-age=5';
/** Tamaño de cada tanda al revisar qué pedidos ya no necesitan sus unidades. */
const ORDER_CHUNK = 90;
/** Unidades libres extra que se comprueban on-chain por vuelta, y vueltas máximas (subrequests acotadas en Workers). */
const SPARE_CANDIDATES = 20;
const MAX_ROUNDS = 5;

export interface PrivateOptions {
  chain: VaultChain;
  store: VaultStore;
  /** Secreto VAULT_KEY (32 bytes en base64). Sin él, o sin ProductNFT, la bóveda no funciona. */
  vaultKey?: string;
  /** Clave anterior, sólo para descifrar durante una rotación. */
  vaultKeyPrevious?: string;
}

interface Deps extends PrivateOptions {
  indexer: Indexer;
  policy: UriPolicy;
  chainId: number;
  productNft?: string;
  catalog: string;
  hidden: Set<string>;
  now: () => number;
}

const deliverBody = z.strictObject({
  items: z
    .array(z.strictObject({ unit: z.number().int().min(0).max(4_294_967_295), key: z.string().regex(/^0x[0-9a-fA-F]{64}$/) }))
    .min(1)
    .max(MAX_VAULT_ITEMS)
    .refine((items) => new Set(items.map((i) => i.unit)).size === items.length, 'unidades repetidas'),
});

const reviewBody = z.strictObject({
  decision: z.enum(DECISIONS),
  note: z.string().max(1000).default(''),
  metadataHash: z.string().regex(/^0x[0-9a-fA-F]{64}$/),
});

const reviewsQuery = z.object({
  status: z.enum(['pending', ...DECISIONS]).optional(),
  limit: z.coerce.number().int().min(1).max(100).default(24),
  cursor: z.string().regex(/^\d{1,9}$/).optional(),
});

function parseBody<T>(schema: z.ZodType<T>, body: Uint8Array): T {
  let data: unknown;
  try {
    data = JSON.parse(new TextDecoder().decode(body));
  } catch {
    throw new ApiError(400, 'invalid_json', 'El cuerpo no es JSON válido');
  }
  const parsed = schema.safeParse(data);
  if (!parsed.success) {
    throw new ApiError(422, 'invalid_body', 'El cuerpo no cumple el formato', parsed.error.issues.map((i) => ({ path: i.path.join('.'), message: i.message })));
  }
  return parsed.data;
}

const same = (a: string, b: string) => a.toLowerCase() === b.toLowerCase();
const notFound = (message: string) => new ApiError(404, 'not_found', message);

export function privateRoutes(deps: Deps) {
  const { chain, store, chainId, indexer, now } = deps;
  const keyBytes = parseVaultKey(deps.vaultKey);
  if (deps.vaultKey && !keyBytes) console.error('[vault] VAULT_KEY inválida (se esperan 32 bytes en base64)');
  const previous = parseVaultKey(deps.vaultKeyPrevious);
  if (deps.vaultKeyPrevious && !previous) console.error('[vault] VAULT_KEY_PREVIOUS inválida (se esperan 32 bytes en base64)');
  const cipher = keyBytes ? new VaultCipher(keyBytes, previous) : null;
  const vault: Scope = { chainId, contract: (deps.productNft ?? '').toLowerCase() };
  const reviewScope: Scope = { chainId, contract: deps.catalog.toLowerCase() };
  const perIp = new RateLimiter(PER_IP_PER_HOUR);
  const perAddress = new RateLimiter(PER_ADDRESS_PER_HOUR);
  const global = new RateLimiter(GLOBAL_PER_HOUR);
  const contractPerIp = new RateLimiter(CONTRACT_PER_IP_PER_HOUR);
  const contractGlobal = new RateLimiter(CONTRACT_GLOBAL_PER_HOUR);

  const limited = () => new ApiError(429, 'rate_limited', 'Demasiadas solicitudes, intenta más tarde');

  /**
   * Cabecera, límite por IP, cuerpo, firma y límite por cuenta, en ese orden. El llamador comprueba el permiso y
   * después llama a `commit` (cupo global y nonce de un solo uso) antes de actuar.
   */
  async function authorize(req: Request, action: SignedAction, id: number, maxBytes: number) {
    const t = now();
    const header = req.headers.get('authorization');
    const asApiError = (e: unknown) => (e instanceof AuthError ? new ApiError(401, `auth_${e.code}`, e.message) : e);
    try {
      parseSignedHeader(header, t);
    } catch (e) {
      throw asApiError(e);
    }
    const raw = req.headers.get('cf-connecting-ip');
    const ip = raw ? ipKey(raw) : null;
    if (ip && !perIp.take(ip, t)) throw limited();
    const body = maxBytes ? await readBody(req, maxBytes) : new Uint8Array();
    let throttled = false;
    let signed;
    try {
      signed = await verifySignedRequest(header, { action, chainId, id, ...(maxBytes ? { sha256: sha256Hex(body) } : {}) }, t, async (a, message, signature) => {
        if ((ip && !contractPerIp.take(ip, t)) || !contractGlobal.take('*', t)) {
          throttled = true;
          return false;
        }
        return chain.verifySignature(a, message, signature);
      });
    } catch (e) {
      throw throttled ? limited() : asApiError(e);
    }
    const address = signed.address.toLowerCase() as Address;
    if (!perAddress.take(address, t)) throw limited();
    const commit = async () => {
      if (!global.take('*', t)) throw limited();
      if (!(await store.useNonce(`${address}:${signed.nonce}`, signed.expires, t))) throw new ApiError(401, 'auth_replay', 'Esta firma ya se usó');
    };
    return { address, body, commit };
  }

  function requireVault(): VaultCipher {
    if (!deps.productNft) throw notFound('Este backend no tiene bóveda de QR');
    if (!cipher) throw new ApiError(503, 'vault_unavailable', 'La entrega digital no está configurada');
    return cipher;
  }

  async function deliver(req: Request, editionId: number) {
    const box = requireVault();
    const { address, body, commit } = await authorize(req, 'vault.deliver', editionId, MAX_VAULT_BYTES);
    const { items } = parseBody(deliverBody, body);

    const listing = await chain.listing(editionId);
    if (!listing) throw notFound('Publicación inexistente');
    if (!same(listing.seller, address)) throw new ApiError(403, 'not_seller', 'Sólo el vendedor de la publicación puede cargar sus QR');
    await commit();
    const edition = await chain.edition(editionId);
    if (!edition) throw new ApiError(404, 'no_edition', 'La publicación no tiene edición NFT');
    const outside = items.find((i) => i.unit >= edition.supply);
    if (outside) throw new ApiError(422, 'unknown_unit', 'La unidad no existe en la edición', { unit: outside.unit });

    const onchain = await chain.units(editionId, items.map((i) => i.unit));
    const sealed = [];
    for (const [i, item] of items.entries()) {
      const unit = onchain[i]!;
      let keyAddress: Address;
      try {
        keyAddress = privateKeyToAccount(item.key as Hex).address;
      } catch {
        throw new ApiError(422, 'invalid_body', 'Llave inválida', { unit: item.unit });
      }
      if (BigInt(unit.key) === 0n) throw new ApiError(422, 'unknown_unit', 'La unidad no tiene llave registrada on-chain', { unit: item.unit });
      if (!same(unit.key, keyAddress)) throw new ApiError(422, 'key_mismatch', 'La llave no coincide con la registrada on-chain', { unit: item.unit });
      if (unit.claimed) throw new ApiError(409, 'unit_claimed', 'La unidad ya fue reclamada', { unit: item.unit });
      sealed.push({ unit: item.unit, keyAddress, ...(await box.seal(item.key, vault, editionId, item.unit)) });
    }
    await store.putUnits(vault, editionId, sealed, now());
    return json({ editionId, stored: sealed.length, units: sealed.map((u) => u.unit) });
  }

  async function status(editionId: number) {
    requireVault();
    const rows = await store.editionUnits(vault, editionId);
    const units = rows.map((r) => ({ unit: r.unit, status: r.dead ? 'unusable' : r.orderId === null ? 'available' : 'assigned' }));
    const count = (s: string) => units.filter((u) => u.status === s).length;
    return json({ editionId, chainId, digital: rows.length > 0, total: rows.length, assigned: count('assigned'), available: count('available'), units }, {}, PUBLIC_CACHE);
  }

  async function reveal(req: Request, orderId: number) {
    const box = requireVault();
    const { address, commit } = await authorize(req, 'vault.reveal', orderId, 0);

    const order = await chain.order(orderId);
    if (!order) throw notFound('Pedido inexistente');
    if (!same(order.buyer, address)) throw new ApiError(403, 'not_buyer', 'Sólo la wallet que compró puede ver este QR');
    await commit();
    if (order.status !== 'shipped' && order.status !== 'completed') {
      // Reembolsado o resuelto por el árbitro: las unidades vuelven a quedar libres.
      if (order.status === 'refunded' || order.status === 'resolved') await store.release(vault, [orderId]);
      throw new ApiError(409, 'order_not_deliverable', 'El pedido no permite ver el QR', { status: order.status });
    }
    const editionId = order.listingId;
    if (!(await chain.edition(editionId))) throw new ApiError(404, 'no_edition', 'La publicación no tiene edición NFT');
    if ((await store.editionUnits(vault, editionId)).length === 0) throw new ApiError(404, 'no_digital_delivery', 'La tienda no cargó QR digitales');

    const claimed = await chain.claimedOfOrder(orderId);
    const target = Math.max(0, order.qty - claimed);
    let usable: VaultRow[] = [];
    let released = false;
    /** Se agotaron las vueltas sin terminar de revisar. */
    let unfinished = true;
    /** Reclamadas o con la llave distinta on-chain: no sirven en esta petición. Sólo las reclamadas se guardan así. */
    const bad = new Set<number>();
    let mismatched = false;
    // Contrasta con la cadena las unidades del pedido y las libres candidatas antes de asignar.
    for (let round = 0; round < MAX_ROUNDS; round++) {
      const rows = (await store.editionUnits(vault, editionId)).filter((r) => !r.dead && !bad.has(r.unit));
      const held = rows.filter((r) => r.orderId === orderId);
      const spare = target > 0 ? Math.max(0, target - held.length) + SPARE_CANDIDATES : 0;
      const candidates = [...held, ...rows.filter((r) => r.orderId === null).slice(0, spare)];
      const onchain = candidates.length ? await chain.units(editionId, candidates.map((r) => r.unit)) : [];
      const good: number[] = [];
      const spent: number[] = [];
      const before = bad.size;
      candidates.forEach((r, i) => {
        if (onchain[i]!.claimed) spent.push(r.unit);
        else if (same(onchain[i]!.key, r.keyAddress)) return void good.push(r.unit);
        else mismatched = true;
        bad.add(r.unit);
      });
      // Reclamada no tiene vuelta atrás; una llave distinta puede ser un RPC atrasado o una resubida en curso.
      if (spent.length) await store.markDead(vault, editionId, spent);
      await store.assign(vault, editionId, orderId, target, good);
      usable = (await store.orderUnits(vault, orderId)).filter((r) => !r.dead && good.includes(r.unit));
      if (usable.length >= target) {
        unfinished = false;
        break;
      }
      if (bad.size > before) continue;
      if (released || !(await releaseDeadOrders(editionId, orderId))) {
        unfinished = false;
        break;
      }
      released = true;
    }
    if (usable.length >= target) {
      usable = usable.slice(0, target);
      // Lo que sobra (p. ej. reclamó con el QR físico) vuelve a quedar libre.
      await store.keepOnly(vault, orderId, usable.map((r) => r.unit));
    }
    if (target > 0 && usable.length === 0) {
      if (unfinished || mismatched) throw new ApiError(409, 'units_retry', 'Aún no se pudo asignar tu QR: reintenta en unos minutos');
      throw new ApiError(409, 'units_unavailable', 'No quedan unidades digitales para este pedido');
    }

    let units;
    try {
      units = await Promise.all(usable.map(async (r) => ({ editionId, unit: r.unit, key: await box.open(r, vault, editionId, r.unit) })));
    } catch {
      console.error(`[vault] no se pudo descifrar la edición ${editionId} (¿cambió VAULT_KEY?)`);
      throw new ApiError(503, 'vault_unavailable', 'La entrega digital no está disponible');
    }
    return json({ orderId, listingId: order.listingId, editionId, chainId, qty: order.qty, claimed, missing: target - units.length, units });
  }

  /**
   * Libera las unidades de pedidos que ya no las necesitan: todas las de los reembolsados, resueltos o reclamados por
   * completo, y el exceso sobre `qty - claimed` de los demás. Recorre todos los pedidos con unidades, por tandas.
   * Devuelve si liberó alguna.
   */
  async function releaseDeadOrders(editionId: number, currentOrder: number): Promise<boolean> {
    const held = new Map<number, UnitState[]>();
    for (const r of await store.editionUnits(vault, editionId)) {
      if (r.orderId === null || r.orderId === currentOrder || r.dead) continue;
      held.set(r.orderId, [...(held.get(r.orderId) ?? []), r]);
    }
    const holders = [...held.keys()];
    let freed = false;
    for (let i = 0; i < holders.length; i += ORDER_CHUNK) {
      const chunk = holders.slice(i, i + ORDER_CHUNK);
      const states = await chain.orderStates(chunk);
      const gone: number[] = [];
      const over: { orderId: number; target: number; rows: UnitState[] }[] = [];
      chunk.forEach((orderId, j) => {
        const o = states[j];
        if (!o) return;
        const rows = held.get(orderId)!;
        if (o.status === 'refunded' || o.status === 'resolved' || o.claimed >= o.qty) gone.push(orderId);
        else if (rows.length > o.qty - o.claimed) over.push({ orderId, target: o.qty - o.claimed, rows });
      });
      if (gone.length) await store.release(vault, gone);
      freed ||= gone.length > 0;
      if (over.length) freed = (await releaseExcess(editionId, over)) || freed;
    }
    return freed;
  }

  /** Las reclamadas no cuentan como exceso; entre las vivas se conservan primero las que coinciden con la cadena. */
  async function releaseExcess(editionId: number, over: { orderId: number; target: number; rows: UnitState[] }[]): Promise<boolean> {
    const all = over.flatMap((o) => o.rows);
    const states = await chain.units(editionId, all.map((r) => r.unit));
    const onchain = new Map(all.map((r, i) => [r.unit, states[i]!]));
    const spent = all.filter((r) => onchain.get(r.unit)!.claimed).map((r) => r.unit);
    if (spent.length) await store.markDead(vault, editionId, spent);
    let freed = false;
    for (const { orderId, target, rows } of over) {
      const matches = (r: UnitState) => Number(same(onchain.get(r.unit)!.key, r.keyAddress));
      const live = rows.filter((r) => !onchain.get(r.unit)!.claimed).sort((a, b) => matches(b) - matches(a) || a.unit - b.unit);
      if (live.length <= target) continue;
      await store.keepOnly(vault, orderId, live.slice(0, target).map((r) => r.unit));
      freed = true;
    }
    return freed;
  }

  function reviewView(listing: ListingRecord, review: Review | undefined) {
    const stale = !!review && !same(review.metadataHash, listing.metadataHash);
    return {
      listingId: listing.id,
      metadataHash: listing.metadataHash,
      hasDeclaration: !!listing.metadata?.production,
      status: review && !stale ? review.decision : ('pending' as const),
      stale,
      review: review ? { decision: review.decision, note: review.note, reviewer: review.reviewer, metadataHash: review.metadataHash, createdAt: review.createdAt } : null,
    };
  }

  async function getReview(listingId: number) {
    const listing = indexer.state.listings[listingId];
    if (!listing) throw notFound('Publicación inexistente');
    return reviewView(listing, (await store.latestReviews(reviewScope, listingId)).get(listingId));
  }

  async function submitReview(req: Request, listingId: number) {
    const { address, body, commit } = await authorize(req, 'review.submit', listingId, MAX_REVIEW_BYTES);
    const input = parseBody(reviewBody, body);
    if (!(await chain.isReviewer(address))) throw new ApiError(403, 'not_reviewer', 'Sólo un administrador o verificador puede revisar');
    const onchain = await chain.listing(listingId);
    if (!onchain) throw notFound('Publicación inexistente');
    // Separación de funciones: nadie revisa su propia declaración.
    if (same(onchain.seller, address)) throw new ApiError(403, 'self_review', 'No puedes revisar tu propia publicación');
    await commit();
    if (!same(onchain.metadataHash, input.metadataHash)) throw new ApiError(409, 'metadata_changed', 'La publicación cambió: vuelve a revisarla');
    const listing = indexer.state.listings[listingId];
    if (!listing || listing.metadataStatus === 'pending' || !same(listing.metadataHash, input.metadataHash)) {
      throw new ApiError(409, 'not_indexed', 'La publicación aún se está procesando');
    }
    if (!listing.metadata?.production) throw new ApiError(422, 'no_declaration', 'La publicación no declara su producción');
    await store.addReview(reviewScope, { listingId, decision: input.decision, note: input.note, reviewer: address, metadataHash: input.metadataHash, createdAt: now() });
    return json(await getReview(listingId), { status: 201 });
  }

  async function listReviews(params: Record<string, string>) {
    const q = reviewsQuery.parse(params);
    const reviews = await store.latestReviews(reviewScope);
    const all = Object.values(indexer.state.listings)
      .filter((l) => l.metadata?.production && l.status !== 'closed' && !deps.hidden.has(l.seller.toLowerCase()))
      .sort((a, b) => b.id - a.id)
      .map((l) => ({ record: l, view: reviewView(l, reviews.get(l.id)) }));
    const counts = { pending: 0, approved: 0, rejected: 0, needs_info: 0 };
    for (const { view } of all) counts[view.status]++;
    const matching = q.status ? all.filter((x) => x.view.status === q.status) : all;
    const offset = q.cursor ? Number(q.cursor) : 0;
    const items = matching.slice(offset, offset + q.limit).map(({ record, view }) => ({ ...view, listing: toListingDto(record, indexer.state, deps.policy) }));
    return json({ items, total: matching.length, nextCursor: offset + q.limit < matching.length ? String(offset + q.limit) : null, counts }, {}, PUBLIC_CACHE);
  }

  async function dispatch(req: Request, path: string, params: Record<string, string>): Promise<Response | null> {
    const get = req.method === 'GET';
    const post = req.method === 'POST';
    let m = /^\/v1\/vault\/orders\/(\d{1,9})\/reveal$/.exec(path);
    if (m && post) return reveal(req, Number(m[1]));
    m = /^\/v1\/vault\/(\d{1,9})$/.exec(path);
    if (m && post) return deliver(req, Number(m[1]));
    if (m && get) return status(Number(m[1]));
    m = /^\/v1\/reviews\/(\d{1,9})$/.exec(path);
    if (m && post) return submitReview(req, Number(m[1]));
    if (m && get) return json(await getReview(Number(m[1])), {}, PUBLIC_CACHE);
    if (path === '/v1/reviews' && get) return listReviews(params);
    return null;
  }

  return {
    features: { vault: !!(deps.productNft && cipher), reviews: true },
    async handle(req: Request, path: string, params: Record<string, string>): Promise<Response | null> {
      try {
        return await dispatch(req, path, params);
      } catch (e) {
        if (e instanceof ApiError || e instanceof z.ZodError) throw e;
        // Sólo el nombre: el mensaje de una librería podría incluir datos de la petición.
        console.error(`[private] error inesperado ${e instanceof Error ? e.name : typeof e}`);
        throw new ApiError(500, 'internal', 'Error interno');
      }
    },
  };
}
