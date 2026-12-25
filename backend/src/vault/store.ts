/** Persistencia de la bóveda, los nonces y las revisiones. No es reconstruible desde la cadena: D1 en producción. */

export interface VaultRow {
  editionId: number;
  unit: number;
  /** Dirección de la llave guardada (pública: está on-chain). */
  keyAddress: string;
  iv: string;
  ct: string;
  orderId: number | null;
  /** Reclamada on-chain, o llave rotada sin volver a subirla: no se entrega ni se asigna. */
  dead: boolean;
}
export type SealedUnit = Pick<VaultRow, 'unit' | 'keyAddress' | 'iv' | 'ct'>;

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
  putUnits(chainId: number, editionId: number, units: SealedUnit[], now: number): Promise<void>;
  editionUnits(chainId: number, editionId: number): Promise<VaultRow[]>;
  orderUnits(chainId: number, orderId: number): Promise<VaultRow[]>;
  /** Atómico: asigna unidades libres (menor índice primero) hasta que el pedido tenga `target` unidades vivas. */
  assign(chainId: number, editionId: number, orderId: number, target: number): Promise<void>;
  markDead(chainId: number, editionId: number, units: number[]): Promise<void>;
  release(chainId: number, orderIds: number[]): Promise<void>;
  addReview(chainId: number, review: Review): Promise<void>;
  /** Última revisión por publicación (de una sola si se indica). */
  latestReviews(chainId: number, listingId?: number): Promise<Map<number, Review>>;
}

/** Para el servidor Node de desarrollo y las pruebas: se pierde al reiniciar. */
export class MemoryVaultStore implements VaultStore {
  private readonly nonces = new Map<string, number>();
  private readonly units = new Map<string, VaultRow & { chainId: number }>();
  private readonly reviews: (Review & { chainId: number })[] = [];

  async useNonce(id: string, expires: number, now: number) {
    for (const [k, v] of this.nonces) if (v < now) this.nonces.delete(k);
    if (this.nonces.has(id)) return false;
    this.nonces.set(id, expires);
    return true;
  }

  async putUnits(chainId: number, editionId: number, units: SealedUnit[]) {
    for (const u of units) {
      const key = `${chainId}:${editionId}:${u.unit}`;
      this.units.set(key, { ...u, chainId, editionId, orderId: this.units.get(key)?.orderId ?? null, dead: false });
    }
  }

  private rows(chainId: number) {
    return [...this.units.values()].filter((r) => r.chainId === chainId).sort((a, b) => a.editionId - b.editionId || a.unit - b.unit);
  }

  async editionUnits(chainId: number, editionId: number) {
    return this.rows(chainId).filter((r) => r.editionId === editionId).map((r) => ({ ...r }));
  }

  async orderUnits(chainId: number, orderId: number) {
    return this.rows(chainId).filter((r) => r.orderId === orderId).map((r) => ({ ...r }));
  }

  async assign(chainId: number, editionId: number, orderId: number, target: number) {
    // Sin `await` en medio: en un solo hilo es atómico.
    const rows = this.rows(chainId);
    let need = target - rows.filter((r) => r.orderId === orderId && !r.dead).length;
    for (const r of rows) {
      if (need <= 0) break;
      if (r.editionId === editionId && r.orderId === null && !r.dead) {
        r.orderId = orderId;
        need--;
      }
    }
  }

  async markDead(chainId: number, editionId: number, units: number[]) {
    for (const u of units) {
      const r = this.units.get(`${chainId}:${editionId}:${u}`);
      if (r) r.dead = true;
    }
  }

  async release(chainId: number, orderIds: number[]) {
    for (const r of this.rows(chainId)) if (r.orderId !== null && orderIds.includes(r.orderId)) r.orderId = null;
  }

  async addReview(chainId: number, review: Review) {
    this.reviews.push({ ...review, chainId });
  }

  async latestReviews(chainId: number, listingId?: number) {
    const out = new Map<number, Review>();
    for (const { chainId: c, ...r } of this.reviews) if (c === chainId && (listingId === undefined || r.listingId === listingId)) out.set(r.listingId, r);
    return out;
  }
}
