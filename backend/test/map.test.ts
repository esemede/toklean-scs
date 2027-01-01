import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { describe, expect, it, vi } from 'vitest';
import { D1MapStore } from '../worker/d1-map-store.ts';
import { createApi, type ApiDeps } from '../src/api/router.ts';
import { cellOf } from '../src/map/cell.ts';
import { cleanText, limitItems, MAX_ITEMS, MAX_ITEMS_BYTES, toItem } from '../src/map/normalize.ts';
import { parseRegions } from '../src/map/region.ts';
import { CACHE_SECONDS, MapService, STALE_AFTER_SECONDS, type MapServiceOptions } from '../src/map/service.ts';
import { assertPointCount, buildSql, hasPersonalData, MAX_POINTS, MIN_POINTS, parseMinPoints, toImportItem } from '../scripts/import-osm-lib.ts';

const { DatabaseSync } = createRequire(import.meta.url)('node:sqlite') as typeof import('node:sqlite');
const DATE = 1_800_000_000;
const node = (id: number, tags: Record<string, string>, lat = -33.45, lon = -70.66) => ({ type: 'node', id, lat, lon, tags });
const item = (id: number, tags: Record<string, string> = { amenity: 'recycling', recycling_type: 'centre' }, lat = -33.45, lon = -70.66) => toItem(node(id, tags, lat, lon))!;

/** D1 sobre SQLite en memoria, con la migración real. */
function database() {
  const db = new DatabaseSync(':memory:');
  for (const m of ['0005_map_points', '0006_map_previous_batch']) db.exec(readFileSync(new URL(`../worker/migrations/${m}.sql`, import.meta.url), 'utf8'));
  const statement = (sql: string, args: any[] = []) => ({
    bind: (...a: any[]) => statement(sql, a),
    first: () => db.prepare(sql).get(...args) ?? null,
    all: () => ({ results: db.prepare(sql).all(...args) }),
  });
  const d1 = { prepare: statement, batch: async (s: { all(): unknown }[]) => s.map((x) => x.all()) };
  const load = (items = [item(1)], date = DATE) => db.exec(buildSql('osm', date, items).sql);
  return { db, load, store: new D1MapStore(d1 as never) };
}

function setup(over: Partial<MapServiceOptions> = {}) {
  const clock = { t: DATE };
  const { db, load, store } = database();
  load();
  const points = vi.spyOn(store, 'points');
  const stats = vi.spyOn(store, 'stats');
  const map = new MapService({ store, now: () => clock.t, ...over });
  const api = createApi({ map, corsOrigins: ['https://toklean.cl'], uploadsPerHour: 1, deployment: {}, indexer: { state: {} }, private: undefined } as unknown as ApiDeps);
  const request = async (path: string, headers: Record<string, string> = {}) => {
    const res = await api(new Request(`https://api.test/v1/map/${path}`, { headers }));
    return { res, body: (await res.json()) as any };
  };
  const get = (query: string, headers?: Record<string, string>) => request(`points${query}`, headers);
  return { clock, db, load, points, stats, get, getStats: (headers?: Record<string, string>) => request('stats', headers) };
}

describe('celda', () => {
  it('ajusta a 0,2° y cubre ±0,2° alrededor', () => {
    expect(cellOf(-33.4489, -70.6693)).toEqual({ key: '-168:-354', lat: -33.5, lon: -70.7, bbox: [-33.8, -71, -33.2, -70.4] });
    expect(cellOf(-33.41, -70.79).key).toBe(cellOf(-33.59, -70.61).key);
  });
  it('recorta en los extremos', () => {
    expect(cellOf(90, 180).bbox).toEqual([89.6, 179.6, 90, 180]);
    expect(cellOf(-90, -180).bbox).toEqual([-90, -180, -89.6, -179.6]);
  });
});

describe('normalización', () => {
  it.each([
    [{ amenity: 'recycling', recycling_type: 'centre' }, 'punto_limpio'],
    [{ amenity: 'recycling', recycling_type: 'container' }, 'contenedor'],
    [{ shop: 'scrap_yard' }, 'acopio'],
    [{ amenity: 'waste_transfer_station' }, 'acopio'],
    [{ industrial: 'recycling' }, 'industria'],
    [{ craft: 'recycling' }, 'industria'],
    [{ man_made: 'recycling_plant' }, 'industria'],
    [{ amenity: 'recycling' }, 'otro'],
  ])('categoría de %o', (tags, category) => expect(toItem(node(1, tags as Record<string, string>))?.category).toBe(category));

  it('arma el elemento y sanea lo que viene de terceros', () => {
    const item = toItem({
      type: 'way',
      id: 7,
      center: { lat: -33.4, lon: -70.6 },
      tags: {
        name: '<b>Punto\u202E limpio</b>\u200B\n',
        'recycling:glass_bottles': 'yes',
        'recycling:paper': 'yes',
        'recycling:plastic': 'no',
        'addr:street': 'Av. Matta',
        'addr:housenumber': '10',
        'addr:city': 'Santiago',
        opening_hours: 'Mo-Fr 09:00-18:00',
        website: 'javascript:alert(1)',
        'contact:phone': '+56 2 1234 5678',
      },
    });
    expect(item).toEqual({
      id: 'way/7', category: 'otro', name: 'Punto limpio', lat: -33.4, lon: -70.6, materials: ['glass_bottles', 'paper'],
      address: 'Av. Matta 10, Santiago', openingHours: 'Mo-Fr 09:00-18:00', operator: null, website: null, phone: '+56 2 1234 5678',
      osmUrl: 'https://www.openstreetmap.org/way/7',
    });
    expect(toItem(node(1, { website: 'https://ejemplo.cl' }))?.website).toBe('https://ejemplo.cl/');
    expect(toItem(node(1, { website: 'https://u:p@ejemplo.cl' }))?.website).toBeNull();
    expect(cleanText('x'.repeat(500), 120)).toHaveLength(120);
  });

  it('descarta elementos inválidos', () => {
    expect(toItem(node(1, {}, 999))).toBeNull();
    expect(toItem({ type: 'node', id: 1.5, lat: 0, lon: 0, tags: {} })).toBeNull();
    expect(toItem({ type: 'node', id: 1, tags: {} })).toBeNull();
  });

});

describe('tope de la respuesta', () => {
  it('recorta a MAX_ITEMS y lo marca', () => {
    const r = limitItems(Array.from({ length: MAX_ITEMS + 1 }, (_, i) => item(i + 1)));
    expect(r.truncated).toBe(true);
    expect(r.items).toHaveLength(MAX_ITEMS);
    expect(limitItems([item(1)]).truncated).toBe(false);
  });

  it('recorta items hasta 1 MB serializado', () => {
    const tags = Object.fromEntries(Array.from({ length: 40 }, (_, i) => [`recycling:${'m'.repeat(36)}_${i}`, 'yes']));
    const r = limitItems(Array.from({ length: MAX_ITEMS }, (_, i) => item(i + 1, { ...tags, name: 'ñ'.repeat(120) })));
    expect(r.truncated).toBe(true);
    expect(r.items.length).toBeGreaterThan(0);
    expect(new TextEncoder().encode(JSON.stringify(r.items)).length).toBeLessThanOrEqual(MAX_ITEMS_BYTES);
  });
});

describe('importación', () => {
  it('no importa correos, celulares ni operadores que puedan ser personas', () => {
    const base = { email: 'a@b.cl', 'contact:email': 'a@b.cl' };
    const person = toImportItem(node(1, { ...base, name: 'escribir a juan@x.cl', operator: 'Juan Pérez Soto', phone: '+56 9 8765 4321' }))!;
    expect(person).toMatchObject({ name: null, operator: null, phone: null });
    expect(JSON.stringify(person)).not.toContain('@');
    const org = toImportItem(node(2, { operator: 'Municipalidad de Ñuñoa', phone: '+56 2 2345 6789' }))!;
    expect(org).toMatchObject({ operator: 'Municipalidad de Ñuñoa', phone: '+56 2 2345 6789' });
    expect(toImportItem(node(3, { phone: '987654321' }))!.phone).toBeNull();
  });

  it.each([
    '+56 9 8765 4321', '+56987654321', '56987654321', '987654321', '9 8765 4321', '09 8765 4321', '+56-9-8765-4321',
    '+56.9.8765.4321', '(+56 9) 8765 4321', '+56 (9) 87654321', '+56 (0) 9 8765 4321', '0056 9 8765 4321', '(9) 8765-4321',
    '9\u00a08765\u20134321', '+56 9 87\u200b65 4321', '９８７６５４３２１', 'Cel: 98765432 1', 'https://wa.me/56987654321',
    '+56 2 2345 6789; +56 9 8765 4321', 'juan@x.cl', 'juan＠x.cl', 'https://x.cl/?m=juan%40x.cl', 'juan (at) x.cl',
    'juan [arroba] x punto cl', 'juan arroba x.cl',
  ])('detecta datos personales: %s', (v) => expect(hasPersonalData(v)).toBe(true));

  it.each([
    '+56 2 2345 6789', '+56 32 225 4000', '600 123 4567', 'Mo-Fr 09:00-18:00; Sa 09:00-13:00', 'Av. Matta 987, Santiago',
    'Punto limpio @'.replace('@', 'arroba'), 'https://www.facebook.com/profile.php?id=100069123456789',
  ])('no confunde con datos personales: %s', (v) => expect(hasPersonalData(v)).toBe(false));

  it('limpia todos los textos, incluidos nombre, horario, dirección, sitio y materiales', () => {
    const r = toImportItem(node(1, {
      name: 'Acopio Don Pepe 9 8765 4321',
      opening_hours: 'Mo-Fr 09:00-18:00 "avisar al +56987654321"',
      'addr:street': '9 8765',
      'addr:housenumber': '4321',
      operator: 'Reciclajes ventas@x.cl',
      website: 'https://wa.me/56987654321',
      'contact:website': 'https://ejemplo.cl',
      'recycling:987654321': 'yes',
      'recycling:paper': 'yes',
    }))!;
    expect(r).toMatchObject({ name: null, openingHours: null, address: null, operator: null, website: 'https://ejemplo.cl/', materials: ['paper'] });
    // Un número partido por el recorte del nombre tampoco se cuela.
    expect(toImportItem(node(2, { name: `${'x'.repeat(110)} 9 8765 4321` }))!.name).toBeNull();
  });

  it('valida --min-points y los topes', () => {
    expect(parseMinPoints(undefined)).toBe(MIN_POINTS);
    expect(parseMinPoints('1')).toBe(1);
    for (const bad of ['', 'abc', '0', '-1', '1.5', '1e3', 'NaN']) expect(() => parseMinPoints(bad)).toThrow('--min-points');
    expect(() => assertPointCount(99, 100)).toThrow('mínimo');
    expect(() => assertPointCount(MAX_POINTS + 1, 1)).toThrow('máximo');
    expect(() => assertPointCount(MAX_POINTS, 1)).not.toThrow();
  });

  const ids = (db: InstanceType<typeof DatabaseSync>) => db.prepare('SELECT id FROM map_points ORDER BY id').all().map((r) => r.id);

  it('es idempotente, reemplaza la capa y respeta otras fuentes', () => {
    const { db, load } = database();
    db.exec(buildSql('otra', DATE, [item(9)]).sql);
    load([item(1), item(2)]);
    load([item(1), item(2)]);
    expect(ids(db)).toEqual(['node/1', 'node/2', 'node/9']);
    load([item(3, { name: "O'Higgins; --" }), item(4)], DATE + 100);
    load([item(5), item(6)], DATE + 100);
    // Queda el vigente y el anterior; el de antes se borra.
    expect(ids(db)).toEqual(['node/3', 'node/4', 'node/5', 'node/6', 'node/9']);
    expect(db.prepare("SELECT data_date FROM map_sources WHERE source = 'osm'").get()).toEqual({ data_date: DATE + 100 });
  });

  it('parte las sentencias y no activa una importación incompleta', () => {
    const { db, load } = database();
    load([item(1)]);
    const { sql } = buildSql('osm', DATE + 100, Array.from({ length: 600 }, (_, i) => item(i + 2)));
    const statements = sql.split(/;\n/).filter((s) => s.trim());
    expect(Math.max(...statements.map((s) => Buffer.byteLength(s)))).toBeLessThan(60_000);
    expect(statements.length).toBeGreaterThan(3);
    // Se pierde el primer INSERT: falla y el lote anterior sigue activo.
    expect(() => {
      for (const s of statements.slice(1)) db.exec(s);
    }).toThrow('NOT NULL');
    expect(db.prepare('SELECT data_date FROM map_sources').get()).toEqual({ data_date: DATE });
  });

  const many = (n: number) => Array.from({ length: n }, (_, i) => item(i + 1));

  it('aborta si varía más de ±40 % respecto al vigente, salvo con allowBigChange', () => {
    const { db, load } = database();
    load(many(10));
    for (const n of [5, 15]) expect(() => load(many(n), DATE + n)).toThrow('NOT NULL');
    expect(db.prepare('SELECT data_date FROM map_sources').get()).toEqual({ data_date: DATE });
    load(many(14), DATE + 1);
    load(many(9), DATE + 2); // 14 -> 9 es -36 %
    db.exec(buildSql('osm', DATE + 3, many(2), { allowBigChange: true }).sql);
    expect(db.prepare('SELECT data_date FROM map_sources').get()).toEqual({ data_date: DATE + 3 });
  });

  it('la vuelta atrás documentada recupera el lote anterior', async () => {
    const { db, load, store } = database();
    load([item(1)]);
    load([item(2)], DATE + 100);
    const doc = readFileSync(new URL('../../docs/API-MAPA.md', import.meta.url), 'utf8');
    db.exec(/--command "(UPDATE map_sources [^"]+)"/.exec(doc)![1]!);
    const served = await store.points(cellOf(-33.45, -70.66), 10);
    expect(served).toMatchObject({ dataDate: DATE, items: [{ id: 'node/1' }] });
  });
});

describe('GET /v1/map/points', () => {
  const Q = '?lat=-33.4489&lon=-70.6693';

  it('responde el contrato desde la base y reutiliza la celda en memoria', async () => {
    const { get, points, clock } = setup();
    const { res, body } = await get(Q, { origin: 'https://toklean.cl' });
    expect(res.status).toBe(200);
    expect(res.headers.get('access-control-allow-origin')).toBe('https://toklean.cl');
    expect(body).toMatchObject({ cell: { lat: -33.5, lon: -70.7 }, generatedAt: new Date(DATE * 1000).toISOString(), stale: false, source: 'OpenStreetMap', attribution: '© OpenStreetMap contributors (ODbL)', truncated: false });
    expect(body.items).toEqual([item(1)]);
    await get('?lat=-33.55&lon=-70.65');
    expect(points).toHaveBeenCalledTimes(1);
    clock.t += CACHE_SECONDS;
    await get(Q);
    expect(points).toHaveBeenCalledTimes(2);
  });

  it('sólo devuelve la celda y su margen: primero los que no son contenedores y los más cercanos', async () => {
    const { get, db } = setup();
    const layer = [
      item(1, { amenity: 'recycling', recycling_type: 'container' }, -33.5, -70.7),
      item(2, { amenity: 'recycling', recycling_type: 'centre' }, -33.79, -70.99),
      item(3, { amenity: 'recycling', recycling_type: 'centre' }, -33.51, -70.7),
      item(4, {}, -33.9, -70.7),
      item(5, {}, -33.5, -70.3),
    ];
    db.exec(buildSql('osm', DATE, layer, { allowBigChange: true }).sql);
    expect((await get(Q)).body.items.map((i: any) => i.id)).toEqual(['node/3', 'node/2', 'node/1']);
  });

  it('marca stale pasados 45 días', async () => {
    const { get, clock } = setup();
    clock.t += STALE_AFTER_SECONDS;
    expect((await get(Q)).body.stale).toBe(false);
    clock.t += CACHE_SECONDS + 1;
    const { body, res } = await get(Q);
    expect(body.stale).toBe(true);
    expect(res.headers.get('cache-control')).toContain('max-age=60');
  });

  it('503 sin importación o sin la migración', async () => {
    for (const sql of ['DELETE FROM map_sources', 'DROP TABLE map_points']) {
      const { get, db } = setup();
      db.exec(sql);
      const { res, body } = await get(Q);
      expect(res.status).toBe(503);
      expect(body.error.code).toBe('map_unavailable');
    }
  });

  it('sirve la última copia si la base falla', async () => {
    const { get, db, clock } = setup();
    await get(Q);
    db.exec('DROP TABLE map_points');
    clock.t += CACHE_SECONDS;
    expect((await get(Q)).body.items).toHaveLength(1);
  });

  it.each(['', '?lat=1', '?lat=&lon=1', '?lat=91&lon=0', '?lat=0&lon=181', '?lat=abc&lon=0', '?lat=Infinity&lon=0'])('400 con %s', async (q) => {
    const { get, points } = setup();
    const { res, body } = await get(q);
    expect(res.status).toBe(400);
    expect(body.error.code).toBe('invalid_query');
    expect(points).not.toHaveBeenCalled();
  });

  it('limita por IP sólo las celdas que no están en memoria', async () => {
    const { get } = setup({ perIpPerHour: 1 });
    const ip = { 'cf-connecting-ip': '203.0.113.5' };
    expect((await get(Q, ip)).res.status).toBe(200);
    const limited = await get('?lat=-20&lon=-70', ip);
    expect(limited.res.status).toBe(429);
    expect(limited.body.error.code).toBe('rate_limited');
    expect((await get(Q, ip)).res.status).toBe(200);
    expect((await get('?lat=-20&lon=-70', { 'cf-connecting-ip': '203.0.113.6' })).res.status).toBe(200);
  });

  it.each(['-33.45,-70.66', '-27.11,-109.35', '-33.64,-78.83', '-53.16,-70.91', '-18.47,-70.3'])('sirve Chile (%s)', async (p) => {
    const [lat, lon] = p.split(',');
    expect((await setup().get(`?lat=${lat}&lon=${lon}`)).res.status).toBe(200);
  });

  it.each(['-34.6,-58.38', '-12.05,-77.04', '40.4,-3.7', '-17.3,-70'])('422 fuera de la región (%s)', async (p) => {
    const [lat, lon] = p.split(',');
    const { get, points } = setup();
    const { res, body } = await get(`?lat=${lat}&lon=${lon}`);
    expect(res.status).toBe(422);
    expect(body.error.code).toBe('outside_region');
    expect(points).not.toHaveBeenCalled();
  });

  it('MAP_REGIONS cambia las regiones y rechaza valores inválidos', async () => {
    const { get } = setup({ regions: parseRegions('40,-4,41,-3; -35,-59,-34,-58') });
    expect((await get('?lat=40.4&lon=-3.7')).res.status).toBe(200);
    expect((await get(Q)).res.status).toBe(422);
    expect(parseRegions('')).toEqual(parseRegions(undefined));
    for (const bad of ['1,2,3', 'a,b,c,d', '1,,2,3', '10,0,0,1', '0,0,91,1']) expect(() => parseRegions(bad)).toThrow('MAP_REGIONS');
  });
});

describe('GET /v1/map/stats', () => {
  const recycling = (id: number, type: string, ...materials: string[]) =>
    item(id, { amenity: 'recycling', recycling_type: type, ...Object.fromEntries(materials.map((m) => [`recycling:${m}`, 'yes'])) });

  it('responde el contrato con las métricas del lote vigente', async () => {
    const { getStats, db, load } = setup();
    db.exec(buildSql('otra', DATE, [recycling(99, 'centre', 'paper')]).sql);
    load([recycling(50, 'centre', 'oil')], DATE + 1); // lote anterior, no cuenta
    const materials = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i'];
    db.exec(buildSql('osm', DATE + 2, [recycling(1, 'centre', ...materials, 'paper'), recycling(2, 'container', 'paper', 'i'), item(3, { shop: 'scrap_yard' })], { allowBigChange: true }).sql);
    const { res, body } = await getStats({ origin: 'https://toklean.cl' });
    expect(res.status).toBe(200);
    expect(res.headers.get('access-control-allow-origin')).toBe('https://toklean.cl');
    expect(res.headers.get('cache-control')).toBe('public, max-age=3600');
    expect(body).toEqual({
      total: 3,
      byCategory: { punto_limpio: 1, contenedor: 1, acopio: 1, industria: 0, otro: 0 },
      materials: [{ key: 'i', count: 2 }, { key: 'paper', count: 2 }, ...['a', 'b', 'c', 'd', 'e', 'f'].map((key) => ({ key, count: 1 }))],
      dataDate: new Date((DATE + 2) * 1000).toISOString(),
      source: 'OpenStreetMap',
      attribution: '© OpenStreetMap contributors (ODbL)',
    });
  });

  it('agrega una vez por lote', async () => {
    const { getStats, stats, db, clock } = setup();
    await getStats();
    await getStats();
    clock.t += CACHE_SECONDS;
    await getStats();
    expect(stats).toHaveBeenCalledTimes(1);
    db.exec(buildSql('osm', DATE + 100, [item(1), item(2)], { allowBigChange: true }).sql);
    expect((await getStats()).body.total).toBe(1); // aún no toca mirar el lote
    clock.t += CACHE_SECONDS;
    expect((await getStats()).body.total).toBe(2);
    expect(stats).toHaveBeenCalledTimes(2);
  });

  it('503 sin importación o sin la migración', async () => {
    for (const sql of ['DELETE FROM map_sources', 'DROP TABLE map_points']) {
      const { getStats, db } = setup();
      db.exec(sql);
      const { res, body } = await getStats();
      expect(res.status).toBe(503);
      expect(body.error.code).toBe('map_unavailable');
    }
  });

  it('sirve la última copia si la base falla', async () => {
    const { getStats, db, clock } = setup();
    await getStats();
    db.exec('DROP TABLE map_sources');
    clock.t += CACHE_SECONDS;
    expect((await getStats()).body.total).toBe(1);
  });
});
