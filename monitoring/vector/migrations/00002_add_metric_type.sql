-- +goose NO TRANSACTION
-- +goose Up
ALTER TABLE metrics.telegraf
ADD COLUMN IF NOT EXISTS metric_type LowCardinality(String) DEFAULT 'gauge' AFTER name;

ALTER TABLE metrics.telegraf
UPDATE metric_type = 'counter'
WHERE endsWith(name, '_total')
SETTINGS mutations_sync = 1;

-- +goose Down
ALTER TABLE metrics.telegraf
DROP COLUMN IF EXISTS metric_type;
