-- Lote anterior de cada fuente del mapa, para poder volver atrás (docs/API-MAPA.md, "Volver al lote anterior").
ALTER TABLE map_sources ADD COLUMN previous_batch TEXT;
ALTER TABLE map_sources ADD COLUMN previous_data_date INTEGER;
