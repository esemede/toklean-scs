import type { D1Database } from '@cloudflare/workers-types';
import type { ChannelRecord, ChannelStore, Context, Filter, RecordType } from '../src/channel/store.ts';
import type { Scope } from '../src/vault/store.ts';
import { D1VaultStore } from './d1-vault-store.ts';

interface Row {
  context: Context;
  ref: number;
  type: RecordType;
  author: string;
  slot: number;
  commitment: string;
  meta: string;
  iv: string;
  ct: string;
  key_id: string;
  created_at: number;
  expires_at: number | null;
}

const WHERE = 'chain_id = ? AND contract = ?';
const COLUMNS = ['context', 'ref', 'type', 'author', 'meta', 'commitment'] as const;

function where(s: Scope, f: Filter) {
  const used = COLUMNS.filter((c) => f[c] !== undefined);
  return { sql: [WHERE, ...used.map((c) => `${c} = ?`)].join(' AND '), args: [s.chainId, s.contract, ...used.map((c) => f[c]!)] };
}

export class D1ChannelStore implements ChannelStore {
  private readonly nonces: D1VaultStore;
  constructor(private readonly db: D1Database) {
    this.nonces = new D1VaultStore(db);
  }

  useNonce(id: string, expires: number, now: number) {
    return this.nonces.useNonce(id, expires, now);
  }

  async insert(s: Scope, r: ChannelRecord) {
    const res = await this.db
      .prepare(
        `INSERT OR IGNORE INTO channel_records (chain_id, contract, context, ref, type, author, slot, commitment, meta, iv, ct, key_id, created_at, expires_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      )
      .bind(s.chainId, s.contract, r.context, r.ref, r.type, r.author, r.slot, r.commitment, r.meta, r.iv, r.ct, r.keyId, r.createdAt, r.expiresAt)
      .run();
    return res.meta.changes === 1;
  }

  async find(s: Scope, f: Filter) {
    const w = where(s, f);
    const { results } = await this.db.prepare(`SELECT * FROM channel_records WHERE ${w.sql} ORDER BY created_at, slot`).bind(...w.args).all<Row>();
    return results.map((r): ChannelRecord => ({
      context: r.context,
      ref: r.ref,
      type: r.type,
      author: r.author,
      slot: r.slot,
      commitment: r.commitment,
      meta: r.meta,
      iv: r.iv,
      ct: r.ct,
      keyId: r.key_id,
      createdAt: r.created_at,
      expiresAt: r.expires_at,
    }));
  }

  async remove(s: Scope, f: Filter) {
    const w = where(s, f);
    await this.db.prepare(`DELETE FROM channel_records WHERE ${w.sql}`).bind(...w.args).run();
  }

  async payoutCommitments(s: Scope, author: string) {
    const { results } = await this.db.prepare(`SELECT commitment FROM channel_records WHERE ${WHERE} AND context = 'payout' AND author = ?`).bind(s.chainId, s.contract, author).all<{ commitment: string }>();
    return results.map((r) => r.commitment);
  }

  async hasDispute(s: Scope, context: Context, ref: number) {
    const row = await this.db
      .prepare(`SELECT 1 AS found FROM channel_records WHERE ${WHERE} AND context = ? AND ref = ? AND type IN ('evidence', 'image') LIMIT 1`)
      .bind(s.chainId, s.contract, context, ref)
      .first();
    return row !== null;
  }

  async removeUnusedPayouts(s: Scope, before: number, keep: string[], limit: number) {
    await this.db
      .prepare(
        `DELETE FROM channel_records WHERE rowid IN (SELECT rowid FROM channel_records WHERE ${WHERE} AND context = 'payout'
         AND created_at <= ? AND commitment NOT IN (SELECT value FROM json_each(?)) LIMIT ?)`,
      )
      .bind(s.chainId, s.contract, before, JSON.stringify(keep), limit)
      .run();
  }

  async addOperation(s: Scope, n: string, tradeId: number) {
    const res = await this.db.prepare('INSERT OR IGNORE INTO channel_operations (chain_id, contract, operation_number, trade_id) VALUES (?, ?, ?, ?)').bind(s.chainId, s.contract, n, tradeId).run();
    return res.meta.changes === 1;
  }

  async operationTrade(s: Scope, n: string) {
    const row = await this.db.prepare(`SELECT trade_id FROM channel_operations WHERE ${WHERE} AND operation_number = ?`).bind(s.chainId, s.contract, n).first<{ trade_id: number }>();
    return row?.trade_id ?? null;
  }

  async logAccess(s: Scope, context: Context, ref: number, account: string, at: number) {
    await this.db.prepare('INSERT INTO channel_access (chain_id, contract, context, ref, account, at) VALUES (?, ?, ?, ?, ?, ?)').bind(s.chainId, s.contract, context, ref, account, at).run();
  }

  async accessLog(s: Scope, context: Context, ref: number) {
    const { results } = await this.db.prepare(`SELECT account, at FROM channel_access WHERE ${WHERE} AND context = ? AND ref = ? ORDER BY at`).bind(s.chainId, s.contract, context, ref).all<{ account: string; at: number }>();
    return results;
  }

  async undated(s: Scope, context: Context, limit: number) {
    const { results } = await this.db
      .prepare(`SELECT ref FROM channel_records WHERE ${WHERE} AND context = ? AND expires_at IS NULL GROUP BY ref ORDER BY MIN(checked_at) LIMIT ?`)
      .bind(s.chainId, s.contract, context, limit)
      .all<{ ref: number }>();
    return results.map((r) => r.ref);
  }

  async expire(s: Scope, context: Context, ref: number, expiresAt: number | null, now: number) {
    await this.db
      .prepare(`UPDATE channel_records SET expires_at = ?, checked_at = ? WHERE ${WHERE} AND context = ? AND ref = ? AND expires_at IS NULL`)
      .bind(expiresAt, now, s.chainId, s.contract, context, ref)
      .run();
  }

  async purge(now: number, maxAge: number, limit: number) {
    await this.db.batch([
      this.db
        .prepare('DELETE FROM channel_records WHERE rowid IN (SELECT rowid FROM channel_records WHERE (expires_at IS NOT NULL AND expires_at <= ?) OR created_at <= ? LIMIT ?)')
        .bind(now, now - maxAge, limit),
      this.db.prepare('DELETE FROM channel_access WHERE rowid IN (SELECT rowid FROM channel_access WHERE at <= ? LIMIT ?)').bind(now - maxAge, limit),
    ]);
  }
}
