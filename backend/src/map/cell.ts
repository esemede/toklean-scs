/** Rejilla de 0,2°: las coordenadas del usuario se reducen a su celda antes de cualquier otra cosa. */
const CELLS_PER_DEGREE = 5; // 1 / 0,2 (entero: evita errores de coma flotante)
const MARGIN = 1; // celdas de margen a cada lado (±0,2°)

export interface Cell {
  key: string;
  /** Centro de la celda. */
  lat: number;
  lon: number;
  /** sur, oeste, norte, este: la celda más 0,2° alrededor (recortado en los polos y el antimeridiano). */
  bbox: [number, number, number, number];
}

export function cellOf(lat: number, lon: number): Cell {
  // lat=90 y lon=180 pertenecen a la última celda.
  const i = Math.min(Math.floor(lat * CELLS_PER_DEGREE), 90 * CELLS_PER_DEGREE - 1);
  const j = Math.min(Math.floor(lon * CELLS_PER_DEGREE), 180 * CELLS_PER_DEGREE - 1);
  const deg = (n: number) => Math.round((n / CELLS_PER_DEGREE) * 10) / 10;
  const clamp = (v: number, max: number) => Math.max(-max, Math.min(max, v));
  return {
    key: `${i}:${j}`,
    lat: deg(i + 0.5),
    lon: deg(j + 0.5),
    bbox: [clamp(deg(i - MARGIN), 90), clamp(deg(j - MARGIN), 180), clamp(deg(i + 1 + MARGIN), 90), clamp(deg(j + 1 + MARGIN), 180)],
  };
}
