import type { D1Database } from '@cloudflare/workers-types';
import type { Cell } from '../src/map/cell.ts';
import type { MapPoints, MapStore } from '../src/map/types.ts';

/** Fuente que se sirve. Al añadir otra hay que ampliar también `source`/`attribution` de la respuesta. */
const SOURCE = 'osm';

export class D1MapStore implements MapStore {
  constructor(private readonly db: D1Database) {}

  async points(cell: Cell, limit: number): Promise<MapPoints | null> {
    const [south, west, north, east] = cell.bbox;
    const k = Math.cos((cell.lat * Math.PI) / 180) ** 2;
    // `batch` es una transacción: la fecha y los puntos salen del mismo lote aunque haya una importación en curso.
    const [meta, rows] = await this.db.batch<{ data_date?: number; data?: string }>([
      this.db.prepare('SELECT data_date FROM map_sources WHERE source = ?').bind(SOURCE),
      this.db
        .prepare(
          `SELECT p.data AS data FROM map_points p JOIN map_sources s ON s.source = p.source AND s.batch = p.batch
           WHERE p.source = ? AND p.lat BETWEEN ? AND ? AND p.lon BETWEEN ? AND ?
           ORDER BY p.category = 'contenedor', (p.lat - ?) * (p.lat - ?) + (p.lon - ?) * (p.lon - ?) * ?, p.id
           LIMIT ?`,
        )
        .bind(SOURCE, south, north, west, east, cell.lat, cell.lat, cell.lon, cell.lon, k, limit),
    ]);
    const dataDate = meta?.results[0]?.data_date;
    if (dataDate === undefined) return null;
    return { dataDate, items: rows!.results.map((r) => JSON.parse(r.data!)) };
  }
}
