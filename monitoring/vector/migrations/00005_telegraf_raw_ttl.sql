-- +goose NO TRANSACTION
-- +goose Up
ALTER TABLE metrics.telegraf_raw
MODIFY TTL
    toDateTime(timestamp) + INTERVAL 3 DAY TO VOLUME 'cold',
    toDateTime(timestamp) + INTERVAL 16 DAY DELETE;

-- +goose Down
ALTER TABLE metrics.telegraf_raw
MODIFY TTL toDateTime(timestamp) + INTERVAL 3 DAY TO VOLUME 'cold';
