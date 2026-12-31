/** Elementos de Overpass -> `MapItem`. Todo texto viene de terceros: se sanea y se acota. */
import type { MapCategory, MapItem } from './types.ts';

export const MAX_ITEMS = 500;
/** Tope del JSON de `items` en bytes UTF-8 (la fila de D1 admite 2 MB). */
export const MAX_ITEMS_BYTES = 1_000_000;
const MAX_MATERIALS = 40;

export interface OverpassElement {
  type?: unknown;
  id?: unknown;
  lat?: unknown;
  lon?: unknown;
  center?: { lat?: unknown; lon?: unknown };
  tags?: Record<string, unknown>;
}

/** Controles, caracteres de formato (bidi, ancho cero) y rellenos invisibles. */
const INVISIBLE = /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}\p{Cs}\u115F\u1160\u3164\uFFA0]/gu;

export function cleanText(v: unknown, max: number): string | null {
  if (typeof v !== 'string') return null;
  const text = v
    .slice(0, max * 4)
    .replace(/<[^<>]*>/g, ' ')
    .replace(/[<>]/g, ' ')
    .replace(INVISIBLE, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  return [...text].slice(0, max).join('').trim() || null;
}

function website(v: unknown): string | null {
  if (typeof v !== 'string' || v.length > 300) return null;
  try {
    const u = new URL(v.trim());
    if ((u.protocol !== 'http:' && u.protocol !== 'https:') || u.username || u.password) return null;
    return u.href.length > 300 ? null : u.href;
  } catch {
    return null;
  }
}

function phone(v: unknown): string | null {
  const text = cleanText(v, 60);
  return text && /^[0-9+()\-./ ;,]+$/.test(text) ? text : null;
}

export function categoryOf(t: Record<string, unknown>): MapCategory {
  if (t.amenity === 'recycling') {
    if (t.recycling_type === 'centre') return 'punto_limpio';
    if (t.recycling_type === 'container') return 'contenedor';
  }
  if (t.shop === 'scrap_yard' || t.industrial === 'scrap_yard' || t.amenity === 'waste_transfer_station') return 'acopio';
  const recycles = (v: unknown) => typeof v === 'string' && v.includes('recycl');
  if (t.industrial === 'recycling' || recycles(t.craft) || recycles(t.man_made)) return 'industria';
  return 'otro';
}

function address(t: Record<string, unknown>): string | null {
  const full = cleanText(t['addr:full'], 200);
  if (full) return full;
  const street = [cleanText(t['addr:street'], 100), cleanText(t['addr:housenumber'], 20)].filter(Boolean).join(' ');
  const city = cleanText(t['addr:city'], 60) ?? cleanText(t['addr:suburb'], 60);
  return cleanText([street, city].filter(Boolean).join(', '), 200);
}

const coordinate = (v: unknown, max: number): v is number => typeof v === 'number' && Number.isFinite(v) && Math.abs(v) <= max;

export function toItem(e: OverpassElement): MapItem | null {
  const { type, id, tags } = e;
  if ((type !== 'node' && type !== 'way' && type !== 'relation') || !Number.isSafeInteger(id) || (id as number) <= 0) return null;
  if (!tags || typeof tags !== 'object') return null;
  const lat = e.lat ?? e.center?.lat;
  const lon = e.lon ?? e.center?.lon;
  if (!coordinate(lat, 90) || !coordinate(lon, 180)) return null;
  const materials = Object.entries(tags)
    .filter(([k, v]) => v === 'yes' && /^recycling:[a-z0-9_:-]{1,40}$/.test(k))
    .map(([k]) => k.slice('recycling:'.length))
    .sort()
    .slice(0, MAX_MATERIALS);
  return {
    id: `${type}/${id}`,
    category: categoryOf(tags),
    name: cleanText(tags.name, 120),
    lat,
    lon,
    materials,
    address: address(tags),
    openingHours: cleanText(tags.opening_hours, 200),
    operator: cleanText(tags.operator, 120),
    website: website(tags.website ?? tags['contact:website']),
    phone: phone(tags.phone ?? tags['contact:phone']),
    osmUrl: `https://www.openstreetmap.org/${type}/${id}`,
  };
}

/**
 * Normaliza y aplica el tope. Al recortar se conservan primero los que no son contenedores (son pocos y los más
 * informativos) y, dentro de cada grupo, los más cercanos al centro de la celda.
 */
export function normalize(elements: OverpassElement[], center: { lat: number; lon: number }): { items: MapItem[]; truncated: boolean } {
  const unique = new Map<string, MapItem>();
  for (const e of elements) {
    const item = e && typeof e === 'object' ? toItem(e) : null;
    if (item) unique.set(item.id, item);
  }
  const k = Math.cos((center.lat * Math.PI) / 180);
  const distance = (i: MapItem) => (i.lat - center.lat) ** 2 + ((i.lon - center.lon) * k) ** 2;
  const rank = (i: MapItem) => (i.category === 'contenedor' ? 1 : 0);
  const items = [...unique.values()].sort((a, b) => rank(a) - rank(b) || distance(a) - distance(b));
  const encoder = new TextEncoder();
  let bytes = 2; // corchetes
  let count = 0;
  for (const item of items.slice(0, MAX_ITEMS)) {
    bytes += encoder.encode(JSON.stringify(item)).length + 1; // más la coma
    if (bytes > MAX_ITEMS_BYTES) break;
    count++;
  }
  return { items: items.slice(0, count), truncated: count < items.length };
}
