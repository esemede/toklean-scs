/** Historial de contrapartes y precio de referencia (informativos, nunca se usan en un contrato). */
import type { P2PState, TradeRecord } from './indexer.ts';

const lower = (a: string) => a.toLowerCase();
const WINDOW = 30 * 86_400;
export const REFERENCE_MIN = 5;
/** Bajo este monto (pesos simulados) una operación no cuenta en el historial ni en la referencia. */
export const MIN_COUNTED_CLP = 5_000;

/** Suma a favor: monto mínimo y, si terminó liberada, pago declarado antes (no vale una entrega sin `Paid`). */
const counts = (t: TradeRecord) => (t.status === 'released' || t.status === 'resolved') && t.clp >= MIN_COUNTED_CLP && t.paidAt !== undefined;

export function accountHistory(state: P2PState, address: string) {
  const me = lower(address);
  const trades = Object.values(state.trades).filter((t) => t.closedAt !== undefined);
  const mine = trades.filter((t) => lower(t.buyer) === me || lower(t.seller) === me);
  const bought = new Set(trades.filter(counts).map((t) => `${lower(t.buyer)}>${lower(t.seller)}`));
  const counterparties = new Set<string>();
  for (const t of mine) {
    if (!counts(t)) continue;
    const other = lower(t.buyer) === me ? lower(t.seller) : lower(t.buyer);
    // Los pares que se compran mutuamente no suman.
    if (!(bought.has(`${me}>${other}`) && bought.has(`${other}>${me}`))) counterparties.add(other);
  }
  const asBuyer = mine.filter((t) => lower(t.buyer) === me);
  const dates = [...Object.values(state.offers).filter((o) => lower(o.maker) === me).map((o) => o.createdAt), ...mine.map((t) => t.createdAt)].filter((d) => d > 0);
  return {
    address,
    finished: mine.filter((t) => t.status === 'cancelled' || counts(t)).length,
    counterparties: counterparties.size,
    expiryRate: asBuyer.length ? Math.round((asBuyer.filter((t) => t.expired).length / asBuyer.length) * 100) / 100 : null,
    lostDisputes: mine.filter((t) => t.status === 'resolved' && (lower(t.seller) === me ? (t.buyerBps ?? 0) > 5000 : (t.buyerBps ?? 10_000) < 5000)).length,
    // Cedida: quien disputó o fue disputado terminó dando la razón (el comprador desiste o el vendedor libera).
    concededDisputes: mine.filter((t) => t.disputedAt !== undefined && ((t.status === 'cancelled' && lower(t.buyer) === me) || (t.status === 'released' && lower(t.seller) === me))).length,
    since: dates.length ? Math.min(...dates) : null,
  };
}

export function referencePrice(state: P2PState, hidden: Set<string>, now: number) {
  const byPair = new Map<string, TradeRecord>();
  const recent = Object.values(state.trades)
    .filter((t) => t.status === 'released' && counts(t) && (t.closedAt ?? 0) >= now - WINDOW && !hidden.has(lower(t.buyer)) && !hidden.has(lower(t.seller)))
    .sort((a, b) => a.closedAt! - b.closedAt!);
  for (const t of recent) byPair.set([lower(t.buyer), lower(t.seller)].sort().join('|'), t);
  const used = [...byPair.values()];
  const buyers = new Set(used.map((t) => lower(t.buyer))).size;
  const sellers = new Set(used.map((t) => lower(t.seller))).size;
  let priceMilli: string | null = null;
  if (used.length >= REFERENCE_MIN && buyers >= REFERENCE_MIN && sellers >= REFERENCE_MIN) {
    const prices = used.map((t) => BigInt(t.priceMilli)).sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
    const mid = Math.floor(prices.length / 2);
    priceMilli = (prices.length % 2 ? prices[mid]! : (prices[mid - 1]! + prices[mid]!) / 2n).toString();
  }
  return { simulated: true, windowDays: 30, priceMilli, trades: used.length, buyers, sellers };
}
