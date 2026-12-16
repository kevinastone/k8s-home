-- +goose NO TRANSACTION
-- +goose Up
-- Recreate telegraf_5m with daily partitions so the 3-day hot-to-cold TTL
-- moves completed days to S3 instead of pinning the entire current month on
-- local disk until 3 days into the next month.
CREATE TABLE IF NOT EXISTS metrics.telegraf_5m_daily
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
PARTITION BY toYYYYMMDD(timestamp)
ORDER BY (name, metric_type, host, tags_sorted, timestamp)
TTL timestamp + INTERVAL 3 DAY TO VOLUME 'cold',
    timestamp + INTERVAL 365 DAY DELETE
SETTINGS storage_policy = 'hot_to_cold';

RENAME TABLE
    metrics.telegraf_5m TO metrics.telegraf_5m_monthly,
    metrics.telegraf_5m_daily TO metrics.telegraf_5m;

INSERT INTO metrics.telegraf_5m
SELECT *
FROM metrics.telegraf_5m_monthly
SETTINGS max_partitions_per_insert_block = 400, max_insert_threads = 1;

DROP TABLE IF EXISTS metrics.telegraf_5m_monthly;

-- +goose Down
CREATE TABLE IF NOT EXISTS metrics.telegraf_5m_monthly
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

RENAME TABLE
    metrics.telegraf_5m TO metrics.telegraf_5m_daily,
    metrics.telegraf_5m_monthly TO metrics.telegraf_5m;

INSERT INTO metrics.telegraf_5m
SELECT *
FROM metrics.telegraf_5m_daily
SETTINGS max_partitions_per_insert_block = 400, max_insert_threads = 1;

DROP TABLE IF EXISTS metrics.telegraf_5m_daily;
