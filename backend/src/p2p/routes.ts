/** API pública del intercambio P2P (rutas en interfaz.md). */
import { z } from 'zod';
import { ApiError, json } from '../api/http.ts';
import { tradeCode } from '../channel/routes.ts';
import type { OfferRecord, P2PIndexer, TradeRecord } from './indexer.ts';
import { accountHistory, referencePrice } from './views.ts';

const address = z.string().regex(/^0x[0-9a-fA-F]{40}$/);
const page = { limit: z.coerce.number().int().min(1).max(100).default(50), cursor: z.string().regex(/^\d{1,9}$/).optional() };
const offersQuery = z.object({ side: z.enum(['sell', 'buy']).optional(), status: z.enum(['active', 'paused', 'closed']).default('active'), maker: address.optional(), ...page });
const tradesQuery = z.object({ account: address, status: z.enum(['awaiting_payment', 'paid', 'disputed', 'released', 'cancelled', 'resolved']).optional(), ...page });

export interface P2PRouteDeps {
  indexer: P2PIndexer;
  /** `P2PEscrow` en minúsculas (para el código de operación). */
  contract: string;
  hidden: Set<string>;
  suspended(account: string): boolean;
  now: () => number;
}

const lower = (a: string) => a.toLowerCase();

function paginate<T>(all: T[], q: { limit: number; cursor?: string }) {
  const offset = q.cursor ? Number(q.cursor) : 0;
  return { items: all.slice(offset, offset + q.limit), total: all.length, nextCursor: offset + q.limit < all.length ? String(offset + q.limit) : null };
}

export function p2pRoutes(deps: P2PRouteDeps) {
  const { indexer, hidden, now } = deps;
  const scope = () => ({ chainId: indexer.state.chainId, contract: deps.contract });
  const reference = () => referencePrice(indexer.state, hidden, now());

  function offerDto(o: OfferRecord, ref = reference().priceMilli) {
    const { closedAt: _c, ...rest } = o;
    return {
      ...rest,
      exhausted: o.remaining === '0',
      referenceDeviationPct: ref ? Math.round(((Number(o.priceMilli) - Number(ref)) / Number(ref)) * 1000) / 10 : null,
    };
  }
  const tradeDto = (t: TradeRecord) => ({
    id: t.id,
    offerId: t.offerId,
    buyer: t.buyer,
    seller: t.seller,
    clp: t.clp,
    tkln: t.tkln,
    priceMilli: t.priceMilli,
    status: t.status,
    deadline: t.deadline,
    payoutCommitment: t.payoutCommitment,
    receiptCommitment: t.receiptCommitment,
    code: tradeCode(scope(), t.id),
    createdAt: t.createdAt,
    paidAt: t.paidAt ?? null,
    disputedAt: t.disputedAt ?? null,
    closedAt: t.closedAt ?? null,
    buyerBps: t.buyerBps ?? null,
    rulingURI: t.rulingURI ?? null,
  });

  return function handle(req: Request, path: string, params: Record<string, string>): Response | null {
    if (req.method !== 'GET' || !path.startsWith('/v1/p2p/')) return null;
    const cache = 'public, max-age=5';
    const { state } = indexer;
    if (path === '/v1/p2p/offers') {
      const q = offersQuery.parse(params);
      const all = Object.values(state.offers)
        .filter(
          (o) =>
            o.status === q.status &&
            (!q.side || o.side === q.side) &&
            (q.maker ? lower(o.maker) === lower(q.maker) : !hidden.has(lower(o.maker)) && !deps.suspended(o.maker) && (q.status !== 'active' || o.remaining !== '0')),
        )
        .sort((a, b) => b.id - a.id);
      const ref = reference().priceMilli;
      const { items, ...rest } = paginate(all, q);
      return json({ items: items.map((o) => offerDto(o, ref)), ...rest }, {}, cache);
    }
    if (path === '/v1/p2p/trades') {
      const q = tradesQuery.parse(params);
      const me = lower(q.account);
      const all = Object.values(state.trades)
        .filter((t) => (lower(t.buyer) === me || lower(t.seller) === me) && (!q.status || t.status === q.status))
        .sort((a, b) => b.id - a.id);
      const { items, ...rest } = paginate(all, q);
      return json({ items: items.map(tradeDto), ...rest }, {}, cache);
    }
    if (path === '/v1/p2p/reference') return json(reference(), {}, cache);
    const account = /^\/v1\/p2p\/accounts\/(0x[0-9a-fA-F]{40})$/.exec(path);
    if (account) return json(accountHistory(state, account[1]!), {}, cache);
    const one = /^\/v1\/p2p\/(offers|trades)\/(\d{1,9})$/.exec(path);
    if (one) {
      const found = one[1] === 'offers' ? state.offers[Number(one[2])] : state.trades[Number(one[2])];
      if (!found) throw new ApiError(404, 'not_found', one[1] === 'offers' ? 'Oferta inexistente' : 'Operación inexistente');
      return json(one[1] === 'offers' ? offerDto(found as OfferRecord) : tradeDto(found as TradeRecord), {}, cache);
    }
    return null;
  };
}
