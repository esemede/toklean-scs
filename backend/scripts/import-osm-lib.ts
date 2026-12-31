/** Saneado y SQL de la importación de OSM (parte pura de `import-osm.ts`). */
import { createHash } from 'node:crypto';
import { toItem, type OsmElement } from '../src/map/normalize.ts';
import type { MapItem } from '../src/map/types.ts';

/** Una sentencia de D1 admite 100 kB. */
const MAX_STATEMENT_BYTES = 50_000;
const ORGANIZATION = /\b(municipalidad|municipio|fundaci[oó]n|corporaci[oó]n|cooperativa|empresas?|ltda|spa|s\.a\.?|eirl|gobierno|ministerio|universidad|colegio|reciclaje[s]?|recicla|triciclos|coaniquem|cenfa|codeff|cristalerias?|sorepa|recupac|gerdau|tetra pak|resimple)(?![\p{L}\p{N}])/iu;

/** Menos puntos que esto indica un extracto o un filtro roto. */
export const MIN_POINTS = 100;
/** Tope absoluto (cuota de D1 y señal de un filtro roto). No lo salta ningún flag. */
export const MAX_POINTS = 10_000;

/** `--min-points`: entero >= 1. Cualquier otra cosa desactivaría el mínimo sin avisar. */
export function parseMinPoints(value: string | undefined): number {
  if (value === undefined) return MIN_POINTS;
  if (!/^\d+$/.test(value) || Number(value) < 1) throw new Error(`--min-points debe ser un entero >= 1 (llegó "${value}")`);
  return Number(value);
}

export function assertPointCount(total: number, min: number): void {
  if (total < min) throw new Error(`sólo ${total} puntos (mínimo ${min}): no se genera SQL`);
  if (total > MAX_POINTS) throw new Error(`${total} puntos (máximo ${MAX_POINTS}): no se genera SQL`);
}

/** Celular chileno: 9 + 8 dígitos, con o sin 56 / +56 / 0056 / 0 delante y con cualquier separador. */
const SEP = String.raw`[\s().\-_·•]*`;
const MOBILE = new RegExp(String.raw`(?<!\d)(?:(?:\+|00)?${SEP}56${SEP})?(?:0${SEP})?9(?:${SEP}\d){8}(?!\d)`);
/** Correo escrito para esquivar la `@`: "a (at) b.cl", "a arroba b punto cl". */
const HIDDEN_EMAIL = /[\p{L}\d._+-]\s*(?:[[({]\s*(?:at|arroba)\s*[\])}]|\sarroba\s)\s*[\p{L}\d-]+\s*(?:\.|[[({]?\s*\b(?:punto|dot)\b)/iu;

export function hasPersonalData(value: string): boolean {
  const text = value
    .replace(/%([0-9a-f]{2})/gi, (_, h: string) => String.fromCharCode(parseInt(h, 16)))
    .normalize('NFKC') // dígitos y `@` de ancho completo, espacios raros
    .replace(/\p{Cf}/gu, '')
    .replace(/[\p{Pd}\u2212]/gu, '-');
  return text.includes('@') || MOBILE.test(text) || HIDDEN_EMAIL.test(text);
}

/**
 * Igual que el saneado de la API y, además, sin datos personales: se descarta todo texto con un correo o un celular
 * chileno (también nombre y horario) y los operadores que no se reconocen como organización (pueden ser personas).
 */
export function toImportItem(e: OsmElement): MapItem | null {
  // Primero las etiquetas originales (así un valor recortado no deja medio número) y después lo ya armado.
  const tags = e.tags && Object.fromEntries(Object.entries(e.tags).filter(([k, v]) => !hasPersonalData(k) && !(typeof v === 'string' && hasPersonalData(v))));
  const item = toItem({ ...e, tags });
  if (!item) return null;
  const clean = (v: string | null) => (v && hasPersonalData(v) ? null : v);
  return {
    ...item,
    name: clean(item.name),
    address: clean(item.address),
    openingHours: clean(item.openingHours),
    operator: item.operator && ORGANIZATION.test(item.operator) ? clean(item.operator) : null,
    website: clean(item.website),
    phone: clean(item.phone),
  };
}

const quote = (s: string) => `'${s.replaceAll("'", "''")}'`;

/**
 * SQL idempotente que reemplaza la capa de una fuente. Inserta un lote nuevo y lo activa sólo si llegó entero y, salvo
 * `allowBigChange`, si no varía más de ±40 % respecto al lote vigente; si no, falla a propósito (`NOT NULL constraint
 * failed: map_sources.batch`). Conserva el lote anterior para volver atrás y borra los demás: aunque las sentencias no
 * corrieran en una transacción, nunca se sirve una capa a medias.
 */
export function buildSql(source: string, dataDate: number, items: MapItem[], { allowBigChange = false } = {}): { sql: string; batch: string } {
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
  const n = sorted.length;
  const arrived = `(SELECT COUNT(*) FROM map_points WHERE source = ${src} AND batch = ${b})`;
  const current = `(SELECT COUNT(*) FROM map_points p JOIN map_sources s ON s.source = p.source AND s.batch = p.batch WHERE p.source = ${src})`;
  const tooDifferent = allowBigChange ? '' : ` OR (current > 0 AND (${n} * 5 > current * 7 OR ${n} * 5 < current * 3))`;
  out.push(
    `-- Falla a propósito si el lote llegó incompleto${allowBigChange ? '' : ' o varía más de ±40 %'}: no se activa nada.\n` +
      `INSERT INTO map_sources (source, batch, data_date) SELECT ${src}, NULL, 0\n` +
      `FROM (SELECT ${arrived} AS arrived, ${current} AS current) WHERE arrived <> ${n}${tooDifferent};`,
    `INSERT INTO map_sources (source, batch, data_date) SELECT ${src}, ${b}, ${dataDate}\n` +
      `WHERE ${arrived} = ${n}\n` +
      'ON CONFLICT(source) DO UPDATE SET\n' +
      '  previous_batch = CASE WHEN batch = excluded.batch THEN previous_batch ELSE batch END,\n' +
      '  previous_data_date = CASE WHEN batch = excluded.batch THEN previous_data_date ELSE data_date END,\n' +
      '  batch = excluded.batch, data_date = excluded.data_date;',
    `DELETE FROM map_points WHERE source = ${src} AND batch <> (SELECT batch FROM map_sources WHERE source = ${src})\n` +
      `AND batch IS NOT (SELECT previous_batch FROM map_sources WHERE source = ${src});`,
  );
  return { sql: `${out.join('\n')}\n`, batch };
}
