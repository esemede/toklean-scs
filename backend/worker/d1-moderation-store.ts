import type { D1Database } from '@cloudflare/workers-types';
import { reporterHash, type Appeal, type Decision, type ModerationStore, type Report } from '../src/compraventa/moderation-store.ts';
import type { Scope } from '../src/vault/store.ts';

interface DecisionRow {
  id: number;
  listing_id: number;
  kind: Decision['kind'];
  appeal_of: number | null;
  action: Decision['action'];
  category: string;
  reason: string;
  moderator: string;
  metadata_hash: string;
  created_at: number;
}

const WHERE = 'chain_id = ? AND contract = ?';

export class D1ModerationStore implements ModerationStore {
  constructor(private readonly db: D1Database) {}

  async addReport(s: Scope, r: Report) {
    const res = await this.db
      .prepare('INSERT OR IGNORE INTO moderation_reports (chain_id, contract, listing_id, reporter_hash, reporter, category, text, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)')
      .bind(s.chainId, s.contract, r.listingId, reporterHash(r.reporter), r.reporter, r.category, r.text, r.createdAt)
      .run();
    return res.meta.changes === 1;
  }

  async reports(s: Scope) {
    const { results } = await this.db
      .prepare(`SELECT listing_id, reporter, category, text, created_at FROM moderation_reports WHERE ${WHERE}`)
      .bind(s.chainId, s.contract)
      .all<{ listing_id: number; reporter: string; category: string; text: string; created_at: number }>();
    return results.map((r) => ({ listingId: r.listing_id, reporter: r.reporter, category: r.category, text: r.text, createdAt: r.created_at }));
  }

  async addDecision(s: Scope, d: Omit<Decision, 'id'>) {
    const res = await this.db
      .prepare('INSERT INTO moderation_decisions (chain_id, contract, listing_id, kind, appeal_of, action, category, reason, moderator, metadata_hash, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)')
      .bind(s.chainId, s.contract, d.listingId, d.kind, d.appealOf, d.action, d.category, d.reason, d.moderator, d.metadataHash, d.createdAt)
      .run();
    return res.meta.last_row_id;
  }

  async decisions(s: Scope) {
    const { results } = await this.db.prepare(`SELECT * FROM moderation_decisions WHERE ${WHERE} ORDER BY id DESC`).bind(s.chainId, s.contract).all<DecisionRow>();
    return results.map((r) => ({
      id: r.id,
      listingId: r.listing_id,
      kind: r.kind,
      appealOf: r.appeal_of,
      action: r.action,
      category: r.category,
      reason: r.reason,
      moderator: r.moderator,
      metadataHash: r.metadata_hash,
      createdAt: r.created_at,
    }));
  }

  async addAppeal(s: Scope, a: Appeal) {
    const res = await this.db
      .prepare('INSERT OR IGNORE INTO moderation_appeals (chain_id, contract, decision_id, listing_id, author, text, resolved, created_at) VALUES (?, ?, ?, ?, ?, ?, 0, ?)')
      .bind(s.chainId, s.contract, a.decisionId, a.listingId, a.author, a.text, a.createdAt)
      .run();
    return res.meta.changes === 1;
  }

  async appeals(s: Scope) {
    const { results } = await this.db
      .prepare(`SELECT * FROM moderation_appeals WHERE ${WHERE}`)
      .bind(s.chainId, s.contract)
      .all<{ decision_id: number; listing_id: number; author: string; text: string; resolved: number; created_at: number }>();
    return results.map((r) => ({ decisionId: r.decision_id, listingId: r.listing_id, author: r.author, text: r.text, resolved: r.resolved !== 0, createdAt: r.created_at }));
  }

  async resolveAppeal(s: Scope, decisionId: number) {
    await this.db.prepare(`UPDATE moderation_appeals SET resolved = 1 WHERE ${WHERE} AND decision_id = ?`).bind(s.chainId, s.contract, decisionId).run();
  }

  async anonymizeReports(before: number) {
    await this.db.prepare("UPDATE moderation_reports SET text = '', reporter = reporter_hash WHERE created_at < ? AND reporter != reporter_hash").bind(before).run();
  }
}
