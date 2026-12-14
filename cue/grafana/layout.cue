package grafana

import "list"

// #LayoutColumns organizes panels declared in vertical columns across a 24-column grid.
// Each column is a list of panels with defined gridPos.h and gridPos.w (defaulting to colWidth).
// The x and y offsets are computed automatically based on column order and accumulated panel heights.
#LayoutColumns: {
	columns: [...[...{
		gridPos: {h: int, w?: int, x?: int, y?: int, ...}
		...
	}]]
	colWidth: int | *6

	out: [
		for colIdx, col in columns
		for rowIdx, panel in col {
			let runningY = list.Sum([for j, prev in col if j < rowIdx {prev.gridPos.h}])
			let colX = colIdx * colWidth
			panel & {
				gridPos: {
					w: *colWidth | int
					x: colX
					y: runningY
				}
			}
		},
	]
}

// #Span wraps a panel with explicit grid dimensions (e.g. w: 12 or h: 9)
// so #LayoutRows does not confuse them with Grafana's default *12/*9 gridPos values.
#Span: {
	panel: {
		gridPos?: {h?: int, w?: int, x?: int, y?: int, ...}
		...
	}
	w?: int
	h?: int
}

// #LayoutRows organizes panels declared in horizontal rows across a 24-column grid.
// Each row is a list of panels (or #Span wrappers). If gridPos.w is not specified, it is automatically
// computed by dividing the 24-column grid equally among the row's panels (div(24, len(row))).
// If gridPos.h is not specified, it defaults to defaultHeight (default 8).
// The x and y offsets are computed automatically based on row heights and panel widths.
#LayoutRows: {
	rows: [...[...{
		panel?:   {gridPos?: {h?: int, w?: int, x?: int, y?: int, ...}, ...}
		w?:       int
		h?:       int
		gridPos?: {h?: int, w?: int, x?: int, y?: int, ...}
		...
	}]]
	defaultHeight: int | *8
	startY:        int | *0

	let normalizedRows = [
		for r in rows {
			let numPanels = len(r)
			let autoWidth = div(24, numPanels)
			[
				for p in r {
					let _base = [if p.panel != _|_ {p.panel}, p][0]
					let _gridW = [
						if _base.gridPos != _|_ if _base.gridPos.w != _|_ && _base.gridPos.w != 12 {
							_base.gridPos.w
						},
					]
					let _gridH = [
						if _base.gridPos != _|_ if _base.gridPos.h != _|_ && _base.gridPos.h != 9 {
							_base.gridPos.h
						},
					]
					let _finalW = [
						if p.w != _|_ {p.w},
						if len(_gridW) > 0 {_gridW[0]},
						autoWidth,
					][0]
					let _finalH = [
						if p.h != _|_ {p.h},
						if len(_gridH) > 0 {_gridH[0]},
						defaultHeight,
					][0]
					_base & {
						gridPos: {
							w: _finalW
							h: _finalH
						}
					}
				},
			]
		},
	]

	_rowWidths: [
		for r in normalizedRows {
			list.Sum([for p in r {p.gridPos.w}]) & <=24
		},
	]

	totalHeight: list.Sum([
		for r in normalizedRows {
			list.Max([for p in r {p.gridPos.h}])
		},
	])

	out: [
		for rowIdx, row in normalizedRows
		for colIdx, panel in row {
			let runningY = list.Sum([
				startY,
				for i, r in normalizedRows if i < rowIdx {
					list.Max([for p in r {p.gridPos.h}])
				},
			])
			let runningX = list.Sum([for j, prev in row if j < colIdx {prev.gridPos.w}])
			panel & {
				gridPos: {
					x: runningX
					y: runningY
				}
			}
		},
	]
}

// #RowSection encapsulates a group of panels under a Grafana row.
// When collapsed is false (default), it emits the row panel (h: 1, w: 24, panels: [])
// followed by the encapsulated rows laid out sequentially below it (starting at startY + 1).
// When collapsed is true, it emits a collapsed row panel with the nested panels inside panels: [...].
#RowSection: R={
	title:         string
	startY:        int | *0
	defaultHeight: int | *8
	collapsed:     bool | *false
	rows: [...[...{
		panel?:   {gridPos?: {h?: int, w?: int, x?: int, y?: int, ...}, ...}
		w?:       int
		h?:       int
		gridPos?: {h?: int, w?: int, x?: int, y?: int, ...}
		...
	}]]

	let childStartY = R.startY + 1
	let childLayout = #LayoutRows & {
		rows:          R.rows
		defaultHeight: R.defaultHeight
		if R.collapsed {
			startY: 0
		}
		if !R.collapsed {
			startY: childStartY
		}
	}

	let rowHeader = #RowPanel & {
		title:     R.title
		collapsed: R.collapsed
		gridPos: {
			h: 1
			w: 24
			x: 0
			y: R.startY
		}
		if R.collapsed {
			panels: childLayout.out
		}
	}

	if collapsed {
		totalHeight: 1
	}
	if !collapsed {
		totalHeight: 1 + childLayout.totalHeight
	}

	if !R.collapsed {
		out: list.Concat([[rowHeader], childLayout.out])
	}
	if R.collapsed {
		out: [rowHeader]
	}
}

// #LayoutSections organizes multiple sections (rows with child panels) sequentially down the dashboard.
// It automatically computes each section's startY based on the accumulated heights of preceding sections.
#LayoutSections: S={
	sections: [...#RowSection]

	let positionedSections = [
		for idx, sec in S.sections {
			sec & {
				startY: list.Sum([
					0,
					for i, prev in S.sections if i < idx {prev.totalHeight},
				])
			}
		},
	]

	out: list.Concat([for sec in positionedSections {sec.out}])
}
