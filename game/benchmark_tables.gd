class_name BenchmarkTables
extends RefCounted
## Aggregations of the raw results, in the report's table format.
##
## They are computed here, in GDScript, and not only in the Python script, so the
## Excel file comes out complete from the benchmark itself without depending on someone having
## pandas installed.

## Scenario order by increasing difficulty, from fewer to more opponents.
const SCENARIO_ORDER := [
	"s01_A_1v1", "s02_B_1v1", "s03_C_1v1", "s04_humano_1v1",
	"s05_A_varios", "s06_B_varios", "s07_C_varios",
	"s08_mixto_1agente", "s09_mixto_varios", "s10_humano_varios",
	"s11_D_1v1", "s12_escolta", "s13_mixto_sanador",
]


## Table 1: one row per scenario, with the 4 metrics averaged.
static func per_scenario(rows: Array) -> Array:
	var groups := _group_by(rows, "escenario")
	var out: Array = []
	for sid in _ordered_keys(groups):
		var g: Array = groups[sid]
		out.append({
			"escenario": sid,
			"descripcion": str((g[0] as Dictionary).get("escenario_label", sid)),
			"corridas": g.size(),
			# How many agents and how many opponents went into each run. Without
			# this the table cannot tell "1 agent against several enemies"
			# from "several agents of which one survived".
			"agentes": int((g[0] as Dictionary).get("agentes_total", 1)),
			"oponentes": int((g[0] as Dictionary).get("oponentes_total", 0)),
			"ratio_victorias": _win_rate(g),
			"tiempo_vida_agente_s": _mean(g, "tiempo_vida_agente_s"),
			"tiempo_vida_oponente_s": _mean(g, "tiempo_vida_oponente_s"),
			"dps_agente": _mean(g, "dps_agente"),
			"tasa_exito": _mean(g, "tasa_exito"),
			"kills_agente": _mean(g, "kills_agente"),
			"fitness": _mean(g, "fitness"),
		})
	return out


## Table 2: marginal effect of each sweep variable, averaged over the
## 10 scenarios. It is the reading that makes an OFAT sweep useful.
static func per_variable(rows: Array) -> Array:
	var groups: Dictionary = {}
	for r in rows:
		var d := r as Dictionary
		var key := "%s=%s" % [d.get("variable_barrida", ""), d.get("valor_variable", "")]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(d)

	var out: Array = []
	for key in groups:
		var g: Array = groups[key]
		var first := g[0] as Dictionary
		out.append({
			"variable_barrida": str(first.get("variable_barrida", "")),
			"valor_variable": str(first.get("valor_variable", "")),
			"corridas": g.size(),
			"ratio_victorias": _win_rate(g),
			"tasa_exito": _mean(g, "tasa_exito"),
			"dps_agente": _mean(g, "dps_agente"),
			"tiempo_vida_agente_s": _mean(g, "tiempo_vida_agente_s"),
			"fitness": _mean(g, "fitness"),
		})
	out.sort_custom(func(a, b): return float(a["tasa_exito"]) > float(b["tasa_exito"]))
	return out


## Table 3: the cross table -- rows = configuration, columns =
## scenario, cells = one metric. Returns [columns, rows] to pass it
## straight to XlsxWriter.add_sheet.
static func scenario_by_variable(rows: Array, metric: String = "tasa_exito") -> Array:
	var configs: Array = []
	var scenarios: Array = []
	var cells: Dictionary = {}

	for r in rows:
		var d := r as Dictionary
		var config := "%s=%s" % [d.get("variable_barrida", ""), d.get("valor_variable", "")]
		var scenario := str(d.get("escenario", ""))
		if not configs.has(config):
			configs.append(config)
		if not scenarios.has(scenario):
			scenarios.append(scenario)
		var key := config + "|" + scenario
		if not cells.has(key):
			cells[key] = []
		cells[key].append(float(d.get(metric, 0.0)))

	# Scenarios in order of difficulty, not of appearance.
	var ordered: Array = []
	for s in SCENARIO_ORDER:
		if scenarios.has(s):
			ordered.append(s)
	for s in scenarios:
		if not ordered.has(s):
			ordered.append(s)

	var columns: Array = ["configuracion"]
	columns.append_array(ordered)

	var table: Array = []
	for config in configs:
		var row: Array = [config]
		for scenario in ordered:
			var values: Array = cells.get(config + "|" + scenario, [])
			row.append(_avg(values))
		table.append(row)
	return [columns, table]


# --- Helpers ------------------------------------------------------------------

static func _group_by(rows: Array, key: String) -> Dictionary:
	var out := {}
	for r in rows:
		var k := str((r as Dictionary).get(key, ""))
		if not out.has(k):
			out[k] = []
		out[k].append(r)
	return out


static func _ordered_keys(groups: Dictionary) -> Array:
	var out: Array = []
	for s in SCENARIO_ORDER:
		if groups.has(s):
			out.append(s)
	for k in groups:
		if not out.has(k):
			out.append(k)
	return out


static func _mean(group: Array, field: String) -> float:
	if group.is_empty():
		return 0.0
	var total := 0.0
	for r in group:
		total += float((r as Dictionary).get(field, 0.0))
	return total / float(group.size())


static func _avg(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var total := 0.0
	for v in values:
		total += float(v)
	return total / float(values.size())


static func _win_rate(group: Array) -> float:
	if group.is_empty():
		return 0.0
	var wins := 0
	for r in group:
		if str((r as Dictionary).get("ganador", "")) == "agente":
			wins += 1
	return float(wins) / float(group.size())
