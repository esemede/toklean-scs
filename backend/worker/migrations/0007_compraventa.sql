-- Compraventa de usados y P2P (openspec/changes/compraventa-p2p-tkln). Sólo tablas nuevas: lo anterior no cambia.
-- Índices reconstruibles desde la cadena, separados por `scope` (contrato) para no mezclar ids con la V1.
CREATE TABLE IF NOT EXISTS indexed_rows (
  scope TEXT NOT NULL,
  tbl TEXT NOT NULL,
  key TEXT NOT NULL,
  json TEXT NOT NULL,
  PRIMARY KEY (scope, tbl, key)
);

-- NO reconstruible desde la cadena: moderación.
CREATE TABLE IF NOT EXISTS moderation_reports (
  chain_id INTEGER NOT NULL,
  contract TEXT NOT NULL,
  listing_id INTEGER NOT NULL,
  -- Huella de la wallet: una denuncia por publicación, también después de anonimizar.
  reporter_hash TEXT NOT NULL,
  reporter TEXT NOT NULL,
  category TEXT NOT NULL,
  text TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (chain_id, contract, listing_id, reporter_hash)
);
CREATE TABLE IF NOT EXISTS moderation_decisions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  chain_id INTEGER NOT NULL,
  contract TEXT NOT NULL,
  listing_id INTEGER NOT NULL,
  kind TEXT NOT NULL,
  appeal_of INTEGER,
  action TEXT NOT NULL,
  category TEXT NOT NULL,
  reason TEXT NOT NULL,
  moderator TEXT NOT NULL,
  metadata_hash TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS moderation_appeals (
  chain_id INTEGER NOT NULL,
  contract TEXT NOT NULL,
  decision_id INTEGER NOT NULL,
  listing_id INTEGER NOT NULL,
  author TEXT NOT NULL,
  text TEXT NOT NULL,
  resolved INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (chain_id, contract, decision_id)
);

-- Canal privado: `ct` va cifrado con AES-GCM (TRADE_DATA_KEY). Se borra según la retención (interfaz.md).
CREATE TABLE IF NOT EXISTS channel_records (
  chain_id INTEGER NOT NULL,
  contract TEXT NOT NULL,
  context TEXT NOT NULL,
  ref INTEGER NOT NULL,
  type TEXT NOT NULL,
  author TEXT NOT NULL,
  slot INTEGER NOT NULL,
  commitment TEXT NOT NULL,
  meta TEXT NOT NULL,
  iv TEXT NOT NULL,
  ct TEXT NOT NULL,
  key_id TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  expires_at INTEGER,
  checked_at INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (chain_id, contract, context, ref, type, author, slot, commitment)
);
CREATE INDEX IF NOT EXISTS channel_records_expiry ON channel_records (expires_at);
CREATE TABLE IF NOT EXISTS channel_operations (
  chain_id INTEGER NOT NULL,
  contract TEXT NOT NULL,
  operation_number TEXT NOT NULL,
  trade_id INTEGER NOT NULL,
  PRIMARY KEY (chain_id, contract, operation_number)
);
CREATE TABLE IF NOT EXISTS channel_access (
  chain_id INTEGER NOT NULL,
  contract TEXT NOT NULL,
  context TEXT NOT NULL,
  ref INTEGER NOT NULL,
  account TEXT NOT NULL,
  at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS channel_access_ref ON channel_access (chain_id, contract, context, ref);
