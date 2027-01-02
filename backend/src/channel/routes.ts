/**
 * Canal privado de pedidos y operaciones, y banco simulado. El permiso sale siempre de la cadena.
 * Aquí no se registran cuerpos ni mensajes de error de librerías.
 */
import type { Address } from 'viem';
import { z } from 'zod';
import { ApiError, json } from '../api/http.ts';
import { parseJson, type Authorize, type Signed } from '../api/signed.ts';
import { sniffImage } from '../api/upload.ts';
import type { OnchainOrder, OnchainTrade, TradeChain } from '../compraventa/chain.ts';
import { stripImageMetadata } from '../media/strip.ts';
import { canonicalize } from '../metadata/schema.ts';
import type { Scope } from '../vault/store.ts';
import { toBase64, type TradeCipher } from './crypto.ts';
import { commitmentOf, fakeAccount, fakeDelivery, fakeTracking, newOperationNumber, newSalt, payoutData } from './simulated.ts';
import type { ChannelRecord, ChannelStore, Context, RecordKey } from './store.ts';

export const MAX_EVIDENCE_IMAGE = 500 * 1024;
export const MAX_EVIDENCE_IMAGES = 3;
const MAX_BYTES = 16 * 1024;
const MAX_TRANSFERS = 3;
/** Datos de cobro preparados y aún no usados en la cadena, por wallet. */
export const MAX_UNUSED_PAYOUTS = 5;
const PURGE_LIMIT = 200;
/** La reversa del banco simulado aparece pasado este tiempo. */
export const REVERSAL_DELAY = 120;
const PAYOUT_UNUSED_TTL = 7 * 86_400;

const orderBody = z.discriminatedUnion('type', [
  z.strictObject({ type: z.literal('delivery') }),
  z.strictObject({ type: z.literal('tracking') }),
  z.strictObject({ type: z.literal('evidence'), text: z.string().trim().min(1).max(2000) }),
]);
const tradeBody = z.discriminatedUnion('type', [
  z.strictObject({ type: z.literal('payout') }),
  z.strictObject({ type: z.literal('evidence'), text: z.string().trim().min(1).max(2000) }),
]);
const transferBody = z.strictObject({
  case: z.enum(['correct', 'partial', 'third_party', 'no_credit', 'reversed']),
  operationNumber: z.string().max(40).optional(),
});

export interface ChannelDeps {
  chain: TradeChain;
  store: ChannelStore;
  /** `null`: sin `TRADE_DATA_KEY` válida. */
  cipher: TradeCipher | null;
  /** Contratos dueños de los ids (en minúsculas); ausente = esa parte no está activa. */
  orders?: Scope;
  trades?: Scope;
  authorize: Authorize;
  now: () => number;
  /** Lo que sabe el índice: cierre y disputa de un pedido u operación. */
  history: History;
  /** Compromisos de cobro que alguna oferta u operación usa (según el índice). */
  usedCommitments(): Set<string>;
}

const same = (a: string, b: string) => a.toLowerCase() === b.toLowerCase();
const context = (scope: Scope, k: RecordKey) => `toklean.trade|${scope.chainId}|${scope.contract}|${k.context}|${k.type}|${k.ref}|${k.slot}|${k.author}|${k.commitment}`;
const forbidden = (code: string, message: string) => new ApiError(403, code, message);
const duplicated = () => new ApiError(409, 'already_submitted', 'Ese dato ya está guardado');
const invalidState = (status: string) => new ApiError(409, 'invalid_state', 'El estado no permite guardar este dato', { status });

const ORDER_CLOSED = ['completed', 'refunded', 'resolved'];
const TRADE_CLOSED = ['released', 'cancelled', 'resolved'];

type Kind = 'order' | 'trade';
export type History = (kind: Kind, id: number) => { closedAt?: number; disputed?: boolean } | undefined;

export function channelRoutes(deps: ChannelDeps) {
  const { chain, store, authorize, now } = deps;

  function cipher(): TradeCipher {
    if (!deps.cipher) throw new ApiError(503, 'private_channel_unavailable', 'El canal privado no está configurado');
    return deps.cipher;
  }
  function scopeOf(kind: Kind): Scope {
    const s = kind === 'order' ? deps.orders : deps.trades;
    if (!s) throw new ApiError(404, 'not_found', 'Ruta inexistente');
    return s;
  }
  async function find(kind: Kind, id: number): Promise<OnchainOrder | OnchainTrade> {
    const found = kind === 'order' ? await chain.order(id) : await chain.trade(id);
    if (!found) throw new ApiError(404, 'not_found', kind === 'order' ? 'Pedido inexistente' : 'Operación inexistente');
    return found;
  }
  const party = (o: { buyer: string; seller: string }, a: string) => (same(o.buyer, a) ? 'buyer' : same(o.seller, a) ? 'seller' : null);

  async function write(scope: Scope, key: RecordKey, plain: Uint8Array, meta = '', expiresAt: number | null = null): Promise<boolean> {
    return store.insert(scope, { ...key, ...(await cipher().seal(plain, context(scope, key))), meta, createdAt: now(), expiresAt });
  }
  const utf8 = (s: string) => new TextEncoder().encode(s);
  async function open(scope: Scope, r: ChannelRecord): Promise<Uint8Array> {
    try {
      return await cipher().open(r, context(scope, r));
    } catch {
      console.error(`[channel] no se pudo descifrar ${r.context} ${r.ref} (¿fila copiada o clave cambiada?)`);
      throw new ApiError(503, 'private_channel_unavailable', 'No se pudo leer el dato');
    }
  }
  const openText = async (scope: Scope, r: ChannelRecord) => new TextDecoder().decode(await open(scope, r));
  const openJson = async (scope: Scope, r: ChannelRecord) => JSON.parse(await openText(scope, r)) as Record<string, unknown>;

  // ------------------------------------------------------------------ escritura

  const base = (kind: Context, ref: number, author: Address): Omit<RecordKey, 'type'> => ({ context: kind, ref, author, slot: 0, commitment: '' });

  async function writeOrder(req: Request, id: number) {
    const scope = scopeOf('order');
    cipher();
    const { address, body, commit } = await authorize(req, 'order.write', id, MAX_BYTES);
    const input = parseJson(orderBody, body);
    const order = (await find('order', id)) as OnchainOrder;
    const role = party(order, address);
    if (!role) throw forbidden('not_party', 'No eres parte de este pedido');
    if (input.type === 'delivery' && role !== 'buyer') throw forbidden('not_buyer', 'Los datos de entrega los guarda el comprador');
    if (input.type === 'tracking' && role !== 'seller') throw forbidden('not_seller', 'El seguimiento lo guarda el vendedor');
    await commit();
    const allowed = input.type === 'delivery' ? ['paid'] : input.type === 'tracking' ? ['paid', 'shipped'] : ['disputed'];
    if (!allowed.includes(order.status)) throw invalidState(order.status);
    const key = { ...base('order', id, address), type: input.type };
    if (input.type === 'evidence') {
      if (!(await write(scope, key, utf8(input.text)))) throw new ApiError(409, 'already_submitted', 'Ya aportaste tu relato');
      return json({ ok: true }, { status: 201 });
    }
    const seed = `${scope.contract}:${id}`;
    const data = input.type === 'delivery' ? fakeDelivery(seed) : fakeTracking(seed);
    if (!(await write(scope, key, utf8(canonicalize(data))))) throw duplicated();
    return json({ data }, { status: 201 });
  }

  async function writeTrade(req: Request, id: number) {
    const scope = scopeOf('trade');
    cipher();
    const { address, body, commit } = await authorize(req, 'trade.write', id, MAX_BYTES);
    const input = parseJson(tradeBody, body);
    const trade = (await find('trade', id)) as OnchainTrade;
    if (!party(trade, address)) throw forbidden('not_party', 'No eres parte de esta operación');
    await commit();
    if (input.type === 'payout') throw new ApiError(409, 'payout_locked', 'Los datos de cobro quedaron fijados al tomar la operación');
    if (trade.status !== 'disputed') throw invalidState(trade.status);
    if (!(await write(scope, { ...base('trade', id, address), type: 'evidence' }, utf8(input.text)))) {
      throw new ApiError(409, 'already_submitted', 'Ya aportaste tu relato');
    }
    return json({ ok: true }, { status: 201 });
  }

  async function writeImage(req: Request, kind: Kind, id: number, slot: number) {
    const scope = scopeOf(kind);
    cipher();
    const { address, body, commit } = await authorize(req, `${kind}.write`, id, MAX_EVIDENCE_IMAGE);
    if (slot >= MAX_EVIDENCE_IMAGES) throw new ApiError(422, 'invalid_body', `Máximo ${MAX_EVIDENCE_IMAGES} imágenes`);
    const type = sniffImage(body);
    const checked = type && stripImageMetadata(body, type);
    if (!checked) throw new ApiError(415, 'unsupported_media', 'Sólo PNG, JPEG o WebP completos');
    if (checked.hadExif) throw new ApiError(422, 'exif_present', 'La imagen trae metadatos (EXIF): quítalos antes de enviarla');
    const found = await find(kind, id);
    if (!party(found, address)) throw forbidden('not_party', 'No eres parte');
    await commit();
    if (found.status !== 'disputed') throw invalidState(found.status);
    // Se guarda lo limpio: también se descartan otros metadatos que no son EXIF (texto, IPTC).
    if (!(await write(scope, { ...base(kind, id, address), type: 'image', slot }, checked.bytes, type))) {
      throw new ApiError(409, 'already_submitted', 'Ese espacio ya tiene una imagen');
    }
    return json({ ok: true, slot }, { status: 201 });
  }

  async function createPayout(req: Request) {
    const scope = scopeOf('trade');
    cipher();
    const { address, commit } = await authorize(req, 'payout.create', 0);
    await commit();
    const used = deps.usedCommitments();
    const unused = (await store.payoutCommitments(scope, address)).filter((c) => !used.has(c));
    if (unused.length >= MAX_UNUSED_PAYOUTS) throw new ApiError(409, 'too_many_payouts', `Máximo ${MAX_UNUSED_PAYOUTS} datos de cobro sin usar`);
    const salt = newSalt();
    const data = payoutData(scope.chainId, scope.contract, address);
    const commitment = commitmentOf(salt, data);
    if (!(await write(scope, { context: 'payout', ref: 0, type: 'payout', author: address, slot: 0, commitment }, utf8(canonicalize({ salt, data }))))) throw duplicated();
    return json({ commitment, salt, data }, { status: 201 });
  }

  // ------------------------------------------------------------------ banco simulado

  async function transfer(req: Request, id: number) {
    const scope = scopeOf('trade');
    cipher();
    const { address, body, commit } = await authorize(req, 'trade.write', id, MAX_BYTES);
    const input = parseJson(transferBody, body);
    const trade = (await find('trade', id)) as OnchainTrade;
    if (!same(trade.buyer, address)) throw forbidden('not_buyer', 'Sólo el comprador simula la transferencia');
    await commit();
    if (trade.status !== 'awaiting_payment') throw invalidState(trade.status);
    const mine = await store.find(scope, { context: 'trade', ref: id, type: 'receipt' });
    if (input.operationNumber) {
      const used = await store.operationTrade(scope, input.operationNumber);
      if (used !== null && used !== id) throw new ApiError(409, 'receipt_reused', 'Ese número de operación ya se usó');
      for (const r of mine) {
        const stored = await openJson(scope, r);
        const data = JSON.parse(String(stored.data)) as { operationNumber: string };
        if (data.operationNumber === input.operationNumber) return json({ operationNumber: data.operationNumber, commitment: r.meta, ...stored });
      }
      throw new ApiError(422, 'invalid_body', 'Los números de operación los genera el banco simulado');
    }
    if (mine.length >= MAX_TRANSFERS) throw new ApiError(409, 'too_many_transfers', `Máximo ${MAX_TRANSFERS} transferencias por operación`);

    const operationNumber = newOperationNumber();
    if (!(await store.addOperation(scope, operationNumber, id))) throw duplicated();
    const t = now();
    const from = input.case === 'third_party' ? fakeAccount(`third:${address}`).holder : fakeAccount(address).holder;
    const clp = input.case === 'partial' ? Math.floor(trade.clp * 0.8) : trade.clp;
    const code = tradeCode(scope, id);
    const data = canonicalize({ simulated: true, operationNumber, tradeId: id, code, from, to: fakeAccount(trade.seller).account, clp, at: t });
    const salt = newSalt();
    const commitment = commitmentOf(salt, data);
    const slot = mine.length;
    // El compromiso va en `meta` para que dos transferencias simultáneas no ocupen el mismo espacio.
    if (!(await write(scope, { ...base('trade', id, address), type: 'receipt', slot }, utf8(canonicalize({ salt, data })), commitment))) throw duplicated();

    // Cartola del vendedor. "Comprobante sin abono" no deja rastro en ella.
    const entry = async (kind: 'credit' | 'reversal', at: number, n: number) => {
      const saved = await write(
        scope,
        { context: 'bank', ref: id, type: 'entry', author: address, slot: n, commitment: '' },
        utf8(canonicalize({ tradeId: id, operationNumber, code, from, clp: kind === 'credit' ? clp : -clp, at, kind })),
        trade.seller.toLowerCase(),
      );
      if (!saved) throw duplicated();
    };
    if (input.case !== 'no_credit') await entry('credit', t, slot * 2);
    if (input.case === 'reversed') await entry('reversal', t + REVERSAL_DELAY, slot * 2 + 1);
    return json({ operationNumber, commitment, salt, data }, { status: 201 });
  }

  async function statement(req: Request) {
    const scope = scopeOf('trade');
    cipher();
    const { address, commit } = await authorize(req, 'bank.read', 0);
    await commit();
    const rows = await store.find(scope, { context: 'bank', meta: address });
    const entries = (await Promise.all(rows.map((r) => openJson(scope, r))))
      .filter((e) => Number(e.at) <= now())
      .sort((a, b) => Number(b.at) - Number(a.at));
    return json({ simulated: true, account: fakeAccount(address), entries });
  }

  // ------------------------------------------------------------------ lectura

  /** Relatos e imágenes de las partes en `authors`. */
  async function evidence(scope: Scope, kind: Kind, id: number, authors: Set<string>) {
    const texts = await store.find(scope, { context: kind, ref: id, type: 'evidence' });
    const images = await store.find(scope, { context: kind, ref: id, type: 'image' });
    const out = [];
    for (const author of authors) {
      const text = texts.find((r) => r.author === author);
      const mine = images.filter((r) => r.author === author).sort((a, b) => a.slot - b.slot);
      if (!text && !mine.length) continue;
      const files = [];
      for (const r of mine) files.push({ slot: r.slot, contentType: r.meta, base64: toBase64(await open(scope, r)) });
      out.push({ author, text: text ? await openText(scope, text) : null, images: files });
    }
    return out;
  }

  /** Parte (no cerrada) o árbitro (sólo en disputa, con registro del acceso). */
  async function reader(req: Request, kind: Kind, id: number) {
    const scope = scopeOf(kind);
    cipher();
    const signed: Signed = await authorize(req, `${kind}.read`, id);
    const found = await find(kind, id);
    const address = signed.address;
    let role: 'buyer' | 'seller' | 'arbiter' | null = party(found, address);
    if (!role) {
      // En P2P, quien no puede fallar todavía (`rulesFrom`) tampoco puede leer.
      const arbiter =
        kind === 'order'
          ? await chain.hasRole('arbiter', address)
          : ((await chain.hasRole('p2pArbiter', address)) || (now() >= (found as OnchainTrade).deadline && (await chain.hasRole('p2pEscalation', address)))) &&
            (await chain.rulesFrom(address)) <= now();
      if (!arbiter) throw forbidden('not_party', 'No eres parte');
      if (found.status !== 'disputed') throw forbidden('no_open_dispute', 'El árbitro sólo lee mientras hay una disputa abierta');
      role = 'arbiter';
    }
    await signed.commit();
    if ((kind === 'order' ? ORDER_CLOSED : TRADE_CLOSED).includes(found.status)) throw new ApiError(409, 'record_closed', 'La operación terminó: los datos ya no se entregan', { status: found.status });
    if (role === 'arbiter') await store.logAccess(scope, kind, id, address, now());
    const buyer = found.buyer.toLowerCase();
    const seller = found.seller.toLowerCase();
    /** Autores cuyos datos puede ver: la contraparte, o ambas partes el árbitro. */
    const visible = new Set(role === 'arbiter' ? [buyer, seller] : [role === 'buyer' ? seller : buyer]);
    return { scope, found, role, visible, buyer, seller };
  }

  async function readOrder(req: Request, id: number) {
    const { scope, found, role, visible } = await reader(req, 'order', id);
    const one = async (type: 'delivery' | 'tracking') => {
      const r = (await store.find(scope, { context: 'order', ref: id, type })).find((x) => visible.has(x.author));
      return r ? openJson(scope, r) : null;
    };
    const disputed = found.status === 'disputed';
    return json({ role, status: found.status, delivery: await one('delivery'), tracking: await one('tracking'), evidence: disputed ? await evidence(scope, 'order', id, visible) : [] });
  }

  async function readTrade(req: Request, id: number) {
    const { scope, found, role, visible, buyer, seller } = await reader(req, 'trade', id);
    const trade = found as OnchainTrade;
    let payout = null;
    const expired = trade.status === 'awaiting_payment' && now() >= trade.deadline;
    if (role === 'arbiter' || (role === 'buyer' && !expired)) {
      const [r] = await store.find(scope, { context: 'payout', author: seller, commitment: trade.payoutCommitment.toLowerCase() });
      if (r) payout = { commitment: r.commitment, ...(await openJson(scope, r)) };
    }
    const receipts = [];
    for (const r of await store.find(scope, { context: 'trade', ref: id, type: 'receipt' })) {
      const stored = await openJson(scope, r);
      receipts.push({ operationNumber: (JSON.parse(String(stored.data)) as { operationNumber: string }).operationNumber, commitment: r.meta, ...stored });
    }
    return json({
      role,
      status: trade.status,
      code: tradeCode(scope, id),
      payout,
      payer: role === 'buyer' ? null : { holder: fakeAccount(buyer).holder },
      receipts,
      evidence: trade.status === 'disputed' ? await evidence(scope, 'trade', id, visible) : [],
    });
  }

  async function erase(req: Request, kind: Kind, id: number) {
    const scope = scopeOf(kind);
    const { address, commit } = await authorize(req, `${kind}.erase`, id);
    const found = await find(kind, id);
    if (!party(found, address)) throw forbidden('not_party', 'No eres parte');
    await commit();
    const closed = (kind === 'order' ? ORDER_CLOSED : TRADE_CLOSED).includes(found.status);
    // Con disputa (abierta o pasada) se conservan hasta su plazo.
    const disputed = found.status === 'resolved' || !!deps.history(kind, id)?.disputed || (await store.hasDispute(scope, kind, id));
    if (!closed || disputed) throw new ApiError(409, 'record_open', 'Los datos se borran solos al cumplirse su plazo');
    await store.remove(scope, { context: kind, ref: id, author: address });
    return json({ ok: true });
  }

  async function access(kind: Kind, id: number) {
    return json({ items: await store.accessLog(scopeOf(kind), kind, id) });
  }

  async function dispatch(req: Request, path: string): Promise<Response | null> {
    const post = req.method === 'POST';
    if (post && path === '/v1/p2p/payout') return createPayout(req);
    if (post && path === '/v1/private/bank/statement') return statement(req);
    const m = /^\/v1\/private\/(orders|trades)\/(\d{1,9})(?:\/(read|erase|access|transfer|evidence\/(\d)))?$/.exec(path);
    if (!m) return null;
    const kind: Kind = m[1] === 'orders' ? 'order' : 'trade';
    const id = Number(m[2]);
    const op = m[3];
    if (req.method === 'GET') return op === 'access' ? access(kind, id) : null;
    if (!post) return null;
    if (!op) return kind === 'order' ? writeOrder(req, id) : writeTrade(req, id);
    if (op === 'read') return kind === 'order' ? readOrder(req, id) : readTrade(req, id);
    if (op === 'erase') return erase(req, kind, id);
    if (op === 'transfer' && kind === 'trade') return transfer(req, id);
    if (m[4] !== undefined) return writeImage(req, kind, id, Number(m[4]));
    return null;
  }

  return async function handle(req: Request, path: string): Promise<Response | null> {
    try {
      return await dispatch(req, path);
    } catch (e) {
      if (e instanceof ApiError || e instanceof z.ZodError) throw e;
      console.error(`[channel] error inesperado ${e instanceof Error ? e.name : typeof e}`);
      throw new ApiError(500, 'internal', 'Error interno');
    }
  };
}

/** Código único de la operación, para el comentario de la transferencia simulada. */
export const tradeCode = (scope: Scope, tradeId: number) => `TK-${scope.contract.slice(2, 6).toUpperCase()}-${tradeId}`;

// ------------------------------------------------------------------ retención

const DAY = 86_400;
export const RETENTION = { normal: 30 * DAY, disputed: 180 * DAY, max: 365 * DAY, payoutUnused: PAYOUT_UNUSED_TTL };

export interface RetentionDeps {
  chain: TradeChain;
  store: ChannelStore;
  orders?: Scope;
  trades?: Scope;
  history: History;
  /** Datos de cobro (compromisos) que la cadena referencia y cuándo dejaron de usarse (`null`: en uso). `undefined`: índice no listo. */
  payoutUse(): Map<string, { closedAt: number | null; disputed: boolean }> | undefined;
  now: number;
  /** Cuántos pedidos y operaciones se revisan por ejecución (cada uno es una lectura al RPC). */
  limit?: number;
}

/** Un paso que falla se anota y no detiene a los demás (sólo el nombre del error: el mensaje podría traer datos). */
export async function step(name: string, job: () => Promise<unknown>): Promise<boolean> {
  try {
    await job();
    return true;
  } catch (e) {
    console.error(`ALERT retención ${name}: error ${e instanceof Error ? e.name : typeof e}`);
    return false;
  }
}

/** Borra lo vencido y fecha el borrado de lo que terminó. La llama el cron. */
export async function applyRetention(deps: RetentionDeps): Promise<void> {
  const { store, chain, now } = deps;
  const limit = deps.limit ?? 5;
  // Lo primero, borrar: no depende del RPC ni de los índices.
  await step('borrado', () => store.purge(now, RETENTION.max, PURGE_LIMIT));

  for (const kind of ['order', 'trade'] as const) {
    const scope = kind === 'order' ? deps.orders : deps.trades;
    if (!scope) continue;
    let ids: number[] = [];
    await step(`pendientes ${kind}`, async () => void (ids = await store.undated(scope, kind, limit)));
    for (const id of ids) {
      const dated = await step(`${kind} ${id}`, async () => {
        const found = kind === 'order' ? await chain.order(id) : await chain.trade(id);
        const closed = !found || (kind === 'order' ? ORDER_CLOSED : TRADE_CLOSED).includes(found.status);
        const known = deps.history(kind, id);
        // Si el índice conoce la operación pero aún no vio su cierre, se espera: podría faltarle la disputa.
        if (!closed || (found && known && known.closedAt === undefined)) return store.expire(scope, kind, id, null, now);
        const disputed = known?.disputed || found?.status === 'resolved' || (await store.hasDispute(scope, kind, id));
        const until = (known?.closedAt ?? now) + (disputed ? RETENTION.disputed : RETENTION.normal);
        await store.expire(scope, kind, id, until, now);
        if (kind === 'trade') await store.expire(scope, 'bank', id, until, now);
      });
      // Al fondo de la cola, para que uno que siempre falla no tape a los demás.
      if (!dated) await step(`${kind} ${id} (cola)`, () => store.expire(scope, kind, id, null, now));
    }
  }

  const { trades } = deps;
  if (trades) {
    await step('datos de cobro', async () => {
      const use = deps.payoutUse();
      if (!use) return;
      const keep = [...use].filter(([, u]) => u.closedAt === null || u.closedAt + (u.disputed ? RETENTION.disputed : RETENTION.normal) > now).map(([c]) => c);
      await store.removeUnusedPayouts(trades, now - RETENTION.payoutUnused, keep, PURGE_LIMIT);
    });
  }
}
