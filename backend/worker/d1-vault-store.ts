import type { D1Database } from '@cloudflare/workers-types';
import type { Decision, Review, SealedUnit, VaultRow, VaultStore } from '../src/vault/store.ts';

/** D1 admite 100 parámetros por sentencia; se usan 7 por unidad. */
const ROWS_PER_INSERT = 12;

interface UnitRow {
  edition_id: number;
  unit: number;
  key_address: string;
  iv: string;
  ct: string;
  order_id: number | null;
  dead: number;
}
interface ReviewRow {
  listing_id: number;
  decision: string;
  note: string;
  reviewer: string;
  metadata_hash: string;
  created_at: number;
}

const toUnit = (r: UnitRow): VaultRow => ({ editionId: r.edition_id, unit: r.unit, keyAddress: r.key_address, iv: r.iv, ct: r.ct, orderId: r.order_id, dead: r.dead !== 0 });
const marks = (n: number) => Array<string>(n).fill('?').join(',');

export class D1VaultStore implements VaultStore {
  constructor(private readonly db: D1Database) {}

  async useNonce(id: string, expires: number, now: number) {
    await this.db.prepare('DELETE FROM auth_nonces WHERE expires < ?').bind(now).run();
    const r = await this.db.prepare('INSERT OR IGNORE INTO auth_nonces (id, expires) VALUES (?, ?)').bind(id, expires).run();
    return r.meta.changes === 1;
  }

  async putUnits(chainId: number, editionId: number, units: SealedUnit[], now: number) {
    const stmts = [];
    for (let i = 0; i < units.length; i += ROWS_PER_INSERT) {
      const chunk = units.slice(i, i + ROWS_PER_INSERT);
      stmts.push(
        this.db
          .prepare(
            `INSERT INTO vault_units (chain_id, edition_id, unit, key_address, iv, ct, updated_at) VALUES ${chunk.map(() => `(${marks(7)})`).join(',')}
             ON CONFLICT(chain_id, edition_id, unit) DO UPDATE SET key_address = excluded.key_address, iv = excluded.iv, ct = excluded.ct, updated_at = excluded.updated_at, dead = 0`,
          )
          .bind(...chunk.flatMap((u) => [chainId, editionId, u.unit, u.keyAddress, u.iv, u.ct, now])),
      );
    }
    // `batch` es una transacción: la subida entra entera o no entra.
    await this.db.batch(stmts);
  }

  async editionUnits(chainId: number, editionId: number) {
    const { results } = await this.db.prepare('SELECT * FROM vault_units WHERE chain_id = ? AND edition_id = ? ORDER BY unit').bind(chainId, editionId).all<UnitRow>();
    return results.map(toUnit);
  }

  async orderUnits(chainId: number, orderId: number) {
    const { results } = await this.db.prepare('SELECT * FROM vault_units WHERE chain_id = ? AND order_id = ? ORDER BY unit').bind(chainId, orderId).all<UnitRow>();
    return results.map(toUnit);
  }

  async assign(chainId: number, editionId: number, orderId: number, target: number) {
    // Una sola sentencia: D1 serializa las escrituras, así que dos revelaciones simultáneas no comparten unidad.
    await this.db
      .prepare(
        `UPDATE vault_units SET order_id = ?1 WHERE chain_id = ?2 AND edition_id = ?3 AND order_id IS NULL AND dead = 0 AND unit IN (
           SELECT unit FROM vault_units WHERE chain_id = ?2 AND edition_id = ?3 AND order_id IS NULL AND dead = 0 ORDER BY unit
           LIMIT MAX(0, ?4 - (SELECT COUNT(*) FROM vault_units WHERE chain_id = ?2 AND order_id = ?1 AND dead = 0)))`,
      )
      .bind(orderId, chainId, editionId, target)
      .run();
  }

  async markDead(chainId: number, editionId: number, units: number[]) {
    for (let i = 0; i < units.length; i += 90) {
      const chunk = units.slice(i, i + 90);
      await this.db.prepare(`UPDATE vault_units SET dead = 1 WHERE chain_id = ? AND edition_id = ? AND unit IN (${marks(chunk.length)})`).bind(chainId, editionId, ...chunk).run();
    }
  }

  async release(chainId: number, orderIds: number[]) {
    for (let i = 0; i < orderIds.length; i += 90) {
      const chunk = orderIds.slice(i, i + 90);
      await this.db.prepare(`UPDATE vault_units SET order_id = NULL WHERE chain_id = ? AND order_id IN (${marks(chunk.length)})`).bind(chainId, ...chunk).run();
    }
  }

  async addReview(chainId: number, r: Review) {
    await this.db
      .prepare('INSERT INTO reviews (chain_id, listing_id, decision, note, reviewer, metadata_hash, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)')
      .bind(chainId, r.listingId, r.decision, r.note, r.reviewer, r.metadataHash, r.createdAt)
      .run();
  }

  async latestReviews(chainId: number, listingId?: number) {
    const one = listingId === undefined ? '' : ' AND listing_id = ?';
    const { results } = await this.db
      .prepare(`SELECT * FROM reviews WHERE id IN (SELECT MAX(id) FROM reviews WHERE chain_id = ?${one} GROUP BY listing_id)`)
      .bind(...(listingId === undefined ? [chainId] : [chainId, listingId]))
      .all<ReviewRow>();
    return new Map<number, Review>(
      results.map((r) => [r.listing_id, { listingId: r.listing_id, decision: r.decision as Decision, note: r.note, reviewer: r.reviewer, metadataHash: r.metadata_hash, createdAt: r.created_at }]),
    );
  }
}
