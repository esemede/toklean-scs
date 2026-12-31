-- Caché del mapa de reciclaje por celda de 0,2° (ver docs/API-MAPA.md). Se puede borrar: se vuelve a llenar desde
-- OpenStreetMap. No guarda coordenadas de usuarios.
CREATE TABLE IF NOT EXISTS map_cache (
  cell TEXT PRIMARY KEY,
  generated_at INTEGER NOT NULL,
  data TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS map_cache_generated ON map_cache (generated_at);
