import type { D1Database } from '@cloudflare/workers-types';
import type { Cell } from '../src/map/cell.ts';
import type { MapCategory, MapPoints, MapStats, MapStore } from '../src/map/types.ts';

/** Fuente que se sirve. Al añadir otra hay que ampliar también `source`/`attribution` de la respuesta. */
const SOURCE = 'osm';

/** Puntos del lote vigente. */
const CURRENT = 'map_points p JOIN map_sources s ON s.source = p.source AND s.batch = p.batch';

export class D1MapStore implements MapStore {
  constructor(private readonly db: D1Database) {}

  async batch(): Promise<string | null> {
    const row = await this.db.prepare('SELECT batch FROM map_sources WHERE source = ?').bind(SOURCE).first<{ batch: string }>();
    return row?.batch ?? null;
  }

  async stats(materials: number): Promise<MapStats | null> {
    // Se agrega en SQL para no traer miles de filas al Worker. Misma transacción: todo sale del mismo lote.
    const [meta, categories, top] = await this.db.batch<{ batch?: string; data_date?: number; key?: string; count?: number }>([
      this.db.prepare('SELECT batch, data_date FROM map_sources WHERE source = ?').bind(SOURCE),
      this.db.prepare(`SELECT p.category AS key, COUNT(*) AS count FROM ${CURRENT} WHERE p.source = ? GROUP BY p.category`).bind(SOURCE),
      this.db
        .prepare(
          `SELECT m.value AS key, COUNT(*) AS count FROM ${CURRENT}, json_each(p.data, '$.materials') m
           WHERE p.source = ? GROUP BY m.value ORDER BY count DESC, m.value LIMIT ?`,
        )
        .bind(SOURCE, materials),
    ]);
    const current = meta?.results[0];
    if (!current) return null;
    return {
      batch: current.batch!,
      dataDate: current.data_date!,
      byCategory: Object.fromEntries(categories!.results.map((r) => [r.key as MapCategory, r.count!])),
      materials: top!.results.map((r) => ({ key: r.key!, count: r.count! })),
    };
  }

  async points(cell: Cell, limit: number): Promise<MapPoints | null> {
    const [south, west, north, east] = cell.bbox;
    const k = Math.cos((cell.lat * Math.PI) / 180) ** 2;
    // `batch` es una transacción: la fecha y los puntos salen del mismo lote aunque haya una importación en curso.
    const [meta, rows] = await this.db.batch<{ data_date?: number; data?: string }>([
      this.db.prepare('SELECT data_date FROM map_sources WHERE source = ?').bind(SOURCE),
      this.db
        .prepare(
          `SELECT p.data AS data FROM ${CURRENT}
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
