/** Registros cifrados del canal privado. Un registro no se sobrescribe. */
import type { Scope } from '../vault/store.ts';
import type { Sealed } from './crypto.ts';

export type Context = 'order' | 'trade' | 'payout' | 'bank';
export type RecordType = 'delivery' | 'tracking' | 'evidence' | 'image' | 'receipt' | 'payout' | 'entry';

export interface RecordKey {
  context: Context;
  /** Pedido u operación; 0 en los datos de cobro. */
  ref: number;
  type: RecordType;
  author: string;
  slot: number;
  /** Compromiso (datos de cobro y comprobantes); '' en el resto. */
  commitment: string;
}
export interface ChannelRecord extends RecordKey, Sealed {
  /** Dueño de una entrada de cartola (el vendedor) o tipo de imagen; '' en el resto. */
  meta: string;
  createdAt: number;
  expiresAt: number | null;
}
export interface Filter {
  context: Context;
  ref?: number;
  type?: RecordType;
  author?: string;
  meta?: string;
  commitment?: string;
}

export interface ChannelStore {
  useNonce(id: string, expires: number, now: number): Promise<boolean>;
  /** `false` si ya existe. */
  insert(scope: Scope, r: ChannelRecord): Promise<boolean>;
  find(scope: Scope, f: Filter): Promise<ChannelRecord[]>;
  remove(scope: Scope, f: Filter): Promise<void>;
  /** Compromisos de los datos de cobro de una wallet (sin leer el cifrado). */
  payoutCommitments(scope: Scope, author: string): Promise<string[]>;
  /** Hay relato o imagen de disputa (sin leer el cifrado). */
  hasDispute(scope: Scope, context: Context, ref: number): Promise<boolean>;
  /** Borra, en una sentencia, hasta `limit` datos de cobro anteriores a `before` cuyo compromiso no esté en `keep`. */
  removeUnusedPayouts(scope: Scope, before: number, keep: string[], limit: number): Promise<void>;
  /** Registra un número de operación simulado; `false` si ya existe. */
  addOperation(scope: Scope, operationNumber: string, tradeId: number): Promise<boolean>;
  operationTrade(scope: Scope, operationNumber: string): Promise<number | null>;
  logAccess(scope: Scope, context: Context, ref: number, account: string, at: number): Promise<void>;
  accessLog(scope: Scope, context: Context, ref: number): Promise<{ account: string; at: number }[]>;
  /** Referencias distintas con datos sin fecha de borrado, las revisadas hace más tiempo primero. */
  undated(scope: Scope, context: Context, limit: number): Promise<number[]>;
  /** Pone fecha de borrado (o sólo marca la revisión, con `null`). */
  expire(scope: Scope, context: Context, ref: number, expiresAt: number | null, now: number): Promise<void>;
  /** Borra hasta `limit` registros vencidos o guardados hace más de `maxAge`, y los accesos antiguos. */
  purge(now: number, maxAge: number, limit: number): Promise<void>;
}

const inScope = (s: Scope) => `${s.chainId}:${s.contract}`;
const matches = (f: Filter) => (r: ChannelRecord) =>
  r.context === f.context &&
  (f.ref === undefined || r.ref === f.ref) &&
  (f.type === undefined || r.type === f.type) &&
  (f.author === undefined || r.author === f.author) &&
  (f.meta === undefined || r.meta === f.meta) &&
  (f.commitment === undefined || r.commitment === f.commitment);

/** Servidor de desarrollo y pruebas. */
export class MemoryChannelStore implements ChannelStore {
  records: (ChannelRecord & { scope: string; checkedAt: number })[] = [];
  private readonly nonces = new Map<string, number>();
  private readonly operations = new Map<string, number>();
  private access: { key: string; account: string; at: number }[] = [];

  async useNonce(id: string, expires: number, now: number) {
    for (const [k, v] of this.nonces) if (v < now) this.nonces.delete(k);
    if (this.nonces.has(id)) return false;
    this.nonces.set(id, expires);
    return true;
  }
  async insert(scope: Scope, r: ChannelRecord) {
    const dup = this.records.some(
      (x) => x.scope === inScope(scope) && x.context === r.context && x.ref === r.ref && x.type === r.type && x.author === r.author && x.slot === r.slot && x.commitment === r.commitment,
    );
    if (dup) return false;
    this.records.push({ ...r, scope: inScope(scope), checkedAt: 0 });
    return true;
  }
  async find(scope: Scope, f: Filter) {
    return this.records.filter((r) => r.scope === inScope(scope)).filter(matches(f)).sort((a, b) => a.createdAt - b.createdAt || a.slot - b.slot);
  }
  async remove(scope: Scope, f: Filter) {
    const gone = new Set<ChannelRecord>(await this.find(scope, f));
    this.records = this.records.filter((r) => !gone.has(r));
  }
  async payoutCommitments(scope: Scope, author: string) {
    return (await this.find(scope, { context: 'payout', author })).map((r) => r.commitment);
  }
  async hasDispute(scope: Scope, context: Context, ref: number) {
    return (await this.find(scope, { context, ref })).some((r) => r.type === 'evidence' || r.type === 'image');
  }
  async removeUnusedPayouts(scope: Scope, before: number, keep: string[], limit: number) {
    const kept = new Set(keep);
    const gone = new Set<ChannelRecord>((await this.find(scope, { context: 'payout' })).filter((r) => r.createdAt <= before && !kept.has(r.commitment)).slice(0, limit));
    this.records = this.records.filter((r) => !gone.has(r));
  }
  async addOperation(scope: Scope, n: string, tradeId: number) {
    const key = `${inScope(scope)}:${n}`;
    if (this.operations.has(key)) return false;
    this.operations.set(key, tradeId);
    return true;
  }
  async operationTrade(scope: Scope, n: string) {
    return this.operations.get(`${inScope(scope)}:${n}`) ?? null;
  }
  async logAccess(scope: Scope, context: Context, ref: number, account: string, at: number) {
    this.access.push({ key: `${inScope(scope)}:${context}:${ref}`, account, at });
  }
  async accessLog(scope: Scope, context: Context, ref: number) {
    return this.access.filter((a) => a.key === `${inScope(scope)}:${context}:${ref}`).map(({ account, at }) => ({ account, at }));
  }
  async undated(scope: Scope, context: Context, limit: number) {
    const rows = this.records.filter((r) => r.scope === inScope(scope) && r.context === context && r.expiresAt === null).sort((a, b) => a.checkedAt - b.checkedAt);
    return [...new Set(rows.map((r) => r.ref))].slice(0, limit);
  }
  async expire(scope: Scope, context: Context, ref: number, expiresAt: number | null, now: number) {
    for (const r of this.records) {
      if (r.scope === inScope(scope) && r.context === context && r.ref === ref && r.expiresAt === null) Object.assign(r, { expiresAt, checkedAt: now });
    }
  }
  async purge(now: number, maxAge: number, limit: number) {
    const gone = new Set(this.records.filter((r) => (r.expiresAt !== null && r.expiresAt <= now) || r.createdAt <= now - maxAge).slice(0, limit));
    this.records = this.records.filter((r) => !gone.has(r));
    this.access = this.access.filter((a) => a.at > now - maxAge);
  }
}
