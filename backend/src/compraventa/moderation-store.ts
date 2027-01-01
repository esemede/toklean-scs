/** Denuncias, decisiones y apelaciones. Las decisiones son públicas; el texto y la identidad del denunciante, no. */
import { sha256Hex } from '../metadata/schema.ts';
import type { Scope } from '../vault/store.ts';

export const REPORT_CATEGORIES = ['prohibited', 'stolen_or_fake', 'misleading', 'personal_data', 'other'] as const;
export type ReportCategory = (typeof REPORT_CATEGORIES)[number];
export const REPORT_RETENTION = 180 * 86_400;

export interface Report {
  listingId: number;
  reporter: string;
  category: string;
  text: string;
  createdAt: number;
}
export interface Decision {
  id: number;
  listingId: number;
  kind: 'decision' | 'appeal';
  /** Decisión apelada, cuando `kind` es `appeal`. */
  appealOf: number | null;
  action: 'hide' | 'show';
  category: string;
  reason: string;
  moderator: string;
  metadataHash: string;
  createdAt: number;
}
export interface Appeal {
  decisionId: number;
  listingId: number;
  author: string;
  text: string;
  resolved: boolean;
  createdAt: number;
}

export interface ModerationStore {
  /** `false` si esa wallet ya denunció la publicación. */
  addReport(scope: Scope, r: Report): Promise<boolean>;
  reports(scope: Scope): Promise<Report[]>;
  addDecision(scope: Scope, d: Omit<Decision, 'id'>): Promise<number>;
  /** Más recientes primero. */
  decisions(scope: Scope): Promise<Decision[]>;
  /** `false` si esa decisión ya se apeló. */
  addAppeal(scope: Scope, a: Appeal): Promise<boolean>;
  appeals(scope: Scope): Promise<Appeal[]>;
  resolveAppeal(scope: Scope, decisionId: number): Promise<void>;
  /** Borra texto e identidad de las denuncias antiguas (queda la huella, para no aceptar repetidas). */
  anonymizeReports(before: number): Promise<void>;
}

export const reporterHash = (reporter: string) => (reporter.startsWith('0x') ? sha256Hex(reporter.toLowerCase()) : reporter);

const inScope = (s: Scope) => `${s.chainId}:${s.contract}`;

/** Servidor de desarrollo y pruebas. */
export class MemoryModerationStore implements ModerationStore {
  private readonly r: (Report & { scope: string; hash: string })[] = [];
  private readonly d: (Decision & { scope: string })[] = [];
  private readonly a: (Appeal & { scope: string })[] = [];

  async addReport(scope: Scope, r: Report) {
    const hash = reporterHash(r.reporter);
    if (this.r.some((x) => x.scope === inScope(scope) && x.listingId === r.listingId && x.hash === hash)) return false;
    this.r.push({ ...r, scope: inScope(scope), hash });
    return true;
  }
  async reports(scope: Scope) {
    return this.r.filter((x) => x.scope === inScope(scope)).map(({ scope: _s, hash: _h, ...r }) => r);
  }
  async addDecision(scope: Scope, d: Omit<Decision, 'id'>) {
    const id = this.d.length + 1;
    this.d.push({ ...d, id, scope: inScope(scope) });
    return id;
  }
  async decisions(scope: Scope) {
    return this.d.filter((x) => x.scope === inScope(scope)).map(({ scope: _s, ...d }) => d).reverse();
  }
  async addAppeal(scope: Scope, a: Appeal) {
    if (this.a.some((x) => x.scope === inScope(scope) && x.decisionId === a.decisionId)) return false;
    this.a.push({ ...a, scope: inScope(scope) });
    return true;
  }
  async appeals(scope: Scope) {
    return this.a.filter((x) => x.scope === inScope(scope)).map(({ scope: _s, ...a }) => a);
  }
  async resolveAppeal(scope: Scope, decisionId: number) {
    for (const a of this.a) if (a.scope === inScope(scope) && a.decisionId === decisionId) a.resolved = true;
  }
  async anonymizeReports(before: number) {
    for (const r of this.r) if (r.createdAt < before) Object.assign(r, { text: '', reporter: r.hash });
  }
}

export async function moderationState(store: ModerationStore, scope: Scope) {
  const [decisions, appeals] = await Promise.all([store.decisions(scope), store.appeals(scope)]);
  const latest = new Map<number, Decision>();
  for (const d of decisions) if (!latest.has(d.listingId)) latest.set(d.listingId, d);
  return { decisions: latest, appeals: new Map(appeals.map((a) => [a.decisionId, a])) };
}
