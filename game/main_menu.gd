extends Control
## Main menu. It is the startup scene and the only point from which
## everything is reached: playing, training and viewing high scores.
##
## The interface is built in code, like the HUD and the lab: that way
## there is no .tscn with dozens of Control nodes to open in the editor
## to change a text, and all the styling comes from UI.
##
## It is organized in tabs and not in a single scrolling column because the goal
## is to see at a glance WHAT can be done here. With scrolling, half of
## the options lived below the fold.

const TITULO := "SMART TOP DOWN"
const SUBTITULO := "State-machine enemies, A* pathfinding and an agent trained by a genetic algorithm"

## Genome trained by the player. It takes priority over the one the
## project ships; see Level._read_genome().
const RUTA_GENOMA := "user://genoma_entrenado.json"

const PESTANAS := ["PLAY", "TRAIN", "HIGH SCORES", "CONTROLS"]

const CONTROLES := [
	["Arrows", "Move. There is inertia: speeding up and stopping take effort, and positioning matters"],
	["Mouse", "Aim. The body goes one way and the weapon another"],
	["Left click", "Melee attack in a front arc"],
	["Right click", "Fire a projectile"],
	["Space", "Dash: gets you out of inertia you cannot cancel. It does not attack or defend"],
	["Shift", "Defend: blocks most of the damage, but immobilizes you and uses shield"],
	["Q", "Use a potion from the inventory"],
	["R", "Restart"],
	["F1", "Show the FSM states, radii and lines of sight"],
	["Esc", "Pause"],
]

const ENEMIGOS := [
	[UI.COLOR_A, "Type A", "Chaser. Heavy: it overshoots when braking, and that overshoot is your opening."],
	[UI.COLOR_B, "Type B", "Turret. It does not move, it shoots and raises its guard if you get close."],
	[UI.COLOR_C, "Type C", "Kiter. Light, it changes direction sharply and counterattacks at point-blank range."],
	[UI.COLOR_D, "Type D", "Healer. It heals the others: while it lives, your damage is undone."],
	[UI.COLOR_AGENTE, "Agent", "The trained one. It decides with a neural network, not with rules."],
]

const NIVELES := [
	["level_01", "Open arena", "Pillars and room to circle around. A good place to learn."],
	["level_02", "Rooms", "Corridors and doors: here the enemies' A* matters."],
	["level_03", "Corridors", "Narrow and full of spikes. It punishes moving in a straight line."],
]

var _perfil := PlayerProfile.cargar()
var _contenido: VBoxContainer
var _pestanas: Array = []


func _ready() -> void:
	# The menu must respond even if the tree is paused (you get here from
	# the match, which pauses).
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	Audio.enabled = true
	# Returns the engine to normal speed in case the lab was left abruptly
	# with a high speed-up set.
	Engine.physics_ticks_per_second = GameConfig.TICKS_PER_SECOND
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_construir()


func _construir() -> void:
	var fondo := ColorRect.new()
	fondo.color = UI.FONDO
	fondo.set_anchors_preset(Control.PRESET_FULL_RECT)
	fondo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fondo)

	var margen := MarginContainer.new()
	margen.set_anchors_preset(Control.PRESET_FULL_RECT)
	for lado in ["left", "right"]:
		margen.add_theme_constant_override("margin_" + lado, 44)
	margen.add_theme_constant_override("margin_top", 26)
	margen.add_theme_constant_override("margin_bottom", 22)
	add_child(margen)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UI.ESPACIO)
	margen.add_child(col)

	col.add_child(UI.etiqueta(TITULO, 38, UI.ACENTO))
	col.add_child(UI.parrafo(SUBTITULO, UI.T_CUERPO, UI.TENUE))
	col.add_child(UI.separador())

	var barra := HBoxContainer.new()
	barra.add_theme_constant_override("separation", 6)
	col.add_child(barra)
	for i in PESTANAS.size():
		var b := UI.boton(PESTANAS[i], _ir_a.bind(i), 34, i == 0)
		_pestanas.append(b)
		barra.add_child(b)
	var salir := UI.boton("Quit", func() -> void: get_tree().quit(), 34)
	salir.size_flags_horizontal = Control.SIZE_SHRINK_END
	salir.custom_minimum_size = Vector2(90, 34)
	barra.add_child(salir)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)

	_contenido = VBoxContainer.new()
	_contenido.add_theme_constant_override("separation", UI.ESPACIO)
	_contenido.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_contenido)

	_ir_a(0)


func _ir_a(indice: int) -> void:
	for i in _pestanas.size():
		var b := _pestanas[i] as Button
		# The active tab is painted as the primary button; the rest as secondary.
		b.add_theme_color_override("font_color", UI.FONDO if i == indice else UI.TEXTO)
		b.add_theme_stylebox_override("normal", UI._caja(
				UI.ACENTO if i == indice else UI.PANEL_ALTO,
				UI.ACENTO if i == indice else UI.BORDE))
	for c in _contenido.get_children():
		_contenido.remove_child(c)
		c.queue_free()
	match indice:
		0: _pestana_jugar()
		1: _pestana_entrenar()
		2: _pestana_records()
		3: _pestana_controles()


# =============================================================================
# Tabs
# =============================================================================

func _anadir_panel(col: VBoxContainer) -> void:
	_contenido.add_child(col.get_parent())


func _pestana_jugar() -> void:
	var col := UI.panel("CHOOSE A LEVEL")
	col.add_child(UI.parrafo("Wave mode: enemies arrive in growing batches and "
			+ "each one introduces a new type. Chain kills before the window "
			+ "runs out to multiply your points."))
	var fila := HBoxContainer.new()
	fila.add_theme_constant_override("separation", 10)
	col.add_child(fila)
	for n in NIVELES:
		var tarjeta := VBoxContainer.new()
		tarjeta.add_theme_constant_override("separation", 2)
		tarjeta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tarjeta.add_child(UI.boton(str(n[1]), _jugar.bind(str(n[0])), 46, true))
		tarjeta.add_child(UI.parrafo(str(n[2]), UI.T_MICRO, UI.TENUE))
		var r := _perfil.record_de(str(n[0]))
		if int(r.get("puntos", 0)) > 0:
			tarjeta.add_child(UI.etiqueta("best %d  ·  wave %d"
					% [int(r["puntos"]), int(r["oleada"])], UI.T_MICRO, UI.EXITO))
		fila.add_child(tarjeta)
	_anadir_panel(col)

	var der := UI.panel("WHO YOU ARE UP AGAINST")
	for e in ENEMIGOS:
		var f := HBoxContainer.new()
		f.add_theme_constant_override("separation", 10)
		var punto := ColorRect.new()
		punto.color = e[0]
		punto.custom_minimum_size = Vector2(14, 14)
		punto.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		f.add_child(punto)
		var nombre := UI.etiqueta(str(e[1]), UI.T_CUERPO)
		nombre.custom_minimum_size = Vector2(74, 0)
		f.add_child(nombre)
		f.add_child(UI.parrafo(str(e[2]), UI.T_PEQUENO, UI.TENUE))
		der.add_child(f)
	_anadir_panel(der)


func _pestana_entrenar() -> void:
	var col := UI.panel("TRAINING LAB")
	col.add_child(UI.parrafo("Edit the fitness function and the genetic algorithm "
			+ "parameters, run the same training the benchmark uses "
			+ "and watch what the agent perceives and decides while it learns. When it ends, "
			+ "evaluate it on the 10 scenarios of the validation level."))
	var hay := FileAccess.file_exists(RUTA_GENOMA)
	col.add_child(UI.etiqueta(
			"Right now the levels use YOUR trained agent." if hay
			else "You have not trained one yet: the levels use the one the project ships.",
			UI.T_PEQUENO, UI.EXITO if hay else UI.TENUE))
	col.add_child(UI.boton("Open the lab", func() -> void:
			get_tree().change_scene_to_file("res://game/training_lab.tscn"), 46, true))
	_anadir_panel(col)

	var info := UI.panel("WHAT YOU WILL SEE")
	for linea in [
		"The agent's 7 sensors, with their normalized value, in real time.",
		"The network's 6 outputs and which one wins: the decision, not just the result.",
		"The A* path it is following and where it has been.",
		"Fitness and win rate per generation, with a marker at each stage change.",
		"The run's real episodes, simulated steps, time and throughput.",
	]:
		info.add_child(UI.parrafo("·  " + linea, UI.T_PEQUENO, UI.TENUE))
	_anadir_panel(info)


func _pestana_records() -> void:
	var col := UI.panel("HIGH SCORES BY LEVEL")
	var rejilla := GridContainer.new()
	rejilla.columns = 6
	rejilla.add_theme_constant_override("h_separation", 24)
	rejilla.add_theme_constant_override("v_separation", 5)
	for cab in ["Level", "Points", "Wave", "Kills", "Streak", "Time"]:
		rejilla.add_child(UI.etiqueta(cab, UI.T_PEQUENO, UI.ACENTO))
	for n in NIVELES:
		var r := _perfil.record_de(str(n[0]))
		var hay := int(r.get("puntos", 0)) > 0
		rejilla.add_child(UI.etiqueta(str(n[1]), UI.T_PEQUENO))
		rejilla.add_child(UI.etiqueta(str(int(r.get("puntos", 0))), UI.T_PEQUENO,
				UI.EXITO if hay else UI.APAGADO))
		rejilla.add_child(UI.etiqueta(str(int(r.get("oleada", 0))), UI.T_PEQUENO))
		rejilla.add_child(UI.etiqueta(str(int(r.get("bajas", 0))), UI.T_PEQUENO))
		rejilla.add_child(UI.etiqueta("x%d" % int(r.get("combo", 0)), UI.T_PEQUENO))
		rejilla.add_child(UI.etiqueta(UI.reloj(float(r.get("segundos", 0.0))), UI.T_PEQUENO))
	col.add_child(rejilla)
	_anadir_panel(col)

	var tot := UI.panel("OVERALL")
	var f := HBoxContainer.new()
	f.add_theme_constant_override("separation", 44)
	for par in [["Matches", str(_perfil.partidas)],
			["Kills", str(_perfil.bajas_totales)],
			["Time played", UI.reloj(_perfil.segundos_jugados)]]:
		var c := VBoxContainer.new()
		c.add_theme_constant_override("separation", 0)
		c.add_child(UI.etiqueta(str(par[0]), UI.T_MICRO, UI.TENUE))
		c.add_child(UI.etiqueta(str(par[1]), 22, UI.TEXTO))
		f.add_child(c)
	tot.add_child(f)
	if _perfil.partidas == 0:
		tot.add_child(UI.parrafo("No matches recorded yet.",
				UI.T_PEQUENO, UI.APAGADO))
	_anadir_panel(tot)


func _pestana_controles() -> void:
	var col := UI.panel("CONTROLS")
	var rejilla := GridContainer.new()
	rejilla.columns = 2
	rejilla.add_theme_constant_override("h_separation", 24)
	rejilla.add_theme_constant_override("v_separation", 6)
	for fila in CONTROLES:
		var tecla := UI.etiqueta(str(fila[0]), UI.T_CUERPO, UI.ACENTO)
		tecla.custom_minimum_size = Vector2(112, 0)
		rejilla.add_child(tecla)
		rejilla.add_child(UI.parrafo(str(fila[1]), UI.T_PEQUENO, UI.TEXTO))
	col.add_child(rejilla)
	_anadir_panel(col)


func _jugar(nivel: String) -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file("res://game/%s.tscn" % nivel)
