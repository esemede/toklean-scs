/**
 * Importa los puntos de reciclaje de Chile desde el extracto de Geofabrik (ODbL) y genera el SQL para D1.
 * No escribe en ninguna base: el SQL se aplica con `wrangler d1 execute` (docs/API-MAPA.md).
 *
 *   pnpm map:import --out <dir> [--pbf <archivo ya descargado>] [--min-points <n>] [--allow-big-change]
 *
 * `--allow-big-change` permite que el SQL active un lote que varíe más de ±40 % respecto al vigente.
 *
 * Necesita `curl` y Python con `scripts/requirements-osm.txt` (OSM_PYTHON=/ruta/al/venv/bin/python). Una sola descarga por
 * ejecución, comprobada con el .md5 que publica Geofabrik; programar como mucho una vez por semana.
 */
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { createReadStream, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import { assertPointCount, buildSql, parseMinPoints, toImportItem } from './import-osm-lib.ts';

const URL_EXTRACT = 'https://download.geofabrik.de/south-america/chile-latest.osm.pbf';
const USER_AGENT = 'toklean-map/1.0 (+https://toklean.cl)';

const { values } = parseArgs({ options: { out: { type: 'string' }, pbf: { type: 'string' }, 'min-points': { type: 'string' }, 'allow-big-change': { type: 'boolean' } } });
if (!values.out) throw new Error('falta --out <dir>');
const minPoints = parseMinPoints(values['min-points']);
const outDir = resolve(values.out);
const work = mkdtempSync(join(tmpdir(), 'osm-import-'));

function run(command: string, args: string[]): string {
  const r = spawnSync(command, args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] });
  if (r.status !== 0) throw new Error(`${command} terminó con ${r.status ?? r.error?.message}`);
  return r.stdout;
}

const curl = (url: string, file: string) =>
  run('curl', ['--fail', '--silent', '--show-error', '--location', '--proto', '=https', '--proto-redir', '=https', '--max-filesize', '2000000000',
    '--connect-timeout', '30', '--max-time', '1800', '--user-agent', USER_AGENT, '--output', file, '--write-out', '%{url_effective}', url]);

async function download(): Promise<string> {
  const file = join(work, 'chile.osm.pbf');
  const effective = curl(URL_EXTRACT, file);
  if (new URL(effective).hostname !== 'download.geofabrik.de') throw new Error(`descarga redirigida fuera de Geofabrik: ${effective}`);
  const md5File = join(work, 'chile.md5');
  curl(`${effective}.md5`, md5File);
  const hash = createHash('md5');
  for await (const chunk of createReadStream(file)) hash.update(chunk as Buffer);
  if (readFileSync(md5File, 'utf8').trim().split(/\s+/)[0] !== hash.digest('hex')) throw new Error('el md5 del extracto no coincide');
  console.log(`descargado ${effective} (${statSync(file).size} bytes, md5 correcto)`);
  return file;
}

try {
  const pbf = values.pbf ? resolve(values.pbf) : await download();
  const jsonl = join(work, 'elements.jsonl');
  const filter = join(dirname(fileURLToPath(import.meta.url)), 'osm-filter.py');
  const info = JSON.parse(run(process.env.OSM_PYTHON ?? 'python3', ['-I', filter, pbf, jsonl])) as {
    timestamp: string;
    skipped: number;
    rmSegments: number;
  };
  const dataDate = Math.floor(Date.parse(info.timestamp) / 1000);
  if (!Number.isFinite(dataDate)) throw new Error('el extracto no trae la fecha de sus datos (osmosis_replication_timestamp)');

  const categories: Record<string, number> = {};
  let total = 0;
  let metropolitana = 0;
  const items = [];
  for (const line of readFileSync(jsonl, 'utf8').split('\n').filter(Boolean)) {
    const element = JSON.parse(line);
    const item = toImportItem(element);
    if (!item) continue;
    items.push(item);
    total++;
    categories[item.category] = (categories[item.category] ?? 0) + 1;
    if (element.rm) metropolitana++;
  }
  assertPointCount(new Set(items.map((i) => i.id)).size, minPoints);

  const { sql, batch } = buildSql('osm', dataDate, items, { allowBigChange: values['allow-big-change'] });
  mkdirSync(outDir, { recursive: true });
  writeFileSync(join(outDir, 'map-points.sql'), sql);
  const summary = {
    extractDate: new Date(dataDate * 1000).toISOString(),
    batch,
    allowBigChange: values['allow-big-change'] ?? false,
    total,
    categories,
    // `null` si el extracto no trae el límite CL-RM.
    regionMetropolitana: info.rmSegments ? metropolitana : null,
    skippedWithoutGeometry: info.skipped,
    sqlBytes: Buffer.byteLength(sql),
  };
  writeFileSync(join(outDir, 'summary.json'), `${JSON.stringify(summary, null, 2)}\n`);
  console.log(JSON.stringify(summary, null, 2));
} finally {
  rmSync(work, { recursive: true, force: true });
}
