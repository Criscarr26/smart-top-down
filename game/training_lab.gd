extends Control
## Training lab: full screen, three columns.
##
##   left    settings (heuristics, genetic algorithm, run)
##   center  the arena being drawn, with the sensors and decisions on top
##   right   real metrics, charts and log
##
## It replaces the cramped panel that used to be inside the menu. The difference is not
## size: here you can watch ONE episode in detail while fifteen others run,
## compare the curve with what the agent does on screen, and change the
## speed to go from "watching the fight" to "finishing the run" without stopping.
##
## It runs the SAME Trainer, the SAME SimPool and the SAME Arenas as the
## benchmark sweep. If it had its own simulator, what is learned here would have no
## reason to hold there and the whole project would stop holding up.
##
## No figure on the panel is decorative: they all come from TrainingMetrics, which in
## turn only consumes what the Trainer measured in episodes that happened.

const RUTA_GENOMA := "user://genoma_entrenado.json"
const RUTA_EVALUACION := "user://evaluacion_agente.csv"

## Repetitions per scenario when evaluating. The same ones the delivered sweep
## used, so the table compares without correcting for sample size.
const REPETICIONES_EVAL := 5

var cfg := TrainingConfig.new()
var m := TrainingMetrics.new()

var _pool: SimPool
var _trainer: Trainer
var _ocupado: bool = false
var _entrenando: bool = false
var _mejor_genoma: Genome = null
var _config_genoma: GAConfig = null

var _vista: ArenaView
## Second view, the one in the separate window, with its own metrics. Both are
## null while the window is closed.
var _vista_grande: ArenaView
var _metricas_ventana: PanelMetricas
var _ventana: Window
var _chart_fitness: Chart
var _chart_victoria: Chart
var _panel_metricas: PanelMetricas
var _panel_acciones: PanelAcciones
var _log: RichTextLabel
var _barra_progreso: ProgressBar
var _label_estado: Label
var _label_coste: Label

var _b_entrenar: Button
var _b_pausar: Button
var _b_detener: Button
var _b_evaluar: Button
var _b_ventana: Button
var _b_jugar: Button
var _b_volver: Button

var _ticks_fisica_previos: int = 60
var _pasos_fisica_previos: int = 256


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	_ticks_fisica_previos = Engine.physics_ticks_per_second
	_pasos_fisica_previos = Engine.max_physics_steps_per_frame
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_construir()
	cfg.cambio.connect(_actualizar_coste)
	cfg.cargar()
	_actualizar_coste()
	_actualizar_botones()
	cfg.spin_velocidad().value_changed.connect(func(v: float) -> void:
			if _ocupado:
				_acelerar(int(v)))


func _exit_tree() -> void:
	Engine.physics_ticks_per_second = _ticks_fisica_previos
	Engine.max_physics_steps_per_frame = _pasos_fisica_previos
	Audio.enabled = true
	if _vista_grande != null and is_instance_valid(_vista_grande):
		_vista_grande.soltar()


func _process(_delta: float) -> void:
	if _panel_metricas != null:
		_panel_metricas.queue_redraw()
	if _panel_acciones != null:
		_panel_acciones.queue_redraw()
	if _metricas_ventana != null and is_instance_valid(_metricas_ventana):
		_metricas_ventana.queue_redraw()
	if _barra_progreso != null and _entrenando:
		_barra_progreso.value = m.progreso() * 100.0
	if _label_estado != null:
		_label_estado.text = m.nombre_estado().to_upper()
		_label_estado.add_theme_color_override("font_color", m.color_estado())


# =============================================================================
# Interface
# =============================================================================

func _construir() -> void:
	var fondo := ColorRect.new()
	fondo.color = UI.FONDO
	fondo.set_anchors_preset(Control.PRESET_FULL_RECT)
	fondo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fondo)

	var margen := MarginContainer.new()
	margen.set_anchors_preset(Control.PRESET_FULL_RECT)
	for lado in ["left", "right", "top", "bottom"]:
		margen.add_theme_constant_override("margin_" + lado, 14)
	add_child(margen)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	margen.add_child(col)

	col.add_child(_barra_superior())

	var tres := HBoxContainer.new()
	tres.add_theme_constant_override("separation", 10)
	tres.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(tres)

	tres.add_child(_columna_config())
	tres.add_child(_columna_centro())
	tres.add_child(_columna_metricas())


func _barra_superior() -> Control:
	var fila := HBoxContainer.new()
	fila.add_theme_constant_override("separation", 10)

	var izq := VBoxContainer.new()
	izq.add_theme_constant_override("separation", 0)
	izq.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	izq.add_child(UI.etiqueta("TRAINING LAB", 22, UI.ACENTO))
	_label_coste = UI.parrafo("", UI.T_MICRO, UI.TENUE)
	izq.add_child(_label_coste)
	fila.add_child(izq)

	_label_estado = UI.etiqueta("READY", UI.T_SECCION, UI.TENUE)
	_label_estado.custom_minimum_size = Vector2(120, 0)
	_label_estado.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label_estado.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	fila.add_child(_label_estado)

	_barra_progreso = ProgressBar.new()
	_barra_progreso.custom_minimum_size = Vector2(150, 0)
	_barra_progreso.show_percentage = false
	_barra_progreso.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fila.add_child(_barra_progreso)

	_b_entrenar = UI.boton("Train", _entrenar, 34, true)
	_b_entrenar.custom_minimum_size = Vector2(96, 34)
	_b_pausar = UI.boton("Pause", _pausar, 34)
	_b_pausar.custom_minimum_size = Vector2(84, 34)
	_b_detener = UI.boton("Stop", _detener, 34)
	_b_detener.custom_minimum_size = Vector2(84, 34)
	_b_evaluar = UI.boton("Evaluate", _evaluar, 34)
	_b_evaluar.custom_minimum_size = Vector2(96, 34)
	for b in [_b_entrenar, _b_pausar, _b_detener, _b_evaluar]:
		b.size_flags_horizontal = Control.SIZE_SHRINK_END
		fila.add_child(b)
	return fila


func _columna_config() -> Control:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 1.0
	scroll.custom_minimum_size = Vector2(280, 0)

	var col := UI.panel()
	col.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col.get_parent())
	cfg.construir(col)

	col.add_child(UI.separador())
	var f1 := HBoxContainer.new()
	f1.add_theme_constant_override("separation", 6)
	f1.add_child(UI.boton("Defaults", func() -> void:
			cfg.restaurar()
			_escribir("Default values restored.")))
	f1.add_child(UI.boton("Save", func() -> void:
			_escribir("Settings saved." if cfg.guardar() else "Could not save.")))
	f1.add_child(UI.boton("Load", func() -> void:
			_escribir("Settings loaded." if cfg.cargar() else "No saved settings.")))
	col.add_child(f1)
	return scroll


func _columna_centro() -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.size_flags_stretch_ratio = 2.3

	_vista = ArenaView.new()
	_vista.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_vista)

	var barra := HBoxContainer.new()
	barra.add_theme_constant_override("separation", 6)
	barra.add_child(UI.etiqueta("Show:", UI.T_PEQUENO, UI.TENUE))
	barra.add_child(_toggle("Sensors", true, func(on: bool) -> void:
			_con_overlay(func(o: AgentOverlay) -> void: o.mostrar_sensores = on)))
	barra.add_child(_toggle("Network -> action", true, func(on: bool) -> void:
			_con_overlay(func(o: AgentOverlay) -> void: o.mostrar_salidas = on)))
	barra.add_child(_toggle("A* path", true, func(on: bool) -> void:
			_con_overlay(func(o: AgentOverlay) -> void: o.mostrar_ruta = on)))
	barra.add_child(_toggle("Trail", true, func(on: bool) -> void:
			_con_overlay(func(o: AgentOverlay) -> void: o.mostrar_rastro = on)))
	_b_ventana = UI.boton("Separate window", _alternar_ventana, 26)
	_b_ventana.size_flags_horizontal = Control.SIZE_SHRINK_END
	_b_ventana.custom_minimum_size = Vector2(130, 26)
	barra.add_child(_b_ventana)
	col.add_child(barra)

	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.custom_minimum_size = Vector2(0, 110)
	_log.add_theme_font_size_override("normal_font_size", UI.T_PEQUENO)
	_log.add_theme_font_size_override("mono_font_size", UI.T_PEQUENO)
	col.add_child(_log)

	var pie := HBoxContainer.new()
	pie.add_theme_constant_override("separation", 6)
	_b_jugar = UI.boton("Play against this agent", _jugar)
	pie.add_child(_b_jugar)
	_b_volver = UI.boton("Back to menu", func() -> void:
			get_tree().change_scene_to_file("res://game/main_menu.tscn"))
	pie.add_child(_b_volver)
	col.add_child(pie)
	return col


func _toggle(texto: String, activo: bool, accion: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = texto
	c.button_pressed = activo
	c.add_theme_font_size_override("font_size", UI.T_MICRO)
	c.toggled.connect(accion)
	return c


func _con_overlay(accion: Callable) -> void:
	if _pool == null or not is_instance_valid(_pool):
		return
	var o := _pool.showcase_overlay()
	if o != null and is_instance_valid(o):
		accion.call(o)


func _columna_metricas() -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.size_flags_stretch_ratio = 1.35
	col.custom_minimum_size = Vector2(290, 0)

	_panel_metricas = PanelMetricas.new()
	_panel_metricas.m = m
	_panel_metricas.custom_minimum_size = Vector2(0, 188)
	col.add_child(_panel_metricas)

	_chart_fitness = Chart.new()
	_chart_fitness.titulo = "FITNESS PER GENERATION"
	_chart_fitness.etiqueta_x = "generation"
	_chart_fitness.anadir_serie("best", UI.EXITO, 1.8)
	_chart_fitness.anadir_serie("mean", UI.ACENTO, 1.3)
	col.add_child(_chart_fitness)

	_chart_victoria = Chart.new()
	_chart_victoria.titulo = "WIN RATE PER GENERATION"
	_chart_victoria.etiqueta_x = "generation"
	_chart_victoria.base_cero = true
	_chart_victoria.sufijo = "%"
	_chart_victoria.anadir_serie("wins", UI.VIOLETA, 1.8)
	col.add_child(_chart_victoria)

	_panel_acciones = PanelAcciones.new()
	_panel_acciones.m = m
	_panel_acciones.custom_minimum_size = Vector2(0, 108)
	col.add_child(_panel_acciones)
	return col


# =============================================================================
# Training
# =============================================================================

func _entrenar() -> void:
	if _ocupado:
		return
	cfg.leer()
	var curriculum := cfg.curriculum()
	if curriculum.is_empty():
		_escribir("[color=#fb8]No stage is selected.[/color]")
		return

	_ocupado = true
	_entrenando = true
	cfg.habilitar(false)
	_actualizar_botones()
	_log.clear()
	_chart_fitness.limpiar()
	_chart_victoria.limpiar()
	m.iniciar(curriculum.size(), cfg.ga.generations)

	_escribir("[color=#5de]Topology %s - population %d - %d generations x %d stages[/color]"
			% ["-".join(cfg.ga.topology().map(func(v: int) -> String: return str(v))),
			cfg.ga.population_size, cfg.ga.generations, curriculum.size()])

	_abrir_pool()
	Rng.reseed(cfg.semilla())

	_trainer = Trainer.new(cfg.ga, _pool)
	_trainer.fitness_weights = cfg.pesos
	_trainer.episode_ticks = GameConfig.secs_to_ticks(cfg.segundos_episodio())
	_trainer.log_enabled = false
	_trainer.stage_started.connect(_al_empezar_etapa)
	_trainer.generation_completed.connect(_al_terminar_generacion)
	add_child(_trainer)

	var mejor: Genome = await _trainer.train(curriculum)
	_terminar(mejor, curriculum)


func _al_empezar_etapa(indice: int, nombre: String) -> void:
	m.empezar_etapa(indice, nombre)
	_chart_fitness.marcar(m.serie_mejor.size())
	_chart_victoria.marcar(m.serie_victoria.size())
	_escribir("[color=#5de]Stage %d/%d: %s[/color]"
			% [indice + 1, m.etapas_totales, nombre])


func _al_terminar_generacion(_indice: int, generacion: int, stats: Dictionary) -> void:
	m.registrar_generacion(stats)
	(_chart_fitness.series[0] as Chart.Serie).valores = m.serie_mejor
	(_chart_fitness.series[1] as Chart.Serie).valores = m.serie_medio
	(_chart_victoria.series[0] as Chart.Serie).valores = m.serie_victoria
	_chart_fitness.queue_redraw()
	_chart_victoria.queue_redraw()
	_vista.subtitulo = "gen %d/%d" % [generacion + 1, cfg.ga.generations]
	_escribir("  gen %2d/%d   best=%8.2f  mean=%8.2f  wins %d/%d" % [
		generacion + 1, cfg.ga.generations, float(stats["mejor"]), float(stats["medio"]),
		int(stats.get("victorias", 0)), int(stats.get("episodios", 0))])


func _pausar() -> void:
	if _trainer == null or not is_instance_valid(_trainer):
		return
	_trainer.paused = not _trainer.paused
	m.pausar(_trainer.paused)
	_b_pausar.text = "Resume" if _trainer.paused else "Pause"
	_escribir("[color=#fb8]Paused.[/color]" if _trainer.paused else "Resumed.")


func _detener() -> void:
	if _trainer != null and is_instance_valid(_trainer):
		_trainer.paused = false
		_trainer.abort = true
		_b_detener.disabled = true
		_escribir("[color=#fb8]Stopping when the current batch finishes...[/color]")


func _terminar(mejor: Genome, curriculum: Array) -> void:
	var parado: bool = _trainer != null and _trainer.abort
	var curva: Array = _trainer.convergence_curve() if _trainer != null else []
	if _trainer != null and is_instance_valid(_trainer):
		_trainer.queue_free()
	_trainer = null
	_cerrar_pool()

	_entrenando = false
	_ocupado = false
	cfg.habilitar(true)
	_b_pausar.text = "Pause"
	m.terminar(parado)

	if mejor == null:
		_escribir("[color=#f88]No generation was evaluated.[/color]")
		_actualizar_botones()
		return

	_mejor_genoma = mejor
	_config_genoma = cfg.ga.duplicate_config()
	for e in m.por_etapa:
		var ep := int(e["episodios"])
		_escribir("  %s: best %.2f, wins %d/%d (%.0f%%)" % [e["etapa"],
				float(e["mejor"]), int(e["victorias"]), ep,
				0.0 if ep == 0 else 100.0 * float(e["victorias"]) / float(ep)])

	if _guardar_genoma(mejor, curriculum, curva):
		_escribir("[color=#8f9]Agent saved to %s[/color]"
				% ProjectSettings.globalize_path(RUTA_GENOMA))
	_escribir("Press Evaluate to measure it on the 10 scenarios of the validation level.")
	_actualizar_botones()


# =============================================================================
# Evaluation
# =============================================================================

func _evaluar() -> void:
	if _ocupado:
		return
	var agente := _resolver_agente()
	if agente.is_empty():
		_escribir("[color=#fb8]There is no trained agent yet.[/color]")
		return
	var genoma: Genome = agente[0]
	var config: GAConfig = agente[1]

	_ocupado = true
	m.estado = TrainingMetrics.Estado.EVALUANDO
	cfg.habilitar(false)
	_actualizar_botones()
	_escribir("[color=#a8f]Evaluating: 10 scenarios x %d repetitions on the validation level[/color]"
			% REPETICIONES_EVAL)

	_abrir_pool()
	var filas: Array = []
	for rep in REPETICIONES_EVAL:
		var specs := ScenarioCatalog.all(config, genoma)
		for i in specs.size():
			# Same seeds as benchmark_runner, so the table can be compared
			# with the Excel file's scenario by scenario.
			(specs[i] as ArenaSpec).seed = cfg.semilla() + rep * 7919 + i * 131
			(specs[i] as ArenaSpec).fitness_weights = cfg.pesos
		var res: Array = await _pool.run_batch(specs)
		for r in res:
			if r is Dictionary:
				filas.append(r)
		_vista.subtitulo = "evaluation %d/%d" % [rep + 1, REPETICIONES_EVAL]

	_cerrar_pool()
	_ocupado = false
	cfg.habilitar(true)
	m.estado = TrainingMetrics.Estado.COMPLETADO
	_mostrar_tabla(filas)
	_actualizar_botones()


func _resolver_agente() -> Array:
	if _mejor_genoma != null and _config_genoma != null:
		return [_mejor_genoma, _config_genoma]
	if not FileAccess.file_exists(RUTA_GENOMA):
		return []
	var f := FileAccess.open(RUTA_GENOMA, FileAccess.READ)
	if f == null:
		return []
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary) or not ((parsed as Dictionary).get("genoma") is Dictionary):
		return []
	var d: Dictionary = parsed
	var bruto: Dictionary = {}
	if d.get("config_ga") is Dictionary:
		bruto = (d["config_ga"] as Dictionary).duplicate()
	if d.get("capas_ocultas") is Array:
		bruto["capas_ocultas"] = d["capas_ocultas"]
	var config := GAConfig.from_dict(bruto)
	var genoma := Genome.from_dict(d["genoma"])
	if genoma.size() != NeuralNetwork.new(config.topology()).param_count():
		_escribir("[color=#f88]The saved agent does not match its topology.[/color]")
		return []
	return [genoma, config]


func _mostrar_tabla(filas: Array) -> void:
	if filas.is_empty():
		_escribir("[color=#f88]The evaluation produced no results.[/color]")
		return
	var tabla := BenchmarkTables.per_scenario(filas)
	var lineas: Array = ["[code]" + "%-19s %3s %3s %8s %7s %7s %6s %6s"
			% ["Scenario", "Ag", "Op", "Wins", "Success", "Kills", "DPS", "Life"]]
	for t in tabla:
		var d := t as Dictionary
		lineas.append("%-19s %3d %3d %7.1f%% %7.2f %7.2f %6.1f %6.1f" % [
			str(d["escenario"]).substr(0, 19), int(d["agentes"]), int(d["oponentes"]),
			float(d["ratio_victorias"]) * 100.0, float(d["tasa_exito"]),
			float(d["kills_agente"]), float(d["dps_agente"]),
			float(d["tiempo_vida_agente_s"])])
	lineas.append("[/code]")
	_escribir("\n".join(lineas))

	var victorias := 0
	for r in filas:
		if str((r as Dictionary).get("ganador", "")) == "agente":
			victorias += 1
	_escribir("[color=#8f9]%d wins out of %d episodes (%.1f%%)[/color]"
			% [victorias, filas.size(), 100.0 * float(victorias) / float(filas.size())])

	var rec := MetricsRecorder.new()
	for t in tabla:
		rec.add(t)
	if rec.save_csv(RUTA_EVALUACION):
		_escribir("Table saved to %s" % ProjectSettings.globalize_path(RUTA_EVALUACION))


# =============================================================================
# Pool, window and state
# =============================================================================

func _abrir_pool() -> void:
	_acelerar(cfg.velocidad())
	_pool = SimPool.new(cfg.paralelo())
	if cfg.vitrina():
		_pool.showcase_slot = 0
	add_child(_pool)
	_vista.pool = _pool
	if _vista_grande != null and is_instance_valid(_vista_grande):
		_vista_grande.pool = _pool


func _cerrar_pool() -> void:
	# The textures are released BEFORE freeing the pool: they are ViewportTextures of the
	# SubViewport that is about to disappear.
	for v in [_vista, _vista_grande]:
		if v != null and is_instance_valid(v):
			(v as ArenaView).soltar()
			(v as ArenaView).subtitulo = ""
	if _pool != null and is_instance_valid(_pool):
		_pool.shutdown()
		_pool.queue_free()
	_pool = null
	_restaurar_velocidad()


## Speeds up by raising the physics FREQUENCY, not Engine.time_scale.
##
## Same decision as the benchmark and for the same measured reason: time_scale=40 gives
## a real speed-up of x1.2 because it scales the delta but does not make the engine
## run more steps. It is safe because the simulation advances with a fixed SIM_DT, and
## that is also why it can be changed in the middle of a run.
func _acelerar(velocidad: int) -> void:
	Audio.enabled = false
	Engine.physics_ticks_per_second = GameConfig.TICKS_PER_SECOND * maxi(1, velocidad)
	Engine.max_physics_steps_per_frame = maxi(256, velocidad * 8)


func _restaurar_velocidad() -> void:
	Engine.physics_ticks_per_second = _ticks_fisica_previos
	Engine.max_physics_steps_per_frame = _pasos_fisica_previos
	Audio.enabled = true


## Opens the view as a separate operating-system window: it can be enlarged,
## moved to another monitor, and the fight followed while the weights are changed in
## the main window.
func _alternar_ventana() -> void:
	if _ventana != null and is_instance_valid(_ventana):
		_cerrar_ventana()
		return
	_ventana = Window.new()
	_ventana.title = "Smart Top Down - training arena"
	_ventana.size = Vector2i(1100, 760)
	_ventana.min_size = Vector2i(420, 320)
	_ventana.close_requested.connect(_cerrar_ventana)
	add_child(_ventana)

	var fondo := ColorRect.new()
	fondo.color = UI.FONDO
	fondo.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ventana.add_child(fondo)

	# The window is not just the image: it carries its own metrics underneath so
	# it can be moved to another monitor and the whole run followed from there, without
	# having to look at the main window to know which generation it is on.
	var caja := MarginContainer.new()
	caja.set_anchors_preset(Control.PRESET_FULL_RECT)
	for lado in ["left", "right", "top", "bottom"]:
		caja.add_theme_constant_override("margin_" + lado, 8)
	_ventana.add_child(caja)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	caja.add_child(col)

	_vista_grande = ArenaView.new()
	_vista_grande.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_vista_grande.pool = _pool
	col.add_child(_vista_grande)

	_metricas_ventana = PanelMetricas.new()
	_metricas_ventana.m = m
	_metricas_ventana.custom_minimum_size = Vector2(0, 172)
	col.add_child(_metricas_ventana)

	_ventana.show()
	_b_ventana.text = "Close window"


func _cerrar_ventana() -> void:
	if _vista_grande != null and is_instance_valid(_vista_grande):
		_vista_grande.soltar()
	_vista_grande = null
	_metricas_ventana = null
	if _ventana != null and is_instance_valid(_ventana):
		_ventana.queue_free()
	_ventana = null
	if _b_ventana != null:
		_b_ventana.text = "Separate window"


func _hay_agente() -> bool:
	return _mejor_genoma != null or FileAccess.file_exists(RUTA_GENOMA)


func _actualizar_botones() -> void:
	var hay := _hay_agente()
	_b_entrenar.disabled = _ocupado
	_b_pausar.disabled = not _entrenando
	_b_detener.disabled = not _entrenando
	_b_evaluar.disabled = _ocupado or not hay
	_b_volver.disabled = _ocupado
	_b_jugar.disabled = _ocupado or not hay
	_b_jugar.text = "Play against this agent" if hay \
			else "Play against this agent (train first)"


func _actualizar_coste() -> void:
	if _label_coste == null:
		return
	var e := cfg.estimacion()
	if int(e["episodios"]) <= 0:
		_label_coste.text = "Select at least one curriculum stage."
		return
	var v := cfg.velocidad()
	_label_coste.text = "%d episodes = %d stages x %d gen x %d individuals x %d.  Upper bound ~%.0f min.  At x%d, 1 real s = %d s of game time%s" \
			% [int(e["episodios"]), int(e["etapas"]), int(e["generaciones"]),
			int(e["poblacion"]), int(e["episodios_ind"]), ceil(float(e["minutos"])),
			v, v, "  (drop to x2-x4 to follow the fight)" if v > 6 else ""]


func _escribir(linea: String) -> void:
	if _log != null:
		_log.append_text(linea + "\n")


func _jugar() -> void:
	get_tree().change_scene_to_file("res://game/level_01.tscn")


## Saves the genome WITH the heuristics and parameters that produced it. A
## bare weight vector says nothing six weeks later.
func _guardar_genoma(mejor: Genome, curriculum: Array, curva: Array) -> bool:
	var etapas: Array = []
	for e in curriculum:
		etapas.append(str(e.get("name", "")))
	var f := FileAccess.open(RUTA_GENOMA, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({
		"genoma": mejor.to_dict(),
		"pesos_fitness": cfg.pesos.to_dict(),
		"config_ga": cfg.ga.to_dict(),
		# The layers go separately because GAConfig.to_dict() only stores the topology
		# as text for the CSV. Without them, an agent trained with another network would
		# load with a number of weights different from what the match expects.
		"capas_ocultas": cfg.ga.hidden_layers,
		"etapas": etapas,
		"semilla": cfg.semilla(),
		"segundos_por_episodio": cfg.segundos_episodio(),
		"episodios_simulados": m.episodios_totales,
		"ticks_simulados": m.ticks_totales,
		"segundos_entrenando": m.segundos(),
		"mejor_historico": m.mejor_historico,
		"curva_convergencia": curva,
	}, "\t"))
	f.close()
	return true


# =============================================================================
# Drawn panels
# =============================================================================

## Grid of cards with the run's metrics. Everything it shows comes
## from TrainingMetrics, which only accumulates episodes that really happened.
class PanelMetricas extends Control:
	var m: TrainingMetrics

	func _draw() -> void:
		UI.caja_dibujada(self, Rect2(Vector2.ZERO, size), UI.PANEL, UI.BORDE)
		UI.texto_dibujado(self, Vector2(10, 15), "RUN METRICS",
				UI.T_PEQUENO, UI.ACENTO)
		if m == null:
			return

		var tarjetas := [
			["Stage", "%d/%d" % [m.etapa_indice + 1, maxi(1, m.etapas_totales)], UI.TEXTO],
			["Generation", "%d/%d" % [m.generacion + 1, maxi(1, m.generaciones_por_etapa)], UI.TEXTO],
			["Episodes", str(m.episodios_totales), UI.TEXTO],
			["Simulated steps", _corto(m.ticks_totales), UI.TEXTO],
			["Best fitness", "%.2f" % m.mejor_actual, UI.EXITO],
			["Mean fitness", "%.2f" % m.medio_actual, UI.ACENTO],
			["All-time best", ("-" if m.mejor_historico == -INF
					else "%.2f" % m.mejor_historico), UI.EXITO],
			["Success rate", "%.0f%%" % (m.tasa_victoria * 100.0), UI.VIOLETA],
			["Agent kills", str(m.kills_totales), UI.TEXTO],
			["Time", UI.reloj(m.segundos()), UI.TEXTO],
			["Episodes/s", "%.1f" % m.episodios_por_segundo(), UI.TENUE],
			["Status", m.nombre_estado(), m.color_estado()],
		]

		var cols := 2
		var ancho := (size.x - 20.0) / float(cols)
		for i in tarjetas.size():
			var fila := i / cols
			var c := i % cols
			var x := 10.0 + c * ancho
			var y := 30.0 + fila * 26.0
			if y + 22.0 > size.y:
				break
			UI.texto_dibujado(self, Vector2(x, y + 9), str(tarjetas[i][0]),
					UI.T_MICRO, UI.TENUE)
			UI.texto_dibujado(self, Vector2(x, y + 21), str(tarjetas[i][1]),
					UI.T_CUERPO, tarjetas[i][2])

		if m.mejor_historico != -INF:
			UI.texto_dibujado(self, Vector2(size.x - 10, size.y - 6),
					"best at: " + m.mejor_historico_en, UI.T_MICRO, UI.APAGADO,
					HORIZONTAL_ALIGNMENT_RIGHT)

	func _corto(n: int) -> String:
		if n >= 1_000_000:
			return "%.1fM" % (float(n) / 1_000_000.0)
		if n >= 1000:
			return "%.1fk" % (float(n) / 1000.0)
		return str(n)


## What the agent spends its decisions on. It is the qualitative reading: an agent
## with good fitness that spends 90% of the time fleeing did not learn to fight,
## it learned to survive, and that only shows here.
class PanelAcciones extends Control:
	var m: TrainingMetrics

	func _draw() -> void:
		UI.caja_dibujada(self, Rect2(Vector2.ZERO, size), UI.PANEL, UI.BORDE)
		UI.texto_dibujado(self, Vector2(10, 15), "WHAT THE AGENT DECIDES",
				UI.T_PEQUENO, UI.ACENTO)
		if m == null or m.acciones.is_empty():
			UI.texto_dibujado(self, Vector2(size.x * 0.5, size.y * 0.55),
					"no data yet", UI.T_PEQUENO, UI.APAGADO,
					HORIZONTAL_ALIGNMENT_CENTER)
			return
		var y := 26.0
		for nombre in AgentActions.NAMES:
			if y + 12.0 > size.y:
				break
			var v := float(m.acciones.get(nombre, 0.0))
			UI.texto_dibujado(self, Vector2(10, y + 8), str(nombre), UI.T_MICRO, UI.TENUE)
			var bx := 86.0
			var bw: float = size.x - bx - 44.0
			draw_rect(Rect2(Vector2(bx, y), Vector2(bw, 9.0)), Color(0.16, 0.16, 0.21))
			draw_rect(Rect2(Vector2(bx, y), Vector2(bw * clampf(v, 0.0, 1.0), 9.0)),
					UI.ACENTO)
			UI.texto_dibujado(self, Vector2(size.x - 10, y + 8),
					"%d%%" % int(round(v * 100.0)), UI.T_MICRO, UI.TEXTO,
					HORIZONTAL_ALIGNMENT_RIGHT)
			y += 13.0
