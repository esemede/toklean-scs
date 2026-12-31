/** Saneado y SQL de la importación de OSM (parte pura de `import-osm.ts`). */
import { createHash } from 'node:crypto';
import { toItem, type OsmElement } from '../src/map/normalize.ts';
import type { MapItem } from '../src/map/types.ts';

/** Una sentencia de D1 admite 100 kB. */
const MAX_STATEMENT_BYTES = 50_000;
const ORGANIZATION = /\b(municipalidad|municipio|fundaci[oó]n|corporaci[oó]n|cooperativa|empresas?|ltda|spa|s\.a\.?|eirl|gobierno|ministerio|universidad|colegio|reciclaje[s]?|recicla|triciclos|coaniquem|cenfa|codeff|cristalerias?|sorepa|recupac|gerdau|tetra pak|resimple)(?![\p{L}\p{N}])/iu;

/**
 * Igual que el saneado de la API y, además, sin datos personales: fuera los textos con `@` (correos), los celulares
 * chilenos y los operadores que no se reconocen como organización (pueden ser personas).
 */
export function toImportItem(e: OsmElement): MapItem | null {
  const item = toItem(e);
  if (!item) return null;
  const clean = (v: string | null) => (v?.includes('@') ? null : v);
  const mobile = (v: string) => /(^|[;,/])\s*(\+?\s*56[\s().-]*)?0?9[\s().-]*\d([\s().-]*\d){7}/.test(v);
  return {
    ...item,
    name: clean(item.name),
    address: clean(item.address),
    openingHours: clean(item.openingHours),
    operator: item.operator && ORGANIZATION.test(item.operator) ? clean(item.operator) : null,
    website: clean(item.website),
    phone: item.phone && !mobile(item.phone) ? item.phone : null,
  };
}

const quote = (s: string) => `'${s.replaceAll("'", "''")}'`;

/**
 * SQL idempotente que reemplaza la capa de una fuente. Inserta un lote nuevo, lo activa sólo si llegó entero y borra
 * los demás: aunque las sentencias no corrieran en una transacción, nunca se sirve una capa a medias.
 */
export function buildSql(source: string, dataDate: number, items: MapItem[]): { sql: string; batch: string } {
  const sorted = [...new Map(items.map((i) => [i.id, i])).values()].sort((a, b) => (a.id < b.id ? -1 : 1));
  const hash = createHash('sha256').update(JSON.stringify(sorted)).digest('hex').slice(0, 12);
  const batch = `${dataDate}-${hash}`;
  const [src, b] = [quote(source), quote(batch)];
  const out = [`-- Capa "${source}": ${sorted.length} puntos, datos del ${new Date(dataDate * 1000).toISOString()}. © OpenStreetMap contributors (ODbL).`];
  const head = 'INSERT OR REPLACE INTO map_points (source, batch, id, category, lat, lon, data) VALUES\n';
  let rows: string[] = [];
  let size = 0;
  const flush = () => {
    if (rows.length) out.push(`${head}${rows.join(',\n')};`);
    rows = [];
    size = 0;
  };
  for (const i of sorted) {
    const row = `(${src},${b},${quote(i.id)},${quote(i.category)},${i.lat},${i.lon},${quote(JSON.stringify(i))})`;
    const bytes = Buffer.byteLength(row) + 2;
    if (size + bytes > MAX_STATEMENT_BYTES) flush();
    rows.push(row);
    size += bytes;
  }
  flush();
  out.push(
    `INSERT INTO map_sources (source, batch, data_date) SELECT ${src}, ${b}, ${dataDate}\n` +
      `WHERE (SELECT COUNT(*) FROM map_points WHERE source = ${src} AND batch = ${b}) = ${sorted.length}\n` +
      'ON CONFLICT(source) DO UPDATE SET batch = excluded.batch, data_date = excluded.data_date;',
    `DELETE FROM map_points WHERE source = ${src} AND batch <> (SELECT batch FROM map_sources WHERE source = ${src});`,
  );
  return { sql: `${out.join('\n')}\n`, batch };
}
