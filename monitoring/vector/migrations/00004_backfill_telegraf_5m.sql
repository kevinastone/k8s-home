-- +goose NO TRANSACTION
-- +goose Up
-- Backfill newest-to-oldest in 7-day slices so each pass stays well under
-- ClickHouse's memory ceiling and remains idempotent if retried.
INSERT INTO metrics.telegraf_5m
SELECT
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
WHERE r.timestamp >= toStartOfDay(now()) - INTERVAL 7 DAY
  AND r.timestamp < (
      SELECT coalesce(minOrNull(timestamp), toStartOfFiveMinutes(now()))
      FROM metrics.telegraf_5m
  )
GROUP BY timestamp, host, name, metric_type, tags_sorted;

INSERT INTO metrics.telegraf_5m
SELECT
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
WHERE r.timestamp >= toStartOfDay(now()) - INTERVAL 14 DAY
  AND r.timestamp < (
      SELECT coalesce(minOrNull(timestamp), toStartOfFiveMinutes(now()))
      FROM metrics.telegraf_5m
  )
GROUP BY timestamp, host, name, metric_type, tags_sorted;

INSERT INTO metrics.telegraf_5m
SELECT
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
WHERE r.timestamp >= toStartOfDay(now()) - INTERVAL 21 DAY
  AND r.timestamp < (
      SELECT coalesce(minOrNull(timestamp), toStartOfFiveMinutes(now()))
      FROM metrics.telegraf_5m
  )
GROUP BY timestamp, host, name, metric_type, tags_sorted;

INSERT INTO metrics.telegraf_5m
SELECT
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
WHERE r.timestamp >= toStartOfDay(now()) - INTERVAL 28 DAY
  AND r.timestamp < (
      SELECT coalesce(minOrNull(timestamp), toStartOfFiveMinutes(now()))
      FROM metrics.telegraf_5m
  )
GROUP BY timestamp, host, name, metric_type, tags_sorted;

INSERT INTO metrics.telegraf_5m
SELECT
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
WHERE r.timestamp >= toStartOfDay(now()) - INTERVAL 35 DAY
  AND r.timestamp < (
      SELECT coalesce(minOrNull(timestamp), toStartOfFiveMinutes(now()))
      FROM metrics.telegraf_5m
  )
GROUP BY timestamp, host, name, metric_type, tags_sorted;

INSERT INTO metrics.telegraf_5m
SELECT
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
WHERE r.timestamp >= toStartOfDay(now()) - INTERVAL 42 DAY
  AND r.timestamp < (
      SELECT coalesce(minOrNull(timestamp), toStartOfFiveMinutes(now()))
      FROM metrics.telegraf_5m
  )
GROUP BY timestamp, host, name, metric_type, tags_sorted;

INSERT INTO metrics.telegraf_5m
SELECT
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
WHERE r.timestamp >= toStartOfDay(now()) - INTERVAL 49 DAY
  AND r.timestamp < (
      SELECT coalesce(minOrNull(timestamp), toStartOfFiveMinutes(now()))
      FROM metrics.telegraf_5m
  )
GROUP BY timestamp, host, name, metric_type, tags_sorted;

INSERT INTO metrics.telegraf_5m
SELECT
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
WHERE r.timestamp >= toStartOfDay(now()) - INTERVAL 56 DAY
  AND r.timestamp < (
      SELECT coalesce(minOrNull(timestamp), toStartOfFiveMinutes(now()))
      FROM metrics.telegraf_5m
  )
GROUP BY timestamp, host, name, metric_type, tags_sorted;

INSERT INTO metrics.telegraf_5m
SELECT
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
WHERE r.timestamp < (
    SELECT coalesce(minOrNull(timestamp), toStartOfFiveMinutes(now()))
    FROM metrics.telegraf_5m
)
GROUP BY timestamp, host, name, metric_type, tags_sorted;

-- +goose Down
-- No-op: telegraf_5m is dropped in 00003_create_telegraf_rollup.sql.
