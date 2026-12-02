package monitoring

import (
	"list"
	"k8s-home.internal/cue/grafana"
)

let _clickhouseDS = {type: "grafana-clickhouse-datasource", uid: "clickhouse"}

// Reusable Room Card: Stat panel with sparklines + temperature trend graph
#RoomPanels: R={
	room:      string
	entity_id: string

	let _envSql = """
		FROM metrics.zigbee2mqtt
		|> WHERE $__timeFilter(timestamp)
		     AND entity_id = '\(R.entity_id)'
		     AND name IN ('temperature', 'humidity', 'pressure')
		|> AGGREGATE
		     avgIf(value, name = 'temperature') * 9 / 5 + 32 AS Temperature,
		     avgIf(value, name = 'humidity') AS Humidity,
		     avgIf(value, name = 'pressure') * 0.02952998 AS Pressure
		   GROUP BY toStartOfInterval(timestamp, INTERVAL $__interval_s SECOND) AS time
		|> ORDER BY time
		"""
	let _tempHistorySql = """
		FROM metrics.zigbee2mqtt
		|> WHERE $__timeFilter(timestamp)
		     AND entity_id = '\(R.entity_id)'
		     AND name = 'temperature'
		|> AGGREGATE avg(value) * 9 / 5 + 32 AS "\(R.room)"
		   GROUP BY toStartOfInterval(timestamp, INTERVAL $__interval_s SECOND) AS time
		|> ORDER BY time
		"""

	// 1. Environment Stats Panel (Temp, Humidity, Pressure)
	statPanel: grafana.#StatPanel & {
		title:      R.room
		datasource: _clickhouseDS
		gridPos: w: 8
		options: {
			orientation: "horizontal"
			textMode:    "value_and_name"
			graphMode:   "area"
			colorMode:   "none"
		}
		fieldConfig: {
			defaults: {
				fieldMinMax: true
			}
			overrides: [
				{
					matcher:    {id: "byName", options: "Temperature"}
					properties: [{id: "unit", value: "fahrenheit"}]
				},
				{
					matcher:    {id: "byName", options: "Humidity"}
					properties: [{id: "unit", value: "percent"}]
				},
				{
					matcher:    {id: "byName", options: "Pressure"}
					properties: [{id: "unit", value: "inHg"}]
				},
			]
		}
		targets: [
			grafana.#ClickHouseTarget & {rawSql: _envSql},
		]
	}

	// 2. Temperature History Graph (matching Lovelace card footer)
	graphPanel: grafana.#TimeSeriesPanel & {
		title:      "\(R.room) Temperature History"
		datasource: _clickhouseDS
		gridPos: w: 16
		fieldConfig: defaults: {
			unit: "fahrenheit"
			custom: {
				spanNulls:   true
				fillOpacity: 10
			}
		}
		targets: [
			grafana.#ClickHouseTarget & {rawSql: _tempHistorySql},
		]
	}

	out: [statPanel, graphPanel]
}

// Reusable Power Device: Stat panel with built-in area sparkline
#PowerTile: P={
	name:      string
	entity_id: string

	let _powerSql = """
		FROM metrics.zigbee2mqtt
		|> WHERE $__timeFilter(timestamp)
		     AND entity_id = '\(P.entity_id)'
		     AND name = 'power'
		|> AGGREGATE avg(value) AS "\(P.name)"
		   GROUP BY toStartOfInterval(timestamp, INTERVAL $__interval_s SECOND) AS time
		|> ORDER BY time
		"""

	out: grafana.#StatPanel & {
		datasource: _clickhouseDS
		options: {
			orientation:            "auto"
			textMode:               "value_and_name"
			wideLayout:             true
			colorMode:              "none"
			graphMode:              "area"
			justifyMode:            "auto"
			showPercentChange:      false
			percentChangeColorMode: "standard"
		}
		fieldConfig: defaults: {
			unit: "watt"
			color: mode: "palette-classic"
			thresholds: {
				mode: "absolute"
				steps: [
					{color: "green", value: null},
				]
			}
		}
		targets: [
			grafana.#ClickHouseTarget & {rawSql: _powerSql},
		]
	}
}

// Reusable Binary State Tile (e.g. appliances derived from power consumption)
#BinaryApplianceTile: T={
	name:      string
	entity_id: string
	threshold: number

	let _applianceSql = """
		FROM metrics.zigbee2mqtt
		|> WHERE $__timeFilter(timestamp)
		     AND entity_id = '\(T.entity_id)'
		     AND name = 'power'
		|> AGGREGATE toInt8(avg(value) > \(T.threshold)) AS State
		   GROUP BY toStartOfInterval(timestamp, INTERVAL $__interval_s SECOND) AS time
		|> ORDER BY time
		"""

	out: grafana.#StatPanel & {
		title:      T.name
		datasource: _clickhouseDS
		options: graphMode: "none"
		fieldConfig: defaults: mappings: [
			{
				type: "value"
				options: {
					"0": {text: "Idle", color: "text"}
					"1": {text: "Running", color: "blue"}
				}
			},
		]
		targets: [
			grafana.#ClickHouseTarget & {rawSql: _applianceSql},
		]
	}
}

// Declarative definitions of rooms and monitored devices
#Rooms: [
	{name: "Bedroom", entity_id: "bedroom_temperature"},
	{name: "Office", entity_id: "office_temperature"},
	{name: "Living Room", entity_id: "living_room_temperature"},
]

#PowerDevices: [
	{name: "Rack Power", entity_id: "rack_power"},
	{name: "Media Power", entity_id: "media_power"},
	{name: "Desk Power", entity_id: "desk_power"},
]

let washerTile = #BinaryApplianceTile & {
	name:      "Washing Machine"
	entity_id: "laundry_power"
	threshold: 10
}

// Dashboard rows layout (one row per room + Power row)
let roomRows = grafana.#LayoutRows & {
	defaultHeight: 5
	rows: [
		for r in #Rooms {
			(#RoomPanels & {room: r.name, entity_id: r.entity_id}).out
		},
	]
}

let powerRow = grafana.#LayoutRows & {
	defaultHeight: 3
	startY:        roomRows.totalHeight
	rows: [[
		for p in #PowerDevices {
			(#PowerTile & {name: p.name, entity_id: p.entity_id}).out
		},
		washerTile.out,
	]]
}

// Final Dashboard Output
out: grafana.#Dashboard & {
	title:  "Home"
	uid:    "home-overview"
	time:   (grafana.#Last & {in: "24h"}).out
	tags:   ["home", "iot"]
	panels: list.Concat([roomRows.out, powerRow.out])
}
