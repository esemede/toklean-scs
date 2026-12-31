/** Cliente de Overpass API: consulta fija, tiempo máximo, tope de tamaño y sin datos personales. */
import { concatBytes } from '../bytes.ts';
import type { Cell } from './cell.ts';
import type { OverpassElement } from './normalize.ts';

export const DEFAULT_OVERPASS_URL = 'https://overpass-api.de/api/interpreter';
export const USER_AGENT = 'toklean-map/1.0 (+https://toklean.cl)';
/** Elementos que se piden a Overpass (se devuelven como mucho `MAX_ITEMS`). */
export const QUERY_LIMIT = 1000;
const QUERY_TIMEOUT_S = 20;
const FETCH_TIMEOUT_MS = 25_000;
const MAX_RESPONSE_BYTES = 4 * 1024 * 1024;

export function buildQuery([s, w, n, e]: Cell['bbox']): string {
  return `[out:json][timeout:${QUERY_TIMEOUT_S}][maxsize:33554432][bbox:${s},${w},${n},${e}];
(
  nwr["amenity"="recycling"];
  nwr["amenity"="waste_transfer_station"];
  nwr["shop"="scrap_yard"];
  nwr["industrial"~"^(recycling|scrap_yard)$"];
  nwr["craft"~"recycl"];
  nwr["man_made"~"recycl"];
);
out center ${QUERY_LIMIT};`;
}

export interface OverpassOptions {
  url?: string;
  fetchImpl?: (url: string, init: RequestInit) => Promise<Response>;
  timeoutMs?: number;
  maxBytes?: number;
}

export async function queryOverpass(bbox: Cell['bbox'], opts: OverpassOptions = {}): Promise<OverpassElement[]> {
  const { url = DEFAULT_OVERPASS_URL, fetchImpl = (u, init) => fetch(u, init), timeoutMs = FETCH_TIMEOUT_MS, maxBytes = MAX_RESPONSE_BYTES } = opts;
  const res = await fetchImpl(url, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded', accept: 'application/json', 'user-agent': USER_AGENT },
    body: new URLSearchParams({ data: buildQuery(bbox) }).toString(),
    signal: AbortSignal.timeout(timeoutMs),
    redirect: 'manual',
  });
  if (res.status !== 200 || !res.body) throw new Error(`Overpass HTTP ${res.status}`);
  if (Number(res.headers.get('content-length') ?? 0) > maxBytes) throw new Error('respuesta de Overpass demasiado grande');
  const reader = res.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > maxBytes) {
      await reader.cancel();
      throw new Error('respuesta de Overpass demasiado grande');
    }
    chunks.push(value);
  }
  const data = JSON.parse(new TextDecoder().decode(concatBytes(chunks))) as { elements?: unknown; remark?: unknown };
  // Overpass responde 200 con `remark` cuando la consulta se corta: el resultado está incompleto y no se cachea.
  if (typeof data.remark === 'string' && /error|timed out/i.test(data.remark)) throw new Error('Overpass cortó la consulta');
  if (!Array.isArray(data.elements)) throw new Error('respuesta de Overpass sin elementos');
  return data.elements as OverpassElement[];
}
