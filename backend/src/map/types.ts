/** Mapa de reciclaje (contrato en docs/API-MAPA.md). Los datos son de OpenStreetMap (ODbL). */
import type { Cell } from './cell.ts';

export type MapCategory = 'punto_limpio' | 'contenedor' | 'acopio' | 'industria' | 'otro';

export interface MapItem {
  /** `node/123`, `way/123` o `relation/123`. */
  id: string;
  category: MapCategory;
  name: string | null;
  lat: number;
  lon: number;
  /** Claves `recycling:*` de OSM con valor `yes` (sin el prefijo). */
  materials: string[];
  address: string | null;
  openingHours: string | null;
  operator: string | null;
  website: string | null;
  phone: string | null;
  osmUrl: string;
}

export interface MapPoints {
  /** Segundos unix de los datos del extracto importado. */
  dataDate: number;
  /** Primero los que no son contenedores y, dentro de cada grupo, los más cercanos al centro de la celda. */
  items: MapItem[];
}

/** Agregados de un lote completo. */
export interface MapStats {
  batch: string;
  dataDate: number;
  byCategory: Partial<Record<MapCategory, number>>;
  /** Materiales más frecuentes, de mayor a menor. */
  materials: { key: string; count: number }[];
}

export interface MapStore {
  /** Lote vigente (lee una sola fila), o `null` si todavía no hay ninguna importación. */
  batch(): Promise<string | null>;
  /** Agregados del lote vigente (lee todos sus puntos). */
  stats(materials: number): Promise<MapStats | null>;
  /** `null` si todavía no hay ninguna importación. */
  points(cell: Cell, limit: number): Promise<MapPoints | null>;
}
