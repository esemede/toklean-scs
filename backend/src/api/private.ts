/**
 * Rutas con estado propio: bóveda de entrega del QR y revisión de declaraciones (contrato en docs/API-VAULT-REVIEWS.md).
 * Aquí viajan llaves privadas: no se registran cuerpos, llaves ni mensajes de error de librerías.
 */
import type { Address, Hex } from 'viem';
import { privateKeyToAccount } from 'viem/accounts';
import { z } from 'zod';
import { AuthError, RateLimiter, verifySignedRequest, type SignedAction } from '../auth.ts';
import type { Indexer } from '../indexer/indexer.ts';
import { sha256Hex } from '../metadata/schema.ts';
import type { UriPolicy } from '../metadata/uri.ts';
import type { ListingRecord } from '../types.ts';
import type { VaultChain } from '../vault/chain.ts';
import { parseVaultKey, VaultCipher } from '../vault/crypto.ts';
import { DECISIONS, type Review, type VaultRow, type VaultStore } from '../vault/store.ts';
import { toListingDto } from './dto.ts';
import { ApiError, json, readBody } from './http.ts';

export const MAX_VAULT_ITEMS = 50;
const MAX_VAULT_BYTES = 16 * 1024;
const MAX_REVIEW_BYTES = 8 * 1024;
const PER_ADDRESS_PER_HOUR = 60;
const PER_IP_PER_HOUR = 120;
const GLOBAL_PER_HOUR = 2000;
/** Unidades libres extra que se comprueban on-chain por vuelta, y vueltas máximas (subrequests acotadas en Workers). */
const SPARE_CANDIDATES = 20;
const MAX_ROUNDS = 5;

export interface PrivateOptions {
  chain: VaultChain;
  store: VaultStore;
  /** Secreto VAULT_KEY (32 bytes en base64). Sin él, o sin ProductNFT, la bóveda no funciona. */
  vaultKey?: string;
}

interface Deps extends PrivateOptions {
  indexer: Indexer;
  policy: UriPolicy;
  chainId: number;
  productNft?: string;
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
  const cipher = keyBytes ? new VaultCipher(keyBytes) : null;
  const perIp = new RateLimiter(PER_IP_PER_HOUR);
  const perAddress = new RateLimiter(PER_ADDRESS_PER_HOUR);
  const global = new RateLimiter(GLOBAL_PER_HOUR);

  const limited = () => new ApiError(429, 'rate_limited', 'Demasiadas solicitudes, intenta más tarde');

  /** Límite por IP, cuerpo, firma, nonce de un solo uso y límite por cuenta, en ese orden. */
  async function authorize(req: Request, action: SignedAction, id: number, maxBytes: number) {
    const t = now();
    const ip = req.headers.get('cf-connecting-ip');
    if ((ip && !perIp.take(ip, t)) || !global.take('*', t)) throw limited();
    const body = maxBytes ? await readBody(req, maxBytes) : new Uint8Array();
    let signed;
    try {
      signed = await verifySignedRequest(
        req.headers.get('authorization'),
        { action, chainId, id, ...(maxBytes ? { sha256: sha256Hex(body) } : {}) },
        t,
        chain.verifySignature,
      );
    } catch (e) {
      if (e instanceof AuthError) throw new ApiError(401, `auth_${e.code}`, e.message);
      throw e;
    }
    const address = signed.address.toLowerCase() as Address;
    if (!(await store.useNonce(`${address}:${signed.nonce}`, signed.expires, t))) throw new ApiError(401, 'auth_replay', 'Esta firma ya se usó');
    if (!perAddress.take(address, t)) throw limited();
    return { address, body };
  }

  function requireVault(): VaultCipher {
    if (!deps.productNft) throw notFound('Este backend no tiene bóveda de QR');
    if (!cipher) throw new ApiError(503, 'vault_unavailable', 'La entrega digital no está configurada');
    return cipher;
  }

  async function deliver(req: Request, editionId: number) {
    const box = requireVault();
    const { address, body } = await authorize(req, 'vault.deliver', editionId, MAX_VAULT_BYTES);
    const { items } = parseBody(deliverBody, body);

    const listing = await chain.listing(editionId);
    if (!listing) throw notFound('Publicación inexistente');
    if (!same(listing.seller, address)) throw new ApiError(403, 'not_seller', 'Sólo el vendedor de la publicación puede cargar sus QR');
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
      sealed.push({ unit: item.unit, keyAddress, ...(await box.seal(item.key, chainId, editionId, item.unit)) });
    }
    await store.putUnits(chainId, editionId, sealed, now());
    return json({ editionId, stored: sealed.length, units: sealed.map((u) => u.unit) });
  }

  async function status(editionId: number) {
    requireVault();
    const rows = await store.editionUnits(chainId, editionId);
    const units = rows.map((r) => ({ unit: r.unit, status: r.dead ? 'unusable' : r.orderId === null ? 'available' : 'assigned' }));
    const count = (s: string) => units.filter((u) => u.status === s).length;
    return json({ editionId, chainId, digital: rows.length > 0, total: rows.length, assigned: count('assigned'), available: count('available'), units });
  }

  async function reveal(req: Request, orderId: number) {
    const box = requireVault();
    const { address } = await authorize(req, 'vault.reveal', orderId, 0);

    const order = await chain.order(orderId);
    if (!order) throw notFound('Pedido inexistente');
    if (!same(order.buyer, address)) throw new ApiError(403, 'not_buyer', 'Sólo la wallet que compró puede ver este QR');
    if (order.status !== 'shipped' && order.status !== 'completed') {
      // Reembolsado o resuelto por el árbitro: las unidades vuelven a quedar libres.
      if (order.status === 'refunded' || order.status === 'resolved') await store.release(chainId, [orderId]);
      throw new ApiError(409, 'order_not_deliverable', 'El pedido no permite ver el QR', { status: order.status });
    }
    const editionId = order.listingId;
    if (!(await chain.edition(editionId))) throw new ApiError(404, 'no_edition', 'La publicación no tiene edición NFT');
    if ((await store.editionUnits(chainId, editionId)).length === 0) throw new ApiError(404, 'no_digital_delivery', 'La tienda no cargó QR digitales');

    const claimed = await chain.claimedOfOrder(orderId);
    const target = Math.max(0, order.qty - claimed);
    let usable: VaultRow[] = [];
    let released = false;
    // Contrasta con la cadena las unidades del pedido y las libres candidatas antes de asignar; las que ya no sirven
    // (reclamadas o con la llave rotada) se descartan.
    for (let round = 0; round < MAX_ROUNDS; round++) {
      const rows = (await store.editionUnits(chainId, editionId)).filter((r) => !r.dead);
      const held = rows.filter((r) => r.orderId === orderId);
      const free = rows.filter((r) => r.orderId === null).slice(0, Math.max(0, target - held.length) + SPARE_CANDIDATES);
      const candidates = [...held, ...free];
      const onchain = candidates.length ? await chain.units(editionId, candidates.map((r) => r.unit)) : [];
      const good = new Set<number>();
      const dead: number[] = [];
      candidates.forEach((r, i) => (onchain[i]!.claimed || !same(onchain[i]!.key, r.keyAddress) ? dead.push(r.unit) : good.add(r.unit)));
      if (dead.length) await store.markDead(chainId, editionId, dead);
      await store.assign(chainId, editionId, orderId, target);
      usable = (await store.orderUnits(chainId, orderId)).filter((r) => !r.dead && good.has(r.unit));
      if (usable.length >= target) break;
      if (dead.length) continue;
      if (released || !(await releaseDeadOrders(editionId, orderId))) break;
      released = true;
    }
    usable = usable.slice(0, target);
    if (target > 0 && usable.length === 0) throw new ApiError(409, 'units_unavailable', 'No quedan unidades digitales para este pedido');

    let units;
    try {
      units = await Promise.all(usable.map(async (r) => ({ editionId, unit: r.unit, key: await box.open(r, chainId, editionId, r.unit) })));
    } catch {
      console.error(`[vault] no se pudo descifrar la edición ${editionId} (¿cambió VAULT_KEY?)`);
      throw new ApiError(503, 'vault_unavailable', 'La entrega digital no está disponible');
    }
    return json({ orderId, listingId: order.listingId, editionId, chainId, qty: order.qty, claimed, missing: target - units.length, units });
  }

  /** Libera las unidades de pedidos que on-chain ya se reembolsaron. Devuelve si liberó alguna. */
  async function releaseDeadOrders(editionId: number, currentOrder: number): Promise<boolean> {
    const rows = await store.editionUnits(chainId, editionId);
    const holders = [...new Set(rows.flatMap((r) => (r.orderId !== null && r.orderId !== currentOrder && !r.dead ? [r.orderId] : [])))].slice(0, 90);
    const orders = await Promise.all(holders.map((id) => chain.order(id)));
    const gone = holders.filter((_, i) => orders[i]?.status === 'refunded' || orders[i]?.status === 'resolved');
    if (gone.length) await store.release(chainId, gone);
    return gone.length > 0;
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
    return reviewView(listing, (await store.latestReviews(chainId, listingId)).get(listingId));
  }

  async function submitReview(req: Request, listingId: number) {
    const { address, body } = await authorize(req, 'review.submit', listingId, MAX_REVIEW_BYTES);
    const input = parseBody(reviewBody, body);
    if (!(await chain.isReviewer(address))) throw new ApiError(403, 'not_reviewer', 'Sólo un administrador o verificador puede revisar');
    const onchain = await chain.listing(listingId);
    if (!onchain) throw notFound('Publicación inexistente');
    // Separación de funciones: nadie revisa su propia declaración.
    if (same(onchain.seller, address)) throw new ApiError(403, 'self_review', 'No puedes revisar tu propia publicación');
    if (!same(onchain.metadataHash, input.metadataHash)) throw new ApiError(409, 'metadata_changed', 'La publicación cambió: vuelve a revisarla');
    const listing = indexer.state.listings[listingId];
    if (!listing || listing.metadataStatus === 'pending' || !same(listing.metadataHash, input.metadataHash)) {
      throw new ApiError(409, 'not_indexed', 'La publicación aún se está procesando');
    }
    if (!listing.metadata?.production) throw new ApiError(422, 'no_declaration', 'La publicación no declara su producción');
    await store.addReview(chainId, { listingId, decision: input.decision, note: input.note, reviewer: address, metadataHash: input.metadataHash, createdAt: now() });
    return json(await getReview(listingId), { status: 201 });
  }

  async function listReviews(params: Record<string, string>) {
    const q = reviewsQuery.parse(params);
    const reviews = await store.latestReviews(chainId);
    const all = Object.values(indexer.state.listings)
      .filter((l) => l.metadata?.production && l.status !== 'closed' && !deps.hidden.has(l.seller.toLowerCase()))
      .sort((a, b) => b.id - a.id)
      .map((l) => ({ record: l, view: reviewView(l, reviews.get(l.id)) }));
    const counts = { pending: 0, approved: 0, rejected: 0, needs_info: 0 };
    for (const { view } of all) counts[view.status]++;
    const matching = q.status ? all.filter((x) => x.view.status === q.status) : all;
    const offset = q.cursor ? Number(q.cursor) : 0;
    const items = matching.slice(offset, offset + q.limit).map(({ record, view }) => ({ ...view, listing: toListingDto(record, indexer.state, deps.policy) }));
    return json({ items, total: matching.length, nextCursor: offset + q.limit < matching.length ? String(offset + q.limit) : null, counts });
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
    if (m && get) return json(await getReview(Number(m[1])));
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
