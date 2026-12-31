/** Regiones que sirve el mapa: cuadros `[sur, oeste, norte, este]` con bordes incluidos. */
export type Region = [number, number, number, number];

/** Chile continental (aprox.; incluye franjas de países vecinos) y sus islas. */
export const CHILE: Region[] = [
  [-56, -76, -17.4, -66], // continente
  [-27.3, -109.6, -27, -109.2], // Isla de Pascua
  [-26.6, -105.5, -26.3, -105.2], // Salas y Gómez
  [-26.4, -80.2, -26.2, -79.8], // Desventuradas
  [-33.9, -81, -33.5, -78.7], // Juan Fernández
  [-56.6, -68.8, -56.4, -68.6], // Diego Ramírez
];

/** `MAP_REGIONS`: cuadros `sur,oeste,norte,este` separados por `;`. Sin definir o vacía: Chile. */
export function parseRegions(value: string | undefined): Region[] {
  const parts = (value ?? '').split(';').map((s) => s.trim()).filter(Boolean);
  if (parts.length === 0) return CHILE;
  return parts.map((part) => {
    const n = part.split(',').map((x) => (x.trim() ? Number(x) : NaN));
    const [s, w, nn, e] = n as Region;
    if (n.length !== 4 || !n.every(Number.isFinite) || s < -90 || nn > 90 || w < -180 || e > 180 || s >= nn || w >= e) {
      throw new Error(`MAP_REGIONS: cuadro inválido "${part}" (sur,oeste,norte,este)`);
    }
    return [s, w, nn, e];
  });
}

export const inRegions = (regions: Region[], lat: number, lon: number) => regions.some(([s, w, n, e]) => lat >= s && lat <= n && lon >= w && lon <= e);
