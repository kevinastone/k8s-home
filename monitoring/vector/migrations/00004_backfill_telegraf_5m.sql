-- +goose NO TRANSACTION
-- +goose Up
INSERT INTO metrics.telegraf_5m
SELECT
    toStartOfFiveMinutes(timestamp) AS timestamp,
    host,
    name,
    metric_type,
    arraySort(CAST(tags, 'Array(Tuple(LowCardinality(String), String))')) AS tags_sorted,
    avgState(value) AS value_avg,
    min(value) AS value_min,
    max(value) AS value_max,
    argMaxState(value, timestamp) AS value_last
FROM metrics.telegraf_raw
WHERE timestamp < (
    SELECT coalesce(minOrNull(timestamp), toStartOfFiveMinutes(now()))
    FROM metrics.telegraf_5m
)
GROUP BY timestamp, host, name, metric_type, tags_sorted;

-- +goose Down
-- No-op: telegraf_5m is dropped in 00003_create_telegraf_rollup.sql.
