/** Tarea periódica de retención (la llama el cron): junta lo que saben los índices. */
import { REPORT_RETENTION, type ModerationStore } from '../compraventa/moderation-store.ts';
import type { TradeChain } from '../compraventa/chain.ts';
import type { Indexer } from '../indexer/indexer.ts';
import type { P2PIndexer } from '../p2p/indexer.ts';
import type { Scope } from '../vault/store.ts';
import { applyRetention } from './routes.ts';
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
    history: (kind, id) => (kind === 'order' ? d.indexer.state.orders[id] : d.p2p && tradeHistory(d.p2p, id)),
    payoutUse: () => (d.p2p?.ready ? payoutUse(d.p2p) : undefined),
  });
  await d.moderation?.anonymizeReports(d.now - REPORT_RETENTION);
}

function tradeHistory(p2p: P2PIndexer, id: number) {
  const t = p2p.state.trades[id];
  return t && { closedAt: t.closedAt, disputed: t.disputedAt !== undefined };
}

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
