extends Node
## The SINGLE entry point for the whole test battery. It trains, evaluates the 10 scenarios over the matrix of
## configurations, and leaves CSV + JSON + a qualitative report. No manual
## intervention between runs.
##
## Usage:
##   godot --headless --path . res://game/benchmark_runner.tscn -- [options]
##
## Options:
##   --quick             reduced matrix and few generations (smoke test)
##   --repeats N         repetitions per scenario (default 5)
##   --parallel N        simultaneous arenas (default 8)
##   --speed N           Engine.time_scale (default 20)
##   --generations N     forces the number of generations for all configs
##   --population N      forces the population size for all configs
##   --seed N            base seed (default 20260408)
##   --out PATH          output folder (default res://results)
##   --only-eval         skips training and evaluates with random weights
##                       (useful to validate the harness without spending time)

const DEFAULT_OUT := "res://results"

var repeats: int = 5
## 16 came out as the best point measured on this computer: below it the
## physics step goes to waste, above ~32 the aggregate throughput
## starts to drop. Measure it again on your machine with probe_throughput.tscn.
var parallel: int = 16
var speed: float = 60.0
var base_seed: int = 20260408
var out_dir: String = DEFAULT_OUT
var quick: bool = false
var only_eval: bool = false
## Regenerates the Excel file and the report from an existing benchmark.json, without
## training again. Useful when the output format changes and repeating the
## run would cost hours.
var rebuild_only: bool = false
var force_generations: int = -1
var force_population: int = -1

var _pool: SimPool
var _recorder := MetricsRecorder.new()
var _start_ms: int = 0


func _ready() -> void:
	_parse_args()
	_start_ms = Time.get_ticks_msec()

	if rebuild_only:
		_rebuild_from_json()
		get_tree().quit()
		return

	_apply_acceleration()

	_pool = SimPool.new(parallel)
	add_child(_pool)

	print("=".repeat(70))
	print("BENCHMARK SMART TOP DOWN")
	print("  repeats=%d  parallel=%d  speed-up=x%.0f (%d ticks/s)  seed=%d"
			% [repeats, parallel, speed, Engine.physics_ticks_per_second, base_seed])
	print("  output=%s%s" % [out_dir, "  [QUICK MODE]" if quick else ""])
	print("=".repeat(70))

	var matrix: Array = ExperimentMatrix.quick() if quick else ExperimentMatrix.ofat()
	_apply_overrides(matrix)

	for i in matrix.size():
		await _run_configuration(matrix[i], i, matrix.size())

	_write_outputs()
	print("\nDone in %.1f s. %d rows recorded."
			% [(Time.get_ticks_msec() - _start_ms) / 1000.0, _recorder.size()])
	_pool.shutdown()
	get_tree().quit()


## Speeds up the simulation by raising the physics FREQUENCY, not Engine.time_scale.
##
## It was measured: time_scale=40 gives a real speed-up of x1.2. In Godot 4,
## time_scale scales the delta that _process/_physics_process receive, but it does not
## make the engine run more physics steps per real second, which is what
## is needed here. Raising physics_ticks_per_second does multiply the steps.
##
## It is safe precisely because of the GameConfig decision: the simulation advances
## with a fixed SIM_DT (1/60) and ignores the engine's delta, so 3600 steps per
## real second still represent 60 seconds of game per real second, with
## results identical to normal speed. If the logic used the engine's
## delta, this would change the game's physics.
func _apply_acceleration() -> void:
	# No sound in the sweep: it is tens of thousands of headless episodes and
	# every shot would try to play an effect.
	Audio.enabled = false
	Engine.max_fps = 0
	Engine.physics_ticks_per_second = int(GameConfig.TICKS_PER_SECOND * speed)
	# Allows large bursts of steps per frame; without this the engine drops
	# accumulated time and the speed-up stays far below what was asked for.
	Engine.max_physics_steps_per_frame = maxi(256, int(speed) * 8)


func _run_configuration(entry: Dictionary, index: int, total: int) -> void:
	var config: GAConfig = entry["config"]
	var variable := str(entry["variable"])
	var value := str(entry["valor"])
	var tag := "%s=%s" % [variable, value]

	print("\n[%d/%d] Configuration %s  (%s)" % [index + 1, total, tag, config.label()])

	# Same base seed for all configurations: the difference between
	# them must come from the swept variable, not from having had more luck.
	Rng.reseed(base_seed)

	var best: Genome = null
	if only_eval:
		var net := NeuralNetwork.new(config.topology())
		best = Genome.create(net.param_count(), config.init_mode, config.init_scale)
		print("  (--only-eval: random weights, no training)")
	else:
		var trainer := Trainer.new(config, _pool)
		add_child(trainer)
		best = await trainer.train()
		MetricsRecorder.save_rows(
				"%s/convergencia_%s_%s.json" % [out_dir, variable, value],
				trainer.convergence_curve())
		MetricsRecorder.save_rows(
				"%s/genoma_%s_%s.json" % [out_dir, variable, value],
				best.to_dict())
		trainer.queue_free()
		print("  Training finished. Best fitness: %.2f" % best.fitness)

	await _evaluate(config, best, variable, value)


## Runs the 10 scenarios x N repetitions for one configuration.
func _evaluate(config: GAConfig, genome: Genome, variable: String, value: String) -> void:
	var config_columns := config.to_dict()
	for rep in repeats:
		var specs := ScenarioCatalog.all(config, genome)
		for s_index in specs.size():
			var s: ArenaSpec = specs[s_index]
			# The seed includes the repetition and the scenario: different
			# repetitions give different matches, but the whole run
			# reproduces exactly with the same --seed.
			s.seed = base_seed + rep * 7919 + s_index * 131
		var results: Array = await _pool.run_batch(specs)
		for r in results:
			if r == null or not (r is Dictionary):
				continue
			var row: Dictionary = {
				"variable_barrida": variable,
				"valor_variable": value,
				"repeticion": rep,
			}
			row.merge(config_columns)
			row.merge(r as Dictionary)
			_recorder.add(row)
		print("  repetition %d/%d done (%d scenarios)" % [rep + 1, repeats, results.size()])


func _write_outputs() -> void:
	# The action mix is split into columns BEFORE saving anything, so
	# the CSV, the JSON and the Excel file have the same shape. When the CSV
	# kept a JSON inside a cell and the Excel file loose columns, checking
	# a report observation in the CSV required parsing by hand.
	var expandidas := _expand_action_mix(_recorder.rows)
	_recorder.replace_rows(expandidas)

	_recorder.save_csv("%s/benchmark.csv" % out_dir)
	_recorder.save_json("%s/benchmark.json" % out_dir)
	var report := QualitativeReport.generate(_recorder.rows)
	MetricsRecorder.save_text("%s/benchmark_cualitativo.md" % out_dir, report)
	_write_xlsx()
	print("\nFiles written:")
	print("  %s/benchmark.csv" % out_dir)
	print("  %s/benchmark.json" % out_dir)
	print("  %s/benchmark.xlsx" % out_dir)
	print("  %s/benchmark_cualitativo.md" % out_dir)


## Columns shown as a percentage (the value travels as a fraction 0..1).
const PERCENT_COLUMNS := [
	"tasa_exito", "ratio_victorias", "tasa_seleccion", "tasa_mutacion",
]
## Columns that are integer counts. They are declared because when reread from JSON
## every number comes back as a float and "repeticion 0.00" looks bad.
const INT_COLUMNS := [
	"repeticion", "num_pobladores", "generaciones", "elite", "corridas",
	"episodios_por_individuo", "tam_torneo", "semilla", "ticks",
	"kills_agente", "pociones_agente", "agentes_vivos", "oponentes_vivos",
	"oponentes_total", "ticks_inactivo", "ticks_en_combate",
	"agentes_total", "agentes", "oponentes",
]


## Styled Excel workbook, ready for the report.
func _write_xlsx() -> void:
	var w := XlsxWriter.new()
	_add_sheet(w, "Data", _recorder.rows)
	_add_sheet(w, "Summary per scenario", BenchmarkTables.per_scenario(_recorder.rows))
	_add_sheet(w, "Variable effects", BenchmarkTables.per_variable(_recorder.rows))

	# Sheet 4: the scenario x configuration cross table.
	var cross := BenchmarkTables.scenario_by_variable(_recorder.rows, "tasa_exito")
	var cross_fmt: Array = [XlsxWriter.FMT_TEXT]
	for i in range(1, (cross[0] as Array).size()):
		cross_fmt.append(XlsxWriter.FMT_PERCENT)
	w.add_sheet("Scenario x variable", cross[0], cross[1], cross_fmt)

	# Sheet 5: the qualitative report. It goes inside the workbook and not only
	# in a separate .md so the deliverable is ONE file: whoever opens the
	# workbook finds the reading of the numbers right there.
	_add_qualitative_sheet(w)

	if not w.save("%s/benchmark.xlsx" % out_dir):
		push_warning("Could not write the Excel file; the CSV is there.")


## The observations and limitations come from QualitativeReport, the same
## source that builds the .md. If the workbook rebuilt them on its own, the two
## deliverables could end up saying different things about the same run.
func _add_qualitative_sheet(w: XlsxWriter) -> void:
	var rows: Array = []
	for obs in QualitativeReport.observations(_recorder.rows):
		rows.append(["Observation", str(obs)])
	for lim in QualitativeReport.limitations():
		rows.append(["Known limitation", str(lim)])
	if rows.is_empty():
		return
	w.add_sheet(
		"Qualitative",
		["Type", "Detail"],
		rows,
		[XlsxWriter.FMT_TEXT, XlsxWriter.FMT_WRAP],
		[22.0, 110.0],
	)


## Turns a list of dictionaries into a sheet, with per-column formats.
func _add_sheet(w: XlsxWriter, sheet_name: String, records: Array) -> void:
	if records.is_empty():
		return
	var cols: Array = []
	for r in records:
		for k in (r as Dictionary).keys():
			if not cols.has(k):
				cols.append(k)
	var rows: Array = []
	for r in records:
		var row: Array = []
		for c in cols:
			row.append(_coerce(str(c), (r as Dictionary).get(c, "")))
		rows.append(row)
	w.add_sheet(sheet_name, cols, rows, _formats_for(cols, rows))


func _coerce(column: String, value: Variant) -> Variant:
	if typeof(value) == TYPE_FLOAT and INT_COLUMNS.has(column):
		return int(round(value))
	return value


func _formats_for(columns: Array, rows: Array) -> Array:
	var out: Array = []
	for c in columns.size():
		var name := str(columns[c])
		if name.begins_with("acc_") or PERCENT_COLUMNS.has(name):
			out.append(XlsxWriter.FMT_PERCENT)
			continue
		var fmt := XlsxWriter.FMT_TEXT
		for r in rows:
			var row: Array = r
			if c >= row.size():
				continue
			match typeof(row[c]):
				TYPE_INT:
					fmt = XlsxWriter.FMT_INT
				TYPE_FLOAT:
					fmt = XlsxWriter.FMT_DECIMAL
				_:
					if str(row[c]) == "":
						continue
			break
		out.append(fmt)
	return out


## Takes `mezcla_acciones` out of its JSON cell and splits it into one column per
## action. A dictionary serialized inside a cell cannot be sorted,
## filtered or charted; in columns it can.
func _expand_action_mix(rows: Array) -> Array:
	var out: Array = []
	for r in rows:
		var src := (r as Dictionary).duplicate()
		var mix = src.get("mezcla_acciones", null)
		src.erase("mezcla_acciones")
		if mix is Dictionary:
			for action in AgentActions.NAMES:
				src["acc_" + str(action)] = float((mix as Dictionary).get(action, 0.0))
		out.append(src)
	return out


## Reloads the rows of an earlier benchmark.json and rewrites the outputs.
func _rebuild_from_json() -> void:
	var path := "%s/benchmark.json" % out_dir
	if not FileAccess.file_exists(path):
		push_error("%s does not exist; there is nothing to regenerate." % path)
		return
	var f := FileAccess.open(path, FileAccess.READ)
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Array):
		push_error("%s does not contain an array of results." % path)
		return
	for row in parsed:
		if row is Dictionary:
			_recorder.add(row)
	print("Regenerating outputs from %d rows of %s" % [_recorder.size(), path])
	_write_outputs()


func _apply_overrides(matrix: Array) -> void:
	if force_generations <= 0 and force_population <= 0:
		return
	for entry in matrix:
		var c: GAConfig = entry["config"]
		if force_generations > 0:
			c.generations = force_generations
		# It does not override the population in the variant that sweeps population itself: that would
		# cancel the experiment.
		if force_population > 0 and str(entry["variable"]) != "num_pobladores":
			c.population_size = force_population


func _parse_args() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a := str(args[i])
		match a:
			"--quick": quick = true
			"--only-eval": only_eval = true
			"--rebuild-xlsx": rebuild_only = true
			"--repeats":
				i += 1; repeats = maxi(1, int(args[i]))
			"--parallel":
				i += 1; parallel = maxi(1, int(args[i]))
			"--speed":
				i += 1; speed = maxf(1.0, float(args[i]))
			"--generations":
				i += 1; force_generations = int(args[i])
			"--population":
				i += 1; force_population = int(args[i])
			"--seed":
				i += 1; base_seed = int(args[i])
			"--out":
				i += 1; out_dir = str(args[i])
			_:
				if a.begins_with("--"):
					push_warning("Unknown option: %s" % a)
		i += 1
	if quick:
		repeats = mini(repeats, 2)
