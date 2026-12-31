-- Puntos del mapa de reciclaje importados por lotes (scripts/import-osm.ts, ver docs/API-MAPA.md). Se puede volver a
-- generar desde el extracto. `source` permite añadir otras fuentes; `map_sources.batch` dice qué lote se sirve, así
-- que una importación a medias nunca se ve. No guarda datos de usuarios.
CREATE TABLE IF NOT EXISTS map_points (
  source TEXT NOT NULL,
  batch TEXT NOT NULL,
  id TEXT NOT NULL,
  category TEXT NOT NULL,
  lat REAL NOT NULL,
  lon REAL NOT NULL,
  data TEXT NOT NULL,
  PRIMARY KEY (source, batch, id)
);
CREATE INDEX IF NOT EXISTS map_points_lat_lon ON map_points (lat, lon);
CREATE TABLE IF NOT EXISTS map_sources (
  source TEXT PRIMARY KEY,
  batch TEXT NOT NULL,
  data_date INTEGER NOT NULL
);
