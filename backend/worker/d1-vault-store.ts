import type { D1Database } from '@cloudflare/workers-types';
import type { Decision, Review, Scope, SealedUnit, UnitState, VaultRow, VaultStore } from '../src/vault/store.ts';

/** D1 admite 100 parámetros por sentencia; se usan 9 por unidad. */
const ROWS_PER_INSERT = 11;

interface StateRow {
  unit: number;
  key_address: string;
  order_id: number | null;
  dead: number;
}
interface UnitRow extends StateRow {
  edition_id: number;
  iv: string;
  ct: string;
  key_id: string;
}
interface ReviewRow {
  listing_id: number;
  decision: string;
  note: string;
  reviewer: string;
  metadata_hash: string;
  created_at: number;
}

const toState = (r: StateRow): UnitState => ({ unit: r.unit, keyAddress: r.key_address, orderId: r.order_id, dead: r.dead !== 0 });
const toUnit = (r: UnitRow): VaultRow => ({ ...toState(r), editionId: r.edition_id, iv: r.iv, ct: r.ct, keyId: r.key_id });
const marks = (n: number) => Array<string>(n).fill('?').join(',');

export class D1VaultStore implements VaultStore {
  constructor(private readonly db: D1Database) {}

  async useNonce(id: string, expires: number, now: number) {
    await this.db.prepare('DELETE FROM auth_nonces WHERE expires < ?').bind(now).run();
    const r = await this.db.prepare('INSERT OR IGNORE INTO auth_nonces (id, expires) VALUES (?, ?)').bind(id, expires).run();
    return r.meta.changes === 1;
  }

  async putUnits(scope: Scope, editionId: number, units: SealedUnit[], now: number) {
    const stmts = [];
    for (let i = 0; i < units.length; i += ROWS_PER_INSERT) {
      const chunk = units.slice(i, i + ROWS_PER_INSERT);
      stmts.push(
        this.db
          .prepare(
            `INSERT INTO vault_units (chain_id, contract, edition_id, unit, key_address, iv, ct, key_id, updated_at) VALUES ${chunk.map(() => `(${marks(9)})`).join(',')}
             ON CONFLICT(chain_id, contract, edition_id, unit) DO UPDATE SET key_address = excluded.key_address, iv = excluded.iv, ct = excluded.ct, key_id = excluded.key_id, updated_at = excluded.updated_at, dead = 0`,
          )
          .bind(...chunk.flatMap((u) => [scope.chainId, scope.contract, editionId, u.unit, u.keyAddress, u.iv, u.ct, u.keyId, now])),
      );
    }
    // `batch` es una transacción: la subida entra entera o no entra.
    await this.db.batch(stmts);
  }

  async editionUnits(scope: Scope, editionId: number) {
    const { results } = await this.db
      .prepare('SELECT unit, key_address, order_id, dead FROM vault_units WHERE chain_id = ? AND contract = ? AND edition_id = ? ORDER BY unit')
      .bind(scope.chainId, scope.contract, editionId)
      .all<StateRow>();
    return results.map(toState);
  }

  async orderUnits(scope: Scope, orderId: number) {
    const { results } = await this.db
      .prepare('SELECT edition_id, unit, key_address, iv, ct, key_id, order_id, dead FROM vault_units WHERE chain_id = ? AND contract = ? AND order_id = ? ORDER BY unit')
      .bind(scope.chainId, scope.contract, orderId)
      .all<UnitRow>();
    return results.map(toUnit);
  }

  async assign(scope: Scope, editionId: number, orderId: number, target: number, verified: number[]) {
    // Una sola sentencia: D1 serializa las escrituras, así que dos revelaciones simultáneas no comparten unidad.
    const mine = 'chain_id = ?2 AND contract = ?6 AND edition_id = ?3 AND dead = 0 AND unit IN (SELECT value FROM json_each(?5))';
    await this.db
      .prepare(
        `UPDATE vault_units SET order_id = ?1 WHERE ${mine} AND order_id IS NULL AND unit IN (
           SELECT unit FROM vault_units WHERE ${mine} AND order_id IS NULL ORDER BY unit
           LIMIT MAX(0, ?4 - (SELECT COUNT(*) FROM vault_units WHERE ${mine} AND order_id = ?1)))`,
      )
      .bind(orderId, scope.chainId, editionId, target, JSON.stringify(verified), scope.contract)
      .run();
  }

  async keepOnly(scope: Scope, orderId: number, keep: number[]) {
    await this.db
      .prepare('UPDATE vault_units SET order_id = NULL WHERE chain_id = ? AND contract = ? AND order_id = ? AND dead = 0 AND unit NOT IN (SELECT value FROM json_each(?))')
      .bind(scope.chainId, scope.contract, orderId, JSON.stringify(keep))
      .run();
  }

  async markDead(scope: Scope, editionId: number, units: number[]) {
    await this.db
      .prepare('UPDATE vault_units SET dead = 1 WHERE chain_id = ? AND contract = ? AND edition_id = ? AND unit IN (SELECT value FROM json_each(?))')
      .bind(scope.chainId, scope.contract, editionId, JSON.stringify(units))
      .run();
  }

  async release(scope: Scope, orderIds: number[]) {
    await this.db
      .prepare('UPDATE vault_units SET order_id = NULL WHERE chain_id = ? AND contract = ? AND order_id IN (SELECT value FROM json_each(?))')
      .bind(scope.chainId, scope.contract, JSON.stringify(orderIds))
      .run();
  }

  async addReview(scope: Scope, r: Review) {
    await this.db
      .prepare('INSERT INTO reviews (chain_id, contract, listing_id, decision, note, reviewer, metadata_hash, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)')
      .bind(scope.chainId, scope.contract, r.listingId, r.decision, r.note, r.reviewer, r.metadataHash, r.createdAt)
      .run();
  }

  async latestReviews(scope: Scope, listingId?: number) {
    const one = listingId === undefined ? '' : ' AND listing_id = ?';
    const { results } = await this.db
      .prepare(
        `SELECT listing_id, decision, note, reviewer, metadata_hash, created_at FROM reviews
         WHERE id IN (SELECT MAX(id) FROM reviews WHERE chain_id = ? AND contract = ?${one} GROUP BY listing_id)`,
      )
      .bind(scope.chainId, scope.contract, ...(listingId === undefined ? [] : [listingId]))
      .all<ReviewRow>();
    return new Map<number, Review>(
      results.map((r) => [r.listing_id, { listingId: r.listing_id, decision: r.decision as Decision, note: r.note, reviewer: r.reviewer, metadataHash: r.metadata_hash, createdAt: r.created_at }]),
    );
  }
}
