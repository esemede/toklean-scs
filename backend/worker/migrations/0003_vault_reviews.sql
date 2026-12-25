-- Bóveda del QR, nonces de firma y revisiones de declaraciones (ver docs/API-VAULT-REVIEWS.md). A diferencia del índice,
-- NO se reconstruye desde la cadena: no borrar ni recrear esta base sin respaldo.
-- `ct` es la llave del QR cifrada con AES-GCM (VAULT_KEY). La PK garantiza que una unidad tiene un solo pedido.
-- `contract` (ProductNFT aquí, Catalog en reviews, en minúsculas) evita mezclar ids tras un redespliegue.
CREATE TABLE IF NOT EXISTS vault_units (
  chain_id INTEGER NOT NULL,
  contract TEXT NOT NULL,
  edition_id INTEGER NOT NULL,
  unit INTEGER NOT NULL,
  key_address TEXT NOT NULL,
  iv TEXT NOT NULL,
  ct TEXT NOT NULL,
  -- Huella de la VAULT_KEY usada (permite rotarla).
  key_id TEXT NOT NULL,
  order_id INTEGER,
  dead INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (chain_id, contract, edition_id, unit)
);
CREATE INDEX IF NOT EXISTS vault_units_order ON vault_units (chain_id, contract, order_id);

CREATE TABLE IF NOT EXISTS auth_nonces (id TEXT PRIMARY KEY, expires INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS auth_nonces_expires ON auth_nonces (expires);

-- Historial de revisiones: vale la última por publicación.
CREATE TABLE IF NOT EXISTS reviews (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  chain_id INTEGER NOT NULL,
  contract TEXT NOT NULL,
  listing_id INTEGER NOT NULL,
  decision TEXT NOT NULL,
  note TEXT NOT NULL,
  reviewer TEXT NOT NULL,
  metadata_hash TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS reviews_listing ON reviews (chain_id, contract, listing_id);
