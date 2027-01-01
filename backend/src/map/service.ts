/**
 * Puntos de reciclaje por celda, leídos de la capa importada (D1). Una caché corta en memoria y límites por IP evitan
 * gastar la cuota de lecturas. No registra coordenadas ni celdas. Contrato en docs/API-MAPA.md.
 */
import { ApiError } from '../api/http.ts';
import { ipKey, RateLimiter } from '../auth.ts';
import { cellOf, type Cell } from './cell.ts';
import { limitItems, MAX_ITEMS } from './normalize.ts';
import { CHILE, inRegions, type Region } from './region.ts';
import type { MapItem, MapStats, MapStore } from './types.ts';

/** Datos del extracto más viejos que esto se marcan `stale` (la importación es semanal). */
export const STALE_AFTER_SECONDS = 45 * 24 * 3600;
export const CACHE_SECONDS = 600;
/** Celdas en memoria (cada una puede pesar hasta 1 MB). */
const MAX_CACHED = 30;
const STATS_MATERIALS = 8;
const SOURCE = 'OpenStreetMap';
const ATTRIBUTION = '© OpenStreetMap contributors (ODbL)';
/** Lecturas a la base por hora: por IP y en total (por instancia). Lo servido desde memoria no cuenta. */
const PER_IP_PER_HOUR = 20;
const GLOBAL_PER_HOUR = 200;

export interface MapServiceOptions {
  store: MapStore;
  /** Fuera de estas regiones se responde 422 (por defecto Chile). */
  regions?: Region[];
  now?: () => number;
  perIpPerHour?: number;
  globalPerHour?: number;
  log?: (message: string) => void;
}

const unavailable = () => new ApiError(503, 'map_unavailable', 'El mapa no está disponible en este momento, intenta más tarde');

interface Cached {
  at: number;
  dataDate: number;
  truncated: boolean;
  items: MapItem[];
}

export class MapService {
  private readonly cache = new Map<string, Cached>();
  private cachedStats?: { checkedAt: number; data: MapStats };
  private readonly perIp: RateLimiter;
  private readonly global: RateLimiter;
  private readonly now: () => number;

  constructor(private readonly opts: MapServiceOptions) {
    this.perIp = new RateLimiter(opts.perIpPerHour ?? PER_IP_PER_HOUR);
    this.global = new RateLimiter(opts.globalPerHour ?? GLOBAL_PER_HOUR);
    this.now = opts.now ?? (() => Math.floor(Date.now() / 1000));
  }

  async points(lat: number, lon: number, ip: string | null) {
    if (!inRegions(this.opts.regions ?? CHILE, lat, lon)) throw new ApiError(422, 'outside_region', 'El mapa no cubre esta zona');
    const cell = cellOf(lat, lon);
    const t = this.now();
    const cached = this.cache.get(cell.key);
    if (cached && t - cached.at < CACHE_SECONDS) return this.body(cell, cached);
    if ((ip && !this.perIp.take(ipKey(ip), t)) || !this.global.take('*', t)) {
      if (cached) return this.body(cell, cached);
      throw new ApiError(429, 'rate_limited', 'Demasiadas solicitudes, intenta más tarde');
    }

    const found = await this.opts.store.points(cell, MAX_ITEMS + 1).catch((e: unknown) => {
      this.logReadError(e);
      return null;
    });
    if (!found) {
      if (cached) return this.body(cell, cached);
      throw unavailable();
    }
    const entry: Cached = { at: t, dataDate: found.dataDate, ...limitItems(found.items) };
    this.cache.delete(cell.key);
    this.cache.set(cell.key, entry);
    if (this.cache.size > MAX_CACHED) this.cache.delete(this.cache.keys().next().value!);
    return this.body(cell, entry);
  }

  /**
   * Métricas del lote vigente. Se calculan una vez por lote (y por instancia); cada `CACHE_SECONDS` sólo se lee qué
   * lote está vigente.
   */
  async stats() {
    const t = this.now();
    let cached = this.cachedStats;
    if (!cached || t - cached.checkedAt >= CACHE_SECONDS) {
      try {
        const same = cached && (await this.opts.store.batch()) === cached.data.batch;
        const data = same ? cached!.data : await this.opts.store.stats(STATS_MATERIALS);
        cached = this.cachedStats = data ? { checkedAt: t, data } : undefined;
      } catch (e) {
        // Con una copia en memoria se sigue sirviendo.
        this.logReadError(e);
      }
    }
    if (!cached) throw unavailable();
    const { byCategory: c, materials, dataDate } = cached.data;
    const byCategory = {
      punto_limpio: c.punto_limpio ?? 0,
      contenedor: c.contenedor ?? 0,
      acopio: c.acopio ?? 0,
      industria: c.industria ?? 0,
      otro: c.otro ?? 0,
    };
    return {
      total: Object.values(byCategory).reduce((a, b) => a + b, 0),
      byCategory,
      materials,
      dataDate: new Date(dataDate * 1000).toISOString(),
      source: SOURCE,
      attribution: ATTRIBUTION,
    };
  }

  private logReadError(e: unknown): void {
    this.opts.log?.(`mapa: falló la lectura (${e instanceof Error ? `${e.name}: ${e.message.slice(0, 80)}` : 'error'})`);
  }

  private body(cell: Cell, data: Cached) {
    return {
      cell: { lat: cell.lat, lon: cell.lon },
      generatedAt: new Date(data.dataDate * 1000).toISOString(),
      stale: this.now() - data.dataDate > STALE_AFTER_SECONDS,
      source: SOURCE,
      attribution: ATTRIBUTION,
      truncated: data.truncated,
      items: data.items,
    };
  }
}
