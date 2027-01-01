/** Tarea periódica de retención (la llama el cron): junta lo que saben los índices. */
import { REPORT_RETENTION, type ModerationStore } from '../compraventa/moderation-store.ts';
import type { TradeChain } from '../compraventa/chain.ts';
import type { Indexer } from '../indexer/indexer.ts';
import type { P2PIndexer } from '../p2p/indexer.ts';
import type { Scope } from '../vault/store.ts';
import { applyRetention, step, type History } from './routes.ts';
import type { ChannelStore } from './store.ts';

export interface MaintenanceDeps {
  chain: TradeChain;
  store: ChannelStore;
  moderation?: ModerationStore;
  orders?: Scope;
  trades?: Scope;
  indexer: Indexer;
  p2p?: P2PIndexer;
  now: number;
}

export async function maintain(d: MaintenanceDeps): Promise<void> {
  await applyRetention({
    chain: d.chain,
    store: d.store,
    orders: d.orders,
    trades: d.trades,
    now: d.now,
    history: indexHistory(d.indexer, d.p2p),
    payoutUse: () => (d.p2p?.ready ? payoutUse(d.p2p) : undefined),
  });
  await step('denuncias', async () => d.moderation?.anonymizeReports(d.now - REPORT_RETENTION));
}

export function indexHistory(indexer: Indexer, p2p: P2PIndexer | undefined): History {
  return (kind, id) => {
    if (kind === 'order') return indexer.state.orders[id];
    const t = p2p?.state.trades[id];
    return t && { closedAt: t.closedAt, disputed: t.disputedAt !== undefined };
  };
}

/** Compromisos de cobro que alguna oferta u operación referencia. */
export const usedCommitments = (p2p: P2PIndexer | undefined) =>
  new Set([...Object.values(p2p?.state.offers ?? {}), ...Object.values(p2p?.state.trades ?? {})].map((x) => x.payoutCommitment.toLowerCase()));

/** Por compromiso: si alguna oferta abierta u operación lo usa, y desde cuándo nadie. */
function payoutUse(p2p: P2PIndexer) {
  const use = new Map<string, { closedAt: number | null; disputed: boolean }>();
  const add = (commitment: string, closedAt: number | null, disputed: boolean) => {
    const key = commitment.toLowerCase();
    const prev = use.get(key);
    const last = prev && (prev.closedAt === null || closedAt === null) ? null : Math.max(prev?.closedAt ?? 0, closedAt ?? 0);
    use.set(key, { closedAt: closedAt === null ? null : last, disputed: disputed || !!prev?.disputed });
  };
  for (const o of Object.values(p2p.state.offers)) add(o.payoutCommitment, o.status === 'closed' ? (o.closedAt ?? o.createdAt) : null, false);
  for (const t of Object.values(p2p.state.trades)) add(t.payoutCommitment, t.closedAt ?? null, t.disputedAt !== undefined);
  return use;
}
