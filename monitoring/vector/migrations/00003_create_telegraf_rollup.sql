-- +goose NO TRANSACTION
-- +goose Up
RENAME TABLE metrics.telegraf TO metrics.telegraf_raw;

ALTER TABLE metrics.telegraf_raw
MODIFY COLUMN timestamp DateTime64(3, 'UTC') CODEC(DoubleDelta, ZSTD(1)),
MODIFY COLUMN value Float64 CODEC(Gorilla, ZSTD(1));

CREATE TABLE IF NOT EXISTS metrics.telegraf_5m
(
    timestamp DateTime('UTC') CODEC(DoubleDelta, ZSTD(1)),
    host LowCardinality(String),
    name LowCardinality(String),
    metric_type LowCardinality(String),
    tags_sorted Array(Tuple(LowCardinality(String), String)),
    value_avg AggregateFunction(avg, Float64),
    value_min SimpleAggregateFunction(min, Float64) CODEC(Gorilla, ZSTD(1)),
    value_max SimpleAggregateFunction(max, Float64) CODEC(Gorilla, ZSTD(1)),
    value_last AggregateFunction(argMax, Float64, DateTime64(3, 'UTC'))
)
ENGINE = AggregatingMergeTree
PARTITION BY toYYYYMM(timestamp)
ORDER BY (name, metric_type, host, tags_sorted, timestamp)
TTL timestamp + INTERVAL 3 DAY TO VOLUME 'cold',
    timestamp + INTERVAL 365 DAY DELETE
SETTINGS storage_policy = 'hot_to_cold';

CREATE MATERIALIZED VIEW IF NOT EXISTS metrics.telegraf_5m_mv
TO metrics.telegraf_5m
AS SELECT
    toStartOfFiveMinutes(r.timestamp) AS timestamp,
    r.host AS host,
    r.name AS name,
    r.metric_type AS metric_type,
    arraySort(CAST(r.tags, 'Array(Tuple(LowCardinality(String), String))')) AS tags_sorted,
    avgState(r.value) AS value_avg,
    min(r.value) AS value_min,
    max(r.value) AS value_max,
    argMaxState(r.value, r.timestamp) AS value_last
FROM metrics.telegraf_raw AS r
GROUP BY timestamp, host, name, metric_type, tags_sorted;

CREATE VIEW IF NOT EXISTS metrics.telegraf AS
SELECT
    timestamp,
    host,
    name,
    metric_type,
    value,
    tags
FROM metrics.telegraf_raw
WHERE timestamp >= now() - INTERVAL 14 DAY
UNION ALL
SELECT
    toDateTime64(timestamp, 3, 'UTC') AS timestamp,
    host,
    name,
    metric_type,
    if(metric_type = 'counter', argMaxMerge(value_last), avgMerge(value_avg)) AS value,
    CAST(tags_sorted, 'Map(LowCardinality(String), String)') AS tags
FROM metrics.telegraf_5m
WHERE timestamp < now() - INTERVAL 14 DAY
GROUP BY timestamp, host, name, metric_type, tags_sorted;

-- +goose Down
DROP VIEW IF EXISTS metrics.telegraf;
DROP VIEW IF EXISTS metrics.telegraf_5m_mv;
DROP TABLE IF EXISTS metrics.telegraf_5m;
RENAME TABLE metrics.telegraf_raw TO metrics.telegraf;
