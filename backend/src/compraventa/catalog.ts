/** Reglas del índice de la compraventa: qué se admite, qué se ve y la reputación. Funciones puras. */
import type { IndexState, ListingRecord, OrderRecord } from '../types.ts';
import { matchProhibited } from './rules.ts';
import type { Appeal, Decision } from './moderation-store.ts';

export type Missing = 'metadata_v2' | 'product_kind' | 'tkln' | 'passport' | 'passport_used';

export function admission(l: ListingRecord): { admitted: boolean; missing: Missing[] } {
  const missing: Missing[] = [];
  const meta = l.metadata;
  if (l.metadataStatus !== 'ok' || meta?.schema !== 'toklean.listing/2') missing.push('metadata_v2');
  if (l.kind !== 'product') missing.push('product_kind');
  if (l.paymentId !== 1) missing.push('tkln');
  // Circular: pasaporte en custodia, o edición NFT vinculada a un pasaporte (una edición suelta la crea cualquiera).
  if (meta?.offer === 'circular' && !l.hasProduct && !l.editionPassportId) missing.push('passport');
  // Un pasaporte que ya tiene edición en la V1 no vuelve a contar: el contrato nuevo no lo recuerda.
  if (meta?.offer === 'circular' && l.passportUsedInV1) missing.push('passport_used');
  return { admitted: missing.length === 0, missing };
}

export interface ListingModeration {
  status: 'visible' | 'in_review' | 'hidden';
  reason: string | null;
  category: string | null;
  decisionId: number | null;
  /** Categorías prohibidas que activaron el filtro (mientras no decida un moderador). */
  terms: string[];
  appeal: { status: 'open' | 'resolved'; createdAt: number } | null;
}

export interface ModerationState {
  /** Última decisión por publicación. */
  decisions: Map<number, Decision>;
  /** Apelaciones por id de la decisión apelada. */
  appeals: Map<number, Appeal>;
}

export function moderationOf(l: ListingRecord, m: ModerationState): ListingModeration {
  const d = m.decisions.get(l.id);
  const terms = l.metadata ? matchProhibited(l.metadata) : [];
  // Ocultar vale aunque se edite la publicación; aprobar sólo vale para el contenido que se revisó.
  const decided = d && (d.action === 'hide' || d.metadataHash.toLowerCase() === l.metadataHash.toLowerCase()) ? d : undefined;
  const appealed = d ? m.appeals.get(d.kind === 'appeal' ? (d.appealOf ?? d.id) : d.id) : undefined;
  return {
    status: decided ? (decided.action === 'hide' ? 'hidden' : 'visible') : terms.length ? 'in_review' : 'visible',
    reason: decided?.reason ?? null,
    category: decided?.category ?? null,
    decisionId: decided?.id ?? null,
    terms: decided ? [] : terms,
    appeal: appealed ? { status: appealed.resolved ? 'resolved' : 'open', createdAt: appealed.createdAt } : null,
  };
}

/** Publicaciones que salen en el listado público. */
export function publicState(state: IndexState, moderation: ModerationState): IndexState {
  return {
    ...state,
    listings: Object.fromEntries(Object.entries(state.listings).filter(([, l]) => admission(l).admitted && moderationOf(l, moderation).status === 'visible')),
  };
}

const lower = (a: string) => a.toLowerCase();

/** Bajo este monto (wei de TKLN) una venta no suma reputación: inflarla debe costar algo. */
export const MIN_REPUTATION_SALE = 5n * 10n ** 18n;

export function sellerReputation(state: IndexState, address: string, hidden: Set<string>) {
  const seller = lower(address);
  const completed = Object.values(state.orders).filter((o) => o.status === 'completed' && BigInt(o.amount) >= MIN_REPUTATION_SALE);
  const pairs = new Set(completed.map((o) => `${lower(o.seller)}>${lower(o.buyer)}`));
  const counts = (o: OrderRecord) => !hidden.has(lower(o.buyer)) && !pairs.has(`${lower(o.buyer)}>${seller}`);
  const mine = completed.filter((o) => lower(o.seller) === seller);
  const independent = mine.filter(counts);
  // Cada comprador pesa una vez: vale su última valoración.
  const ratings = new Map<string, OrderRecord>();
  for (const o of independent) {
    if (o.score === undefined) continue;
    const prev = ratings.get(lower(o.buyer));
    if (!prev || (o.ratedAt ?? 0) > (prev.ratedAt ?? 0) || (o.ratedAt === prev.ratedAt && o.id > prev.id)) ratings.set(lower(o.buyer), o);
  }
  const scores = [...ratings.values()].map((o) => o.score!);
  const lostDisputes = Object.values(state.orders).filter(
    (o) => lower(o.seller) === seller && o.disputed && ((o.status === 'resolved' && (o.buyerBps ?? 0) > 5000) || o.status === 'refunded'),
  ).length;
  const dates = [state.merchants[seller]?.since ?? 0, ...Object.values(state.listings).filter((l) => lower(l.seller) === seller).map((l) => l.createdAt)].filter((t) => t > 0);
  return {
    address,
    hasHistory: mine.length > 0,
    completedSales: mine.length,
    counterparties: new Set(independent.map((o) => lower(o.buyer))).size,
    ratingAvg: scores.length ? Math.round((scores.reduce((a, b) => a + b, 0) / scores.length) * 100) / 100 : null,
    ratingCount: scores.length,
    lostDisputes,
    since: dates.length ? Math.min(...dates) : null,
  };
}
