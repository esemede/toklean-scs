/** Índice de `P2PEscrow`: el evento dice qué cambió y el estado se relee del contrato. */
import type { P2PLog, P2PReader, RawOffer, RawTrade } from './chain.ts';

export interface OfferRecord extends RawOffer {
  id: number;
  /** Monto inicial (sólo está en el evento). */
  amount: string;
  createdAt: number;
  closedAt?: number;
}
export interface TradeRecord extends RawTrade {
  id: number;
  priceMilli: string;
  createdAt: number;
  paidAt?: number;
  disputedAt?: number;
  closedAt?: number;
  /** Venció sin que se declarara el pago. */
  expired?: boolean;
  buyerBps?: number;
  rulingURI?: string;
}
export interface P2PState {
  version: 1;
  chainId: number;
  lastBlock: number;
  offers: Record<string, OfferRecord>;
  trades: Record<string, TradeRecord>;
}
export interface P2PSnapshotStore {
  load(): Promise<P2PState | null>;
  save(state: P2PState): Promise<void>;
}

export class MemoryP2PStore implements P2PSnapshotStore {
  private saved: P2PState | null = null;
  async load() {
    return this.saved && structuredClone(this.saved);
  }
  async save(state: P2PState) {
    this.saved = structuredClone(state);
  }
}

export interface P2PIndexerOptions {
  reader: P2PReader;
  chainId: number;
  startBlock: number;
  store: P2PSnapshotStore;
  confirmations?: number;
  chunkBlocks?: number;
  maxChunksPerRun?: number;
  /** Recibe las líneas `ALERT ...` de disputas y fallos. */
  log?: (message: string) => void;
}

export class P2PIndexer {
  state: P2PState;
  ready = false;
  private current: Promise<{ to: number; head: number }> | null = null;

  constructor(private readonly o: P2PIndexerOptions) {
    this.state = { version: 1, chainId: o.chainId, lastBlock: Math.max(0, o.startBlock - 1), offers: {}, trades: {} };
  }

  get busy() {
    return this.current !== null;
  }

  async init(): Promise<void> {
    const saved = await this.o.store.load();
    if (saved?.version === 1 && saved.chainId === this.o.chainId) this.state = saved;
  }

  sync(): Promise<{ to: number; head: number }> {
    this.current ??= this.doSync().finally(() => (this.current = null));
    return this.current;
  }

  private async doSync() {
    const head = Number(await this.o.reader.getBlockNumber());
    const target = Math.max(0, head - (this.o.confirmations ?? 2));
    const chunk = this.o.chunkBlocks ?? 2_000;
    let from = this.state.lastBlock + 1;
    for (let n = 0; from <= target && n < (this.o.maxChunksPerRun ?? Infinity); n++) {
      const to = Math.min(target, from + chunk - 1);
      await this.apply(await this.o.reader.getLogs(BigInt(from), BigInt(to)));
      this.state.lastBlock = to;
      await this.o.store.save(this.state);
      from = to + 1;
    }
    this.ready = from > target;
    return { to: this.state.lastBlock, head };
  }

  private async apply(logs: P2PLog[]): Promise<void> {
    const times = new Map<bigint, number>();
    const time = async (block: bigint) => {
      if (!times.has(block)) times.set(block, await this.o.reader.getBlockTimestamp(block));
      return times.get(block)!;
    };
    const offer = async (id: number): Promise<OfferRecord> => {
      const raw = await this.o.reader.readOffer(id);
      const prev = this.state.offers[id];
      return (this.state.offers[id] = { id, amount: '0', createdAt: 0, ...prev, ...raw });
    };
    const trade = async (id: number): Promise<TradeRecord> => {
      const raw = await this.o.reader.readTrade(id);
      const prev = this.state.trades[id];
      const o = this.state.offers[raw.offerId] ?? (await offer(raw.offerId));
      return (this.state.trades[id] = { id, priceMilli: o.priceMilli, createdAt: 0, ...prev, ...raw });
    };

    for (const l of logs) {
      const a = l.args;
      if (l.name === 'OfferCreated') {
        const o = await offer(Number(a.offerId));
        Object.assign(o, { amount: String(a.amount), createdAt: await time(l.blockNumber) });
      } else if (l.name === 'OfferStatusChanged') {
        const o = await offer(Number(a.offerId));
        if (o.status === 'closed') o.closedAt ??= await time(l.blockNumber);
      } else if (l.name === 'TradeOpened') {
        await offer(Number(a.offerId));
        const t = await trade(Number(a.tradeId));
        t.createdAt = await time(l.blockNumber);
      } else if (l.name === 'TradeStatusChanged') {
        const t = await trade(Number(a.tradeId));
        const status = Number(a.status);
        const at = await time(l.blockNumber);
        if (status === 1) t.paidAt = at;
        if (status === 2) {
          t.disputedAt = at;
          this.o.log?.(`ALERT disputa abierta operacion=${t.id} bloque=${l.blockNumber}`);
        }
        if (status >= 3) t.closedAt = at;
        // Al vencer, `deadline` sigue siendo el plazo de pago y nadie llegó a declararlo.
        if (status === 4) {
          t.expired = !t.paidAt && at >= t.deadline;
          await offer(t.offerId);
        }
      } else if (l.name === 'DisputeResolved') {
        const t = await trade(Number(a.tradeId));
        this.o.log?.(`ALERT fallo de disputa operacion=${t.id} comprador_pb=${Number(a.buyerBps)} bloque=${l.blockNumber}`);
        Object.assign(t, { buyerBps: Number(a.buyerBps), rulingURI: String(a.rulingURI) });
      }
    }
  }
}
