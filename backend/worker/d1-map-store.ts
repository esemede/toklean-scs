import type { D1Database } from '@cloudflare/workers-types';
import type { MapData, MapStore } from '../src/map/types.ts';

/** Las filas sin renovar en este tiempo se borran (acota el tamaño de la tabla). */
const KEEP_SECONDS = 90 * 24 * 3600;

/** Tope de filas: se conservan las celdas consultadas a Overpass más recientemente. */
export const MAX_CELLS = 500;

export class D1MapStore implements MapStore {
  constructor(private readonly db: D1Database) {}

  async get(cell: string): Promise<MapData | null> {
    const row = await this.db.prepare('SELECT data FROM map_cache WHERE cell = ?').bind(cell).first<{ data: string }>();
    return row ? (JSON.parse(row.data) as MapData) : null;
  }

  async put(cell: string, data: MapData) {
    await this.db.batch([
      this.db.prepare('DELETE FROM map_cache WHERE generated_at < ?').bind(data.generatedAt - KEEP_SECONDS),
      this.db
        .prepare('INSERT INTO map_cache (cell, generated_at, data) VALUES (?, ?, ?) ON CONFLICT(cell) DO UPDATE SET generated_at = excluded.generated_at, data = excluded.data')
        .bind(cell, data.generatedAt, JSON.stringify(data)),
      this.db.prepare('DELETE FROM map_cache WHERE cell NOT IN (SELECT cell FROM map_cache ORDER BY generated_at DESC LIMIT ?)').bind(MAX_CELLS),
    ]);
  }
}
