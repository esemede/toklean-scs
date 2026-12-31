import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { describe, expect, it, vi } from 'vitest';
import { D1MapStore, MAX_CELLS } from '../worker/d1-map-store.ts';
import { createApi, type ApiDeps } from '../src/api/router.ts';
import { cellOf } from '../src/map/cell.ts';
import { cleanText, MAX_ITEMS, MAX_ITEMS_BYTES, normalize, toItem } from '../src/map/normalize.ts';
import { parseRegions } from '../src/map/region.ts';
import { MapService, TTL_SECONDS, type MapServiceOptions } from '../src/map/service.ts';
import { MemoryMapStore } from '../src/map/types.ts';

const node = (id: number, tags: Record<string, string>, lat = -33.45, lon = -70.66) => ({ type: 'node', id, lat, lon, tags });
const ok = (elements: unknown[] = [node(1, { amenity: 'recycling', recycling_type: 'centre' })]) => new Response(JSON.stringify({ elements }));

function setup(over: Partial<MapServiceOptions> = {}) {
  const clock = { t: 1_800_000_000 };
  const fetchImpl = vi.fn(async (_url: string, _init: RequestInit) => ok());
  const store = new MemoryMapStore();
  const map = new MapService({ store, fetchImpl, now: () => clock.t, ...over });
  const api = createApi({ map, corsOrigins: ['https://toklean.cl'], uploadsPerHour: 1, deployment: {}, indexer: { state: {} }, private: undefined } as unknown as ApiDeps);
  const get = async (query: string, headers: Record<string, string> = {}) => {
    const res = await api(new Request(`https://api.test/v1/map/points${query}`, { headers }));
    return { res, body: (await res.json()) as any };
  };
  return { clock, fetchImpl, store, map, get };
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

  it('al recortar conserva los no contenedores y los más cercanos', () => {
    const far = node(9999, { amenity: 'recycling', recycling_type: 'centre' }, -33.8, -71);
    const containers = Array.from({ length: MAX_ITEMS + 5 }, (_, i) => node(i + 1, { amenity: 'recycling', recycling_type: 'container' }, -33.5 - i * 0.0001, -70.7));
    const r = normalize([...containers, far], { lat: -33.5, lon: -70.7 });
    expect(r.truncated).toBe(true);
    expect(r.items).toHaveLength(MAX_ITEMS);
    expect(r.items[0]!.id).toBe('node/9999');
    expect(r.items.some((i) => i.id === `node/${MAX_ITEMS + 5}`)).toBe(false);
  });
});

describe('tope de bytes', () => {
  it('recorta items hasta 1 MB serializado', () => {
    const tags = Object.fromEntries(Array.from({ length: 40 }, (_, i) => [`recycling:${'m'.repeat(36)}_${i}`, 'yes']));
    const r = normalize(Array.from({ length: MAX_ITEMS }, (_, i) => node(i + 1, { ...tags, name: 'ñ'.repeat(120) })), { lat: -33.5, lon: -70.7 });
    expect(r.truncated).toBe(true);
    expect(r.items.length).toBeGreaterThan(0);
    expect(new TextEncoder().encode(JSON.stringify(r.items)).length).toBeLessThanOrEqual(MAX_ITEMS_BYTES);
  });
});

describe('D1MapStore', () => {
  const { DatabaseSync } = createRequire(import.meta.url)('node:sqlite') as typeof import('node:sqlite');

  it(`conserva sólo las ${MAX_CELLS} celdas más recientes`, async () => {
    const db = new DatabaseSync(':memory:');
    db.exec(readFileSync(new URL('../worker/migrations/0004_map_cache.sql', import.meta.url), 'utf8'));
    const statement = (sql: string, args: any[] = []) => ({
      bind: (...a: any[]) => statement(sql, a),
      first: async () => db.prepare(sql).get(...args) ?? null,
      run: async () => db.prepare(sql).run(...args),
    });
    const store = new D1MapStore({ prepare: statement, batch: async (s: { run(): Promise<unknown> }[]) => Promise.all(s.map((x) => x.run())) } as never);
    for (let i = 0; i < MAX_CELLS + 3; i++) await store.put(`c${i}`, { generatedAt: 1_800_000_000 + i, truncated: false, items: [] });
    expect(db.prepare('SELECT COUNT(*) AS n FROM map_cache').get()).toEqual({ n: MAX_CELLS });
    expect(await store.get('c2')).toBeNull();
    expect(await store.get('c3')).not.toBeNull();
  });
});

describe('GET /v1/map/points', () => {
  const Q = '?lat=-33.4489&lon=-70.6693';

  it('responde el contrato, cachea por celda y no envía coordenadas crudas', async () => {
    const { get, fetchImpl } = setup();
    const { res, body } = await get(Q, { origin: 'https://toklean.cl' });
    expect(res.status).toBe(200);
    expect(res.headers.get('access-control-allow-origin')).toBe('https://toklean.cl');
    expect(body).toMatchObject({ cell: { lat: -33.5, lon: -70.7 }, generatedAt: new Date(1_800_000_000_000).toISOString(), stale: false, source: 'OpenStreetMap', attribution: '© OpenStreetMap contributors (ODbL)', truncated: false });
    expect(body.items[0].id).toBe('node/1');
    await get('?lat=-33.55&lon=-70.65');
    expect(fetchImpl).toHaveBeenCalledTimes(1);
    const [url, init] = fetchImpl.mock.calls[0]!;
    expect(url).toBe('https://overpass-api.de/api/interpreter');
    expect((init.headers as Record<string, string>)['user-agent']).toBe('toklean-map/1.0 (+https://toklean.cl)');
    expect(init.redirect).toBe('manual');
    const sent = new URLSearchParams(init.body as string).get('data')!;
    expect(sent).toContain('[bbox:-33.8,-71,-33.2,-70.4]');
    expect(sent).not.toMatch(/4489|6693/);
  });

  it.each(['', '?lat=1', '?lat=&lon=1', '?lat=91&lon=0', '?lat=0&lon=181', '?lat=abc&lon=0', '?lat=Infinity&lon=0'])('400 con %s', async (q) => {
    const { get, fetchImpl } = setup();
    const { res, body } = await get(q);
    expect(res.status).toBe(400);
    expect(body.error.code).toBe('invalid_query');
    expect(fetchImpl).not.toHaveBeenCalled();
  });

  it.each([
    ['HTTP 429', async () => new Response('x', { status: 429 })],
    ['red', async () => Promise.reject(new TypeError('red'))],
    ['remark', async () => new Response(JSON.stringify({ elements: [], remark: 'runtime error: Query timed out' }))],
    ['demasiado grande', async () => new Response('x'.repeat(100), { headers: { 'content-length': String(10 ** 8) } })],
  ])('503 sin caché si Overpass falla (%s) y no reintenta enseguida', async (_n, impl) => {
    const { get, fetchImpl, clock } = setup();
    fetchImpl.mockImplementation(impl);
    const { res, body } = await get(Q);
    expect(res.status).toBe(503);
    expect(body.error.code).toBe('map_unavailable');
    await get(Q);
    expect(fetchImpl).toHaveBeenCalledTimes(1);
    clock.t += 61;
    await get(Q);
    expect(fetchImpl).toHaveBeenCalledTimes(2);
  });

  it('sirve el dato vencido si Overpass falla y lo renueva cuando vuelve', async () => {
    const { get, fetchImpl, clock } = setup();
    await get(Q);
    clock.t += TTL_SECONDS;
    fetchImpl.mockImplementation(async () => new Response('x', { status: 504 }));
    const old = await get(Q);
    expect(old.res.status).toBe(200);
    expect(old.body.stale).toBe(true);
    expect(old.body.items).toHaveLength(1);
    clock.t += 61;
    fetchImpl.mockImplementation(async () => ok([]));
    expect((await get(Q)).body).toMatchObject({ stale: false, items: [] });
  });

  it('una sola consulta concurrente por celda', async () => {
    const { get, fetchImpl } = setup();
    let release!: (r: Response) => void;
    fetchImpl.mockImplementation(() => new Promise<Response>((r) => (release = r)));
    const both = Promise.all([get(Q), get(Q)]);
    await vi.waitFor(() => expect(fetchImpl).toHaveBeenCalled());
    await new Promise((r) => setTimeout(r, 10));
    release(ok());
    expect((await both).map((r) => r.res.status)).toEqual([200, 200]);
    expect(fetchImpl).toHaveBeenCalledTimes(1);
  });

  it('limita por IP sólo las celdas sin caché', async () => {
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
    const { get, fetchImpl } = setup();
    const { res, body } = await get(`?lat=${lat}&lon=${lon}`);
    expect(res.status).toBe(422);
    expect(body.error.code).toBe('outside_region');
    expect(fetchImpl).not.toHaveBeenCalled();
  });

  it('MAP_REGIONS cambia las regiones y rechaza valores inválidos', async () => {
    const { get } = setup({ regions: parseRegions('40,-4,41,-3; -35,-59,-34,-58') });
    expect((await get('?lat=40.4&lon=-3.7')).res.status).toBe(200);
    expect((await get(Q)).res.status).toBe(422);
    expect(parseRegions('')).toEqual(parseRegions(undefined));
    for (const bad of ['1,2,3', 'a,b,c,d', '1,,2,3', '10,0,0,1', '0,0,91,1']) expect(() => parseRegions(bad)).toThrow('MAP_REGIONS');
  });

  it('entrega la consulta a waitUntil para que termine aunque el cliente se vaya', async () => {
    const { map, store } = setup();
    const jobs: Promise<unknown>[] = [];
    const api = createApi({ map, corsOrigins: [], uploadsPerHour: 1, deployment: {}, indexer: { state: {} } } as unknown as ApiDeps);
    await api(new Request(`https://api.test/v1/map/points${Q}`), { waitUntil: (job) => jobs.push(job) });
    expect(jobs).toHaveLength(1);
    await jobs[0];
    expect(await store.get(cellOf(-33.4489, -70.6693).key)).not.toBeNull();
  });

  it('sigue funcionando si la caché falla', async () => {
    const broken = { get: () => Promise.reject(new Error('no such table')), put: () => Promise.reject(new Error('no such table')) };
    const { get } = setup({ store: broken });
    expect((await get(Q)).res.status).toBe(200);
  });
});
