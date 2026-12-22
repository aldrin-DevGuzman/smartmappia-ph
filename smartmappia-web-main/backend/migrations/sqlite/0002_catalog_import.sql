CREATE TABLE IF NOT EXISTS catalog_import_entries (
  source_key TEXT PRIMARY KEY,
  merchant_id TEXT NOT NULL REFERENCES merchants(id) ON DELETE CASCADE,
  record_id TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('food','shop')),
  status TEXT NOT NULL CHECK (status IN ('published','draft')),
  name TEXT NOT NULL,
  category TEXT,
  image_url TEXT,
  review TEXT NOT NULL DEFAULT '[]',
  provenance TEXT NOT NULL DEFAULT '[]',
  source_payload TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX IF NOT EXISTS catalog_import_entries_merchant ON catalog_import_entries(merchant_id, status);
