/** Mapa de reciclaje (contrato en docs/API-MAPA.md). Los datos son de OpenStreetMap (ODbL). */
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

export interface MapData {
  /** Segundos unix de la consulta a Overpass. */
  generatedAt: number;
  truncated: boolean;
  items: MapItem[];
}

/** Caché por celda. La clave es la celda (nunca las coordenadas del usuario). */
export interface MapStore {
  get(cell: string): Promise<MapData | null>;
  put(cell: string, data: MapData): Promise<void>;
}

export class MemoryMapStore implements MapStore {
  private readonly cells = new Map<string, MapData>();
  async get(cell: string) {
    return this.cells.get(cell) ?? null;
  }
  async put(cell: string, data: MapData) {
    this.cells.set(cell, data);
    // Tope para que un barrido de coordenadas no agote la memoria.
    if (this.cells.size > 200) this.cells.delete(this.cells.keys().next().value!);
  }
}
