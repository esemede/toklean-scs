/** Índices de la compraventa y del P2P en D1: una fila por registro, separados por contrato. Sólo escribe lo que cambió. */
import type { D1Database, D1PreparedStatement } from '@cloudflare/workers-types';

const BATCH = 50;

export class D1IndexStore<S extends object> {
  private last = new Map<string, string>();

  /** `collections`: propiedades del estado que son mapas clave → registro; el resto se guarda junto. */
  constructor(
    private readonly db: D1Database,
    private readonly scope: string,
    private readonly collections: (keyof S & string)[],
  ) {}

  async load(): Promise<S | null> {
    const { results } = await this.db.prepare('SELECT tbl, key, json FROM indexed_rows WHERE scope = ?').bind(this.scope).all<{ tbl: string; key: string; json: string }>();
    const meta = results.find((r) => r.tbl === 'meta');
    if (!meta) return null;
    const state = JSON.parse(meta.json) as Record<string, unknown>;
    for (const c of this.collections) state[c] = {};
    this.last = new Map();
    for (const r of results) {
      this.last.set(`${r.tbl}/${r.key}`, r.json);
      if (r.tbl !== 'meta') (state[r.tbl] as Record<string, unknown>)[r.key] = JSON.parse(r.json);
    }
    return state as S;
  }

  async save(state: S): Promise<void> {
    const meta: Record<string, unknown> = { ...(state as Record<string, unknown>) };
    const next = new Map<string, string>();
    for (const c of this.collections) {
      for (const [key, value] of Object.entries(meta[c] as Record<string, unknown>)) next.set(`${c}/${key}`, JSON.stringify(value));
      delete meta[c];
    }
    next.set('meta/meta', JSON.stringify(meta));

    const split = (k: string) => [k.slice(0, k.indexOf('/')), k.slice(k.indexOf('/') + 1)] as const;
    const stmts: D1PreparedStatement[] = [];
    for (const [k, json] of next) {
      if (this.last.get(k) === json) continue;
      stmts.push(
        this.db
          .prepare('INSERT INTO indexed_rows (scope, tbl, key, json) VALUES (?, ?, ?, ?) ON CONFLICT(scope, tbl, key) DO UPDATE SET json = excluded.json')
          .bind(this.scope, ...split(k), json),
      );
    }
    for (const k of this.last.keys()) {
      if (!next.has(k)) stmts.push(this.db.prepare('DELETE FROM indexed_rows WHERE scope = ? AND tbl = ? AND key = ?').bind(this.scope, ...split(k)));
    }
    for (let i = 0; i < stmts.length; i += BATCH) await this.db.batch(stmts.slice(i, i + BATCH));
    this.last = next;
  }
}
