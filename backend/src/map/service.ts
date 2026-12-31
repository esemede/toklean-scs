/**
 * Puntos de reciclaje por celda: caché (TTL 7 días), una consulta a Overpass por celda a la vez y límites para no
 * abusar de un servicio público. No registra coordenadas ni celdas. Contrato en docs/API-MAPA.md.
 */
import { ApiError } from '../api/http.ts';
import { ipKey, RateLimiter } from '../auth.ts';
import { cellOf, type Cell } from './cell.ts';
import { normalize } from './normalize.ts';
import { queryOverpass, QUERY_LIMIT, type OverpassOptions } from './overpass.ts';
import { CHILE, inRegions, type Region } from './region.ts';
import type { MapData, MapStore } from './types.ts';

export const TTL_SECONDS = 7 * 24 * 3600;
/** Consultas a Overpass por hora: por IP y en total (por instancia). */
const PER_IP_PER_HOUR = 20;
const GLOBAL_PER_HOUR = 200;
/** Tras un fallo, la celda no se reintenta durante este tiempo. */
const RETRY_AFTER = 60;
/** Una consulta en curso más vieja que esto se da por perdida (p. ej. petición de origen cancelada en Workers). */
const INFLIGHT_MAX_MS = 30_000;

export interface MapServiceOptions extends OverpassOptions {
  store: MapStore;
  /** Fuera de estas regiones se responde 422 (por defecto Chile). */
  regions?: Region[];
  now?: () => number;
  perIpPerHour?: number;
  globalPerHour?: number;
  log?: (message: string) => void;
}

export class MapService {
  private readonly inflight = new Map<string, { started: number; job: Promise<MapData | null> }>();
  private readonly failedAt = new Map<string, number>();
  private readonly perIp: RateLimiter;
  private readonly global: RateLimiter;
  private readonly now: () => number;

  constructor(private readonly opts: MapServiceOptions) {
    this.perIp = new RateLimiter(opts.perIpPerHour ?? PER_IP_PER_HOUR);
    this.global = new RateLimiter(opts.globalPerHour ?? GLOBAL_PER_HOUR);
    this.now = opts.now ?? (() => Math.floor(Date.now() / 1000));
  }

  /** `waitUntil` (Workers) deja terminar y cachear la consulta aunque el cliente se desconecte. */
  async points(lat: number, lon: number, ip: string | null, waitUntil?: (job: Promise<unknown>) => void) {
    if (!inRegions(this.opts.regions ?? CHILE, lat, lon)) throw new ApiError(422, 'outside_region', 'El mapa no cubre esta zona');
    const cell = cellOf(lat, lon);
    // Sin D1 (o sin la migración) la función sigue: sólo se pierde la caché.
    const cached = await this.opts.store.get(cell.key).catch(() => null);
    if (cached && this.now() - cached.generatedAt < TTL_SECONDS) return this.body(cell, cached, false);

    const fetched = await this.refresh(cell, ip, waitUntil);
    if (fetched === 'limited') {
      if (cached) return this.body(cell, cached, true);
      throw new ApiError(429, 'rate_limited', 'Demasiadas solicitudes, intenta más tarde');
    }
    if (fetched) return this.body(cell, fetched, false);
    if (cached) return this.body(cell, cached, true);
    throw new ApiError(503, 'map_unavailable', 'El mapa no está disponible en este momento, intenta más tarde');
  }

  private body(cell: Cell, data: MapData, stale: boolean) {
    return {
      cell: { lat: cell.lat, lon: cell.lon },
      generatedAt: new Date(data.generatedAt * 1000).toISOString(),
      stale,
      source: 'OpenStreetMap',
      attribution: '© OpenStreetMap contributors (ODbL)',
      truncated: data.truncated,
      items: data.items,
    };
  }

  private async refresh(cell: Cell, ip: string | null, waitUntil?: (job: Promise<unknown>) => void): Promise<MapData | null | 'limited'> {
    const running = this.inflight.get(cell.key);
    if (running && Date.now() - running.started < INFLIGHT_MAX_MS) {
      waitUntil?.(running.job);
      return this.withDeadline(running.job);
    }

    const t = this.now();
    const failed = this.failedAt.get(cell.key);
    if (failed !== undefined && t - failed < RETRY_AFTER) return null;
    if ((ip && !this.perIp.take(ipKey(ip), t)) || !this.global.take('*', t)) return 'limited';

    const job = this.fetchCell(cell).finally(() => {
      if (this.inflight.get(cell.key)?.job === job) this.inflight.delete(cell.key);
    });
    this.inflight.set(cell.key, { started: Date.now(), job });
    waitUntil?.(job);
    return job;
  }

  private async withDeadline(job: Promise<MapData | null>): Promise<MapData | null> {
    let timer!: ReturnType<typeof setTimeout>; // el ejecutor de la promesa la asigna antes del `await`
    const deadline = new Promise<null>((resolve) => (timer = setTimeout(() => resolve(null), INFLIGHT_MAX_MS)));
    try {
      return await Promise.race([job, deadline]);
    } finally {
      clearTimeout(timer);
    }
  }

  private async fetchCell(cell: Cell): Promise<MapData | null> {
    let data: MapData;
    try {
      const elements = await queryOverpass(cell.bbox, this.opts);
      const { items, truncated } = normalize(elements, cell);
      data = { generatedAt: this.now(), truncated: truncated || elements.length >= QUERY_LIMIT, items };
    } catch (e) {
      if (this.failedAt.size > 1000) this.failedAt.clear();
      this.failedAt.set(cell.key, this.now());
      this.opts.log?.(`mapa: falló la consulta a Overpass (${e instanceof Error ? `${e.name}: ${e.message.slice(0, 80)}` : 'error'})`);
      return null;
    }
    this.failedAt.delete(cell.key);
    await this.opts.store.put(cell.key, data).catch(() => this.opts.log?.('mapa: no se pudo guardar la caché'));
    return data;
  }
}
