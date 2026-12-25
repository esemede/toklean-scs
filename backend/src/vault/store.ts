/** Persistencia de la bóveda, los nonces y las revisiones. No es reconstruible desde la cadena: D1 en producción. */

/** Red y contrato dueño de los ids (ProductNFT para la bóveda, Catalog para las revisiones), en minúsculas. */
export interface Scope {
  chainId: number;
  contract: string;
}

export interface UnitState {
  unit: number;
  /** Dirección de la llave guardada (pública: está on-chain). */
  keyAddress: string;
  orderId: number | null;
  /** Reclamada on-chain: no se entrega ni se asigna. */
  dead: boolean;
}
export interface VaultRow extends UnitState {
  editionId: number;
  iv: string;
  ct: string;
  /** Huella de la VAULT_KEY con la que se cifró. */
  keyId: string;
}
export type SealedUnit = Pick<VaultRow, 'unit' | 'keyAddress' | 'iv' | 'ct' | 'keyId'>;

export const DECISIONS = ['approved', 'rejected', 'needs_info'] as const;
export type Decision = (typeof DECISIONS)[number];

export interface Review {
  listingId: number;
  decision: Decision;
  note: string;
  reviewer: string;
  metadataHash: string;
  createdAt: number;
}

export interface VaultStore {
  /** `false` si el nonce ya se usó. Purga los vencidos. */
  useNonce(id: string, expires: number, now: number): Promise<boolean>;
  /** Inserta o reemplaza las llaves (conserva la asignación y revive la unidad). */
  putUnits(scope: Scope, editionId: number, units: SealedUnit[], now: number): Promise<void>;
  /** Estado de las unidades de una edición, sin cifrados, por índice. */
  editionUnits(scope: Scope, editionId: number): Promise<UnitState[]>;
  orderUnits(scope: Scope, orderId: number): Promise<VaultRow[]>;
  /**
   * Atómico: asigna unidades libres de entre `verified` (menor índice primero) hasta que el pedido tenga `target`
   * unidades de esa lista.
   */
  assign(scope: Scope, editionId: number, orderId: number, target: number, verified: number[]): Promise<void>;
  /** Libera las unidades vivas del pedido que no estén en `keep`. */
  keepOnly(scope: Scope, orderId: number, keep: number[]): Promise<void>;
  markDead(scope: Scope, editionId: number, units: number[]): Promise<void>;
  release(scope: Scope, orderIds: number[]): Promise<void>;
  addReview(scope: Scope, review: Review): Promise<void>;
  /** Última revisión por publicación (de una sola si se indica). */
  latestReviews(scope: Scope, listingId?: number): Promise<Map<number, Review>>;
}

const inScope = (scope: Scope) => `${scope.chainId}:${scope.contract}`;

/** Para el servidor Node de desarrollo y las pruebas: se pierde al reiniciar. */
export class MemoryVaultStore implements VaultStore {
  private readonly nonces = new Map<string, number>();
  private readonly units = new Map<string, VaultRow & { scope: string }>();
  private readonly reviews: (Review & { scope: string })[] = [];

  async useNonce(id: string, expires: number, now: number) {
    for (const [k, v] of this.nonces) if (v < now) this.nonces.delete(k);
    if (this.nonces.has(id)) return false;
    this.nonces.set(id, expires);
    return true;
  }

  async putUnits(scope: Scope, editionId: number, units: SealedUnit[]) {
    for (const u of units) {
      const key = `${inScope(scope)}:${editionId}:${u.unit}`;
      this.units.set(key, { ...u, scope: inScope(scope), editionId, orderId: this.units.get(key)?.orderId ?? null, dead: false });
    }
  }

  private rows(scope: Scope) {
    return [...this.units.values()].filter((r) => r.scope === inScope(scope)).sort((a, b) => a.editionId - b.editionId || a.unit - b.unit);
  }

  async editionUnits(scope: Scope, editionId: number) {
    return this.rows(scope)
      .filter((r) => r.editionId === editionId)
      .map(({ unit, keyAddress, orderId, dead }) => ({ unit, keyAddress, orderId, dead }));
  }

  async orderUnits(scope: Scope, orderId: number) {
    return this.rows(scope).filter((r) => r.orderId === orderId).map((r) => ({ ...r }));
  }

  async assign(scope: Scope, editionId: number, orderId: number, target: number, verified: number[]) {
    // Sin `await` en medio: en un solo hilo es atómico.
    const rows = this.rows(scope).filter((r) => r.editionId === editionId && !r.dead && verified.includes(r.unit));
    let need = target - rows.filter((r) => r.orderId === orderId).length;
    for (const r of rows) {
      if (need <= 0) break;
      if (r.orderId === null) {
        r.orderId = orderId;
        need--;
      }
    }
  }

  async keepOnly(scope: Scope, orderId: number, keep: number[]) {
    for (const r of this.rows(scope)) if (r.orderId === orderId && !r.dead && !keep.includes(r.unit)) r.orderId = null;
  }

  async markDead(scope: Scope, editionId: number, units: number[]) {
    for (const u of units) {
      const r = this.units.get(`${inScope(scope)}:${editionId}:${u}`);
      if (r) r.dead = true;
    }
  }

  async release(scope: Scope, orderIds: number[]) {
    for (const r of this.rows(scope)) if (r.orderId !== null && orderIds.includes(r.orderId)) r.orderId = null;
  }

  async addReview(scope: Scope, review: Review) {
    this.reviews.push({ ...review, scope: inScope(scope) });
  }

  async latestReviews(scope: Scope, listingId?: number) {
    const out = new Map<number, Review>();
    for (const { scope: s, ...r } of this.reviews) if (s === inScope(scope) && (listingId === undefined || r.listingId === listingId)) out.set(r.listingId, r);
    return out;
  }
}
