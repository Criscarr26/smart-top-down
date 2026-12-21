extends Node2D
## Playable match. Sets up an Arena in interactive mode with the human player
## against the three FSM enemy types and the trained agent.
##
## It uses EXACTLY the same Arena as the benchmark; the only difference is
## `interactive = true` (which turns on drawing) and that the "player" side is
## taken by a person instead of the bot.
##
## Everything in this file -- HUD, minimap, camera shake, damage numbers,
## pause and results screen -- is presentation built ON TOP OF
## the Arena, not inside it. The sweep does not instance this node, so none of this
## can change a single row of the Excel file.

## Change it in the inspector to play levels 2 and 3, or the validation one.
@export_enum("level_01", "level_02", "level_03", "validation")
var level_name: String = "level_01"

## Wave mode: enemies arrive in growing batches, with score, kill
## streak and high score. It is the default mode. With false the map is played
## as a closed scenario, which is how it was before and is still useful for
## trying a specific composition.
@export var modo_oleadas: bool = true

@export var enemies_type_a: int = 2
@export var enemies_type_b: int = 1
@export var enemies_type_c: int = 1
@export var enemies_type_d: int = 0
## Trained agents that go along with the enemies. They load the genome from
## `res://results/genomas/` if it exists; if not, they start with random weights.
@export var trained_agents: int = 1

## The agent the player trains from the menu overrides the one the
## project ships: otherwise training a better one would change nothing that is played.
const GENOME_USER := "user://genoma_entrenado.json"
const GENOME_BUNDLED := "res://results/genoma_base_base.json"

## Local aliases for the UI palette. They are not new colors: they exist only so
## the code below reads well, and changing the palette is still a matter of touching a
## single file.
const TEXTO := UI.TEXTO
const TENUE := UI.TENUE
const ACENTO := UI.ACENTO
const VERDE := UI.EXITO
const ROJO := UI.PELIGRO

var arena: Arena
## Configuration the loaded genome was trained with. It matters: the topology
## decides how many weights the network has, and the thresholding decides how the agent
## turns the output into an action. Playing with a different one would be playing against an
## agent that is not the one that was trained.
var _agent_config: GAConfig = ExperimentMatrix.baseline()

var puntuacion := ScoreSystem.new()
var oleadas: WaveDirector
var perfil := PlayerProfile.cargar()
## Announcements in progress: [{texto, color, ticks}]. The HUD draws them.
var avisos: Array = []

var _efectos: Effects
var _camera: Camera2D
var _hud: Hud
var _pausa: Control
var _resultado: Control
var _fade: ColorRect
## Camera shake intensity, in pixels. It decays on its own.
var _sacudida: float = 0.0
var _terminado: bool = false


func _ready() -> void:
	# The pause and the fade have to respond while the tree is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	Audio.enabled = true
	_build_arena()
	_build_camera()
	_build_efectos()
	_build_hud()
	_conectar_actores()
	_build_progresion()
	if not AssetLibrary.has_art():
		print("[Level] No generated art. Run:")
		print("        python tools/generate_sprites.py")
		print("        python tools/generate_sfx.py")


## Breaks the arena's reference cycles when leaving the level.
##
## GDScript does not collect cycles, and an Enemy points to its StateMachine, which points to
## each EnemyState, which points back to the Enemy. In the sweep this made
## memory grow without limit; here the effect is slower but identical:
## restarting the level with R twenty times leaves twenty whole arenas in memory.
func _exit_tree() -> void:
	if arena != null and is_instance_valid(arena):
		arena.dispose()


func _build_arena() -> void:
	var spec := ArenaSpec.create("jugable", "Playable match")
	spec.level_name = level_name
	spec.opponent_kind = ArenaSpec.Opponent.HUMAN
	spec.agent_count = trained_agents
	# The genome first: reading it also tells which configuration it was
	# trained with, and that is the one the spec has to carry.
	spec.agent_genome = _load_genome()
	spec.ga_config = _agent_config
	# In the playable match ALL enemies go after the player: the trained
	# agent is one more enemy, not the FSM enemies' rival.
	spec.fsm_opposes_agent = false
	if modo_oleadas:
		# In wave mode the arena starts empty: the director brings the enemies.
		# And it cannot end on "enemy side eliminated", because between one wave
		# and the next that side is legitimately empty.
		spec.finish_on_side_wipe = false
	else:
		if enemies_type_a > 0:
			spec.with_enemies("A", enemies_type_a)
		if enemies_type_b > 0:
			spec.with_enemies("B", enemies_type_b)
		if enemies_type_c > 0:
			spec.with_enemies("C", enemies_type_c)
		if enemies_type_d > 0:
			spec.with_enemies("D", enemies_type_d)
	spec.seed = int(Time.get_unix_time_from_system())
	spec.max_ticks = 999_999   # no time limit when a person is playing

	arena = Arena.new()
	add_child(arena)
	arena.episode_finished.connect(_on_episode_finished)
	arena.setup(spec, true)


## Hooks each actor to the effects. Called after setup() and again after
## each wave, because new enemies spawn mid-match. It is
## idempotent: reconnecting an already connected signal would be an error in Godot.
func _conectar_actores() -> void:
	for a in arena.actors:
		var actor := a as Actor
		if not actor.damaged.is_connected(_on_damaged):
			actor.damaged.connect(_on_damaged)
		if not actor.died.is_connected(_on_died):
			actor.died.connect(_on_died)


func _on_damaged(actor: Actor, applied: float, blocked: float) -> void:
	if _efectos == null:
		return
	var es_jugador := actor is Player
	if blocked > 1.0:
		_efectos.numero(actor.global_position, "%d" % roundi(blocked), ACENTO)
		_efectos.impacto(actor.global_position, 6, Color(0.4, 0.7, 1.0))
	if applied >= 1.0:
		_efectos.numero(actor.global_position, "%d" % roundi(applied),
				ROJO if es_jugador else Color(1.0, 0.85, 0.35))
		_efectos.impacto(actor.global_position, 8,
				Color(0.95, 0.35, 0.35) if es_jugador else Color(0.95, 0.75, 0.35))
	# Only shakes when the player gets hit. Shaking on every hit on the map
	# turns a skirmish into an unreadable earthquake.
	if es_jugador and applied >= 1.0:
		_sacudida = minf(11.0, _sacudida + 2.0 + applied * 0.18)
		puntuacion.registrar_dano(applied)


func _on_died(actor: Actor, killer: Actor) -> void:
	if _efectos != null:
		_efectos.muerte(actor.global_position, actor.body_color)
	_sacudida = minf(13.0, _sacudida + (9.0 if actor is Player else 4.0))

	# Only the player's kills score: those from spikes or friendly fire are not
	# their doing, and counting them would turn "waiting" into a strategy.
	if killer is Player and actor.team == Actor.Team.ENEMY:
		var tipo := "AGENT" if actor is AgentEnemy else ""
		if actor is Enemy:
			tipo = (actor as Enemy).profile.type_id
		var ganados := puntuacion.registrar_baja(tipo)
		if _efectos != null:
			_efectos.numero(actor.global_position + Vector2(0, -14),
					"+%d" % ganados, UI.AVISO)


# =============================================================================
# Progression: score, waves and high score
# =============================================================================

func _build_progresion() -> void:
	puntuacion.evento.connect(_anunciar)
	if not modo_oleadas:
		return
	oleadas = WaveDirector.new(arena)
	oleadas.oleada_empezo.connect(func(numero: int, comp: Dictionary) -> void:
			# The wave's enemies have just spawned: they have to be hooked to
			# the effects and the score like the rest.
			_conectar_actores()
			_anunciar("WAVE %d    %s" % [numero, WaveDirector.describir(comp)], UI.ACENTO)
			Audio.play("alert", Vector2.ZERO))
	oleadas.oleada_limpiada.connect(_al_limpiar_oleada)
	oleadas.empezar()


func _al_limpiar_oleada(numero: int) -> void:
	var p := _jugador()
	var precision := 0.0
	if p != null and p.melee_swings > 0:
		precision = float(p.melee_hits) / float(p.melee_swings)
	puntuacion.cerrar_oleada(precision)
	_anunciar("WAVE %d CLEARED" % numero, UI.EXITO)
	# A real breather: restores some shield between waves. Without this, a bad
	# run in wave 3 dooms the whole match with no way to come back.
	if p != null and p.alive:
		p.shield = minf(p.max_shield, p.shield + 35.0)


## HUD announcement queue. Shown one at a time so they do not overlap.
func _anunciar(texto: String, color: Color) -> void:
	avisos.append({"texto": texto, "color": color, "ticks": 150})
	while avisos.size() > 4:
		avisos.pop_front()


func _build_efectos() -> void:
	_efectos = Effects.new()
	add_child(_efectos)


## Loads the agent to use: first the one the player trained from the
## menu, and if there is none, the one the benchmark sweep left.
func _load_genome() -> Genome:
	var propio := _read_genome(GENOME_USER)
	if propio != null:
		return propio
	var incluido := _read_genome(GENOME_BUNDLED)
	if incluido == null:
		print("[Level] No trained genome. The agent will start with random weights.")
		print("        Train it from the main menu, or run the benchmark.")
	return incluido


## Accepts both file shapes: the plain JSON the benchmark writes
## ({params, fitness, stats}) and the training screen's wrapper,
## which also stores the configuration it was trained with.
func _read_genome(path: String) -> Genome:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		push_warning("[Level] Unreadable genome in %s" % path)
		return null

	var d: Dictionary = parsed
	var crudo: Dictionary = d
	# The configuration is built in a local variable and only adopted if the
	# genome turns out valid: if it were written to _agent_config here, an
	# incompatible file would leave its topology set and also break the fallback.
	var config := ExperimentMatrix.baseline()
	if d.get("genoma") is Dictionary:
		crudo = d["genoma"]
		if d.get("config_ga") is Dictionary:
			var bruto: Dictionary = (d["config_ga"] as Dictionary).duplicate()
			if d.get("capas_ocultas") is Array:
				bruto["capas_ocultas"] = d["capas_ocultas"]
			config = GAConfig.from_dict(bruto)

	var genome := Genome.from_dict(crudo)
	# A genome from another topology has a different number of weights, and Arena would
	# silently discard it and use random weights: the agent would look
	# trained without being so. Better to say it.
	var esperado := NeuralNetwork.new(config.topology()).param_count()
	if genome.size() != esperado:
		push_warning("[Level] %s has %d weights and the network expects %d; ignored."
				% [path, genome.size(), esperado])
		print("[Level] Incompatible genome in %s (%d weights, expected %d)."
				% [path, genome.size(), esperado])
		return null

	_agent_config = config
	print("[Level] Agent loaded from %s (fitness %.2f, topology %s)"
			% [path, genome.fitness,
			"-".join(config.topology().map(func(v: int) -> String: return str(v)))])
	return genome


func _build_camera() -> void:
	_camera = Camera2D.new()
	_camera.zoom = Vector2(1.6, 1.6)
	# Smoothing: hard following is dizzying in a fast top-down game.
	_camera.position_smoothing_enabled = true
	_camera.position_smoothing_speed = 8.0
	# Limits at the level edge: without this, when you hug a corner the camera
	# frames half the level and half gray void.
	var size := arena.world_size()
	_camera.limit_left = 0
	_camera.limit_top = 0
	_camera.limit_right = int(size.x)
	_camera.limit_bottom = int(size.y)
	add_child(_camera)
	_camera.make_current()


# =============================================================================
# Interface
# =============================================================================

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)

	_hud = Hud.new()
	_hud.nivel = self
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_hud)

	_pausa = _panel_pausa()
	layer.add_child(_pausa)

	_resultado = Control.new()
	_resultado.set_anchors_preset(Control.PRESET_FULL_RECT)
	_resultado.visible = false
	layer.add_child(_resultado)

	# The fade goes last so it stays above everything.
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 1)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_fade)
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 0.0, 0.45)


func _fondo_oscuro(padre: Control) -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.04, 0.07, 0.82)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	padre.add_child(bg)


func _panel_pausa() -> Control:
	var raiz := Control.new()
	raiz.set_anchors_preset(Control.PRESET_FULL_RECT)
	raiz.visible = false
	raiz.process_mode = Node.PROCESS_MODE_ALWAYS
	_fondo_oscuro(raiz)

	var caja := VBoxContainer.new()
	caja.set_anchors_preset(Control.PRESET_CENTER)
	caja.grow_horizontal = Control.GROW_DIRECTION_BOTH
	caja.grow_vertical = Control.GROW_DIRECTION_BOTH
	caja.custom_minimum_size = Vector2(320, 0)
	caja.add_theme_constant_override("separation", 10)
	raiz.add_child(caja)

	caja.add_child(_etiqueta("PAUSED", 30, ACENTO, HORIZONTAL_ALIGNMENT_CENTER))
	caja.add_child(_etiqueta("Esc to continue", 12, TENUE, HORIZONTAL_ALIGNMENT_CENTER))
	caja.add_child(HSeparator.new())
	caja.add_child(_boton("Continue", func() -> void: _alternar_pausa()))
	caja.add_child(_boton("Restart level", func() -> void: _reiniciar()))
	caja.add_child(_boton("Back to menu", func() -> void: _ir_al_menu()))
	return raiz


func _etiqueta(t: String, tam: int, color: Color,
		alineacion: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", tam)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = alineacion
	return l


func _boton(t: String, accion: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(0, 36)
	b.process_mode = Node.PROCESS_MODE_ALWAYS
	b.pressed.connect(accion)
	return b


## End-of-match screen with a breakdown of what the player did. The
## numbers come from the same Actor counters that feed the agent's fitness,
## so whoever plays sees exactly the quantities the AI is
## trained on.
func _mostrar_resultado(gano: bool) -> void:
	for c in _resultado.get_children():
		c.queue_free()
	_fondo_oscuro(_resultado)

	var caja := VBoxContainer.new()
	caja.set_anchors_preset(Control.PRESET_CENTER)
	caja.grow_horizontal = Control.GROW_DIRECTION_BOTH
	caja.grow_vertical = Control.GROW_DIRECTION_BOTH
	caja.custom_minimum_size = Vector2(400, 0)
	caja.add_theme_constant_override("separation", 8)
	_resultado.add_child(caja)

	var p := _jugador()
	var segundos := float(arena.tick) / float(GameConfig.TICKS_PER_SECOND)
	var oleada_alcanzada: int = oleadas.oleada if oleadas != null else 0
	var record_previo := perfil.record_de(level_name)
	var batido := perfil.registrar_partida(level_name, puntuacion.puntos,
			oleada_alcanzada, puntuacion.bajas, puntuacion.combo_maximo, segundos)

	var titulo := "LEVEL CLEARED" if gano else "YOU DIED"
	if modo_oleadas:
		titulo = "YOU FELL IN WAVE %d" % oleada_alcanzada if not gano else "CLEARED"
	caja.add_child(_etiqueta(titulo, 34, VERDE if gano else ROJO,
			HORIZONTAL_ALIGNMENT_CENTER))
	if modo_oleadas:
		caja.add_child(_etiqueta("%d POINTS" % puntuacion.puntos, 26,
				ACENTO, HORIZONTAL_ALIGNMENT_CENTER))
		if batido:
			caja.add_child(_etiqueta("NEW HIGH SCORE  (was %d)"
					% int(record_previo.get("puntos", 0)), 14, VERDE,
					HORIZONTAL_ALIGNMENT_CENTER))
		else:
			caja.add_child(_etiqueta("level high score: %d"
					% int(record_previo.get("puntos", 0)), 12, TENUE,
					HORIZONTAL_ALIGNMENT_CENTER))
	caja.add_child(HSeparator.new())
	var rejilla := GridContainer.new()
	rejilla.columns = 2
	rejilla.add_theme_constant_override("h_separation", 24)
	rejilla.add_theme_constant_override("v_separation", 4)
	caja.add_child(rejilla)

	var punteria := 0.0
	if p != null and p.melee_swings > 0:
		punteria = 100.0 * float(p.melee_hits) / float(p.melee_swings)
	for fila in [
		["Time", "%.1f s" % segundos],
		["Waves cleared", "%d" % maxi(0, oleada_alcanzada - 1)],
		["Longest streak", "x%d" % puntuacion.combo_maximo],
		["Enemies killed", "%d" % (p.kills if p != null else 0)],
		["Damage dealt", "%.0f" % (p.damage_dealt if p != null else 0.0)],
		["Damage taken", "%.0f" % (p.damage_taken if p != null else 0.0)],
		["Damage blocked", "%.0f" % (p.damage_blocked if p != null else 0.0)],
		["Hits landed", "%d of %d (%.0f%%)" % [
			p.melee_hits if p != null else 0,
			p.melee_swings if p != null else 0, punteria]],
		["Shots", "%d" % (p.shots_fired if p != null else 0)],
		["Potions used", "%d" % (p.potions_used if p != null else 0)],
	]:
		rejilla.add_child(_etiqueta(str(fila[0]), 13, TENUE))
		rejilla.add_child(_etiqueta(str(fila[1]), 13, TEXTO))

	caja.add_child(HSeparator.new())
	caja.add_child(_boton("Restart (R)", func() -> void: _reiniciar()))
	caja.add_child(_boton("Back to menu (Esc)", func() -> void: _ir_al_menu()))
	_resultado.visible = true


# =============================================================================
# Presentation loop
# =============================================================================

## One simulation tick. It runs at the same rate as Arena.step(), so
## the combo window and the countdown between waves are measured in ticks like
## everything else, and do not depend on frames per second.
func _physics_process(_delta: float) -> void:
	if _terminado or get_tree().paused or arena == null or not arena.running:
		return
	puntuacion.tick()
	for i in range(avisos.size() - 1, -1, -1):
		var aviso: Dictionary = avisos[i]
		aviso["ticks"] = int(aviso["ticks"]) - 1
		if int(aviso["ticks"]) <= 0:
			avisos.remove_at(i)
	if oleadas != null:
		var p := _jugador()
		oleadas.tick(p.global_position if p != null else Vector2.ZERO)


func _process(delta: float) -> void:
	_procesar_entrada()

	var player := _jugador()
	if _camera != null:
		if player != null:
			_camera.global_position = player.global_position
		# Shake: a random offset that decays. It is applied to the offset and not
		# to the position so it does not fight the follow smoothing.
		if _sacudida > 0.01:
			_sacudida = maxf(0.0, _sacudida - delta * 26.0)
			_camera.offset = Vector2(randf_range(-_sacudida, _sacudida),
					randf_range(-_sacudida, _sacudida))
		elif _camera.offset != Vector2.ZERO:
			_camera.offset = Vector2.ZERO

	if _hud != null:
		_hud.queue_redraw()


func _procesar_entrada() -> void:
	if Input.is_action_just_pressed("pause_game"):
		if _terminado:
			_ir_al_menu()
		else:
			_alternar_pausa()
		return
	if Input.is_action_just_pressed("restart_level"):
		_reiniciar()
		return
	if Input.is_action_just_pressed("toggle_debug"):
		Enemy.debug_draw = not Enemy.debug_draw


func _alternar_pausa() -> void:
	if _terminado:
		return
	var pausado := not get_tree().paused
	get_tree().paused = pausado
	_pausa.visible = pausado


func _reiniciar() -> void:
	get_tree().paused = false
	_transicion(func() -> void: get_tree().reload_current_scene())


func _ir_al_menu() -> void:
	get_tree().paused = false
	_transicion(func() -> void:
			get_tree().change_scene_to_file("res://game/main_menu.tscn"))


## Fades to black and then changes scene. A hard cut between the level and the
## menu is what makes a game look cheapest.
func _transicion(accion: Callable) -> void:
	if _fade == null:
		accion.call()
		return
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.28)
	tw.tween_callback(accion)


func _jugador() -> Player:
	if arena == null:
		return null
	for a in arena.actors:
		if a is Player:
			return a as Player
	return null


func enemigos_vivos() -> int:
	if arena == null:
		return 0
	var n := 0
	for a in arena.actors:
		var actor := a as Actor
		if actor.alive and actor.team == Actor.Team.ENEMY:
			n += 1
	return n


func enemigos_totales() -> int:
	if arena == null:
		return 0
	var n := 0
	for a in arena.actors:
		if (a as Actor).team == Actor.Team.ENEMY:
			n += 1
	return n


func _on_episode_finished(result: Dictionary) -> void:
	_terminado = true
	var gano := str(result.get("motivo_fin", "")) == "bando_enemigo_eliminado"
	# A breather before the panel: if it appears on the same frame the
	# last enemy dies, it covers the explosion the player just caused.
	var t := get_tree().create_timer(0.9, true, false, true)
	t.timeout.connect(func() -> void: _mostrar_resultado(gano))


# =============================================================================
# HUD
# =============================================================================

## Bars, counters and minimap, drawn in a single _draw.
##
## A HUD made of Control nodes (a bar = a background ColorRect + a fill
## one + a Label) is eight nodes that have to be kept in sync every
## frame. Drawing it is less code and cannot get out of sync.
class Hud extends Control:
	const TEXTO := UI.TEXTO
	const TENUE := UI.TENUE
	const FONDO := Color(0.06, 0.06, 0.09, 0.72)
	const BORDE := Color(0.30, 0.30, 0.38, 0.9)

	const MARGEN := 14.0
	## Compact on purpose. The first version measured 256x96 and ate the
	## corner: in a top-down game what you need to watch is the field, not the HUD. The
	## bars give the peripheral reading (color and length) and the exact number
	## is the backup, not the other way around.
	const ANCHO_BARRA := 132.0
	const MINIMAPA := Vector2(150.0, 100.0)

	var nivel                     # the Level that owns the HUD

	func _draw() -> void:
		if nivel == null or nivel.arena == null:
			return
		var p: Player = nivel._jugador()
		_panel_jugador(p)
		_panel_enemigos()
		_panel_puntuacion()
		_avisos()
		_minimapa()
		_ayuda()

	## Score at the top center, with the streak below. It is centered and large
	## because it is the only figure the player looks at while fighting.
	func _panel_puntuacion() -> void:
		if not nivel.modo_oleadas:
			return
		var s: ScoreSystem = nivel.puntuacion
		var cx := size.x * 0.5
		UI.texto_dibujado(self, Vector2(cx, MARGEN + 26.0), str(s.puntos), 30,
				TEXTO, HORIZONTAL_ALIGNMENT_CENTER)
		var record := int(nivel.perfil.record_de(nivel.level_name).get("puntos", 0))
		if record > 0:
			UI.texto_dibujado(self, Vector2(cx, MARGEN + 40.0), "best %d" % record,
					UI.T_MICRO, UI.APAGADO, HORIZONTAL_ALIGNMENT_CENTER)

		if s.combo >= 2:
			# The bar empties with the combo window: it is a visible clock that
			# pushes you to go for the next one instead of waiting for them to come.
			var w := 150.0
			var x := cx - w * 0.5
			var y := MARGEN + 50.0
			UI.texto_dibujado(self, Vector2(cx, y - 2.0), "STREAK x%d   (x%.2f)"
					% [s.combo, s.multiplicador()], UI.T_PEQUENO, UI.AVISO,
					HORIZONTAL_ALIGNMENT_CENTER)
			draw_rect(Rect2(Vector2(x, y + 3.0), Vector2(w, 4.0)), Color(0.18, 0.18, 0.22))
			draw_rect(Rect2(Vector2(x, y + 3.0), Vector2(w * s.fraccion_combo(), 4.0)),
					UI.AVISO)

	## Announcements stacked under the score. They fade as their ticks run out.
	func _avisos() -> void:
		var y := size.y * 0.30
		for a in nivel.avisos:
			var t: float = clampf(float(a["ticks"]) / 150.0, 0.0, 1.0)
			var c: Color = a["color"]
			c.a = clampf(t * 2.2, 0.0, 1.0)
			UI.texto_dibujado(self, Vector2(size.x * 0.5, y), str(a["texto"]),
					UI.T_SECCION, c, HORIZONTAL_ALIGNMENT_CENTER)
			y += 20.0

	func _caja(rect: Rect2) -> void:
		draw_rect(rect, FONDO)
		draw_rect(rect, BORDE, false, 1.0)

	## Bare bar: no label or number inside. The text goes outside and only
	## where it adds something, which is what lets the panel be a third of the size.
	func _barra(pos: Vector2, ancho: float, alto: float, fraccion: float,
			color: Color) -> void:
		draw_rect(Rect2(pos, Vector2(ancho, alto)), Color(0.16, 0.16, 0.20))
		draw_rect(Rect2(pos, Vector2(ancho * clampf(fraccion, 0.0, 1.0), alto)), color)

	func _panel_jugador(p: Player) -> void:
		if p == null:
			return
		var alto := 42.0
		_caja(Rect2(Vector2(MARGEN, MARGEN), Vector2(ANCHO_BARRA + 16.0, alto)))
		var x := MARGEN + 8.0
		var y := MARGEN + 8.0
		var fuente := ThemeDB.fallback_font

		# Red when health is low: the peripheral reading matters more than the
		# exact number when there are six enemies on top of you.
		var color_vida := Color(0.30, 0.85, 0.40)
		if p.health_fraction() < 0.3:
			color_vida = Color(0.95, 0.30, 0.30)
		elif p.health_fraction() < 0.6:
			color_vida = Color(0.95, 0.75, 0.30)
		_barra(Vector2(x, y), ANCHO_BARRA, 9.0, p.health_fraction(), color_vida)
		draw_string(fuente, Vector2(x + ANCHO_BARRA - 3, y + 8), "%d" % roundi(p.health),
				HORIZONTAL_ALIGNMENT_RIGHT, -1, 9, Color(1, 1, 1, 0.9))
		y += 12.0

		var color_escudo := Color(0.35, 0.65, 1.0)
		if p.is_shield_broken():
			color_escudo = Color(0.65, 0.30, 0.30)
		_barra(Vector2(x, y), ANCHO_BARRA, 6.0, p.shield_fraction(), color_escudo)
		if p.is_shield_broken():
			draw_string(fuente, Vector2(x + ANCHO_BARRA - 3, y + 6), "BROKEN",
					HORIZONTAL_ALIGNMENT_RIGHT, -1, 8, Color(1, 0.75, 0.75, 0.95))
		y += 9.0

		# The dash is only drawn while recharging: when it is ready there is
		# nothing to report, and a permanently full bar is noise.
		var listo := p.dash_ready_fraction() >= 1.0
		if not listo:
			_barra(Vector2(x, y), ANCHO_BARRA, 4.0, p.dash_ready_fraction(),
					Color(0.30, 0.45, 0.55))
		else:
			_barra(Vector2(x, y), ANCHO_BARRA, 4.0, 1.0, Color(0.55, 0.95, 1.0))
		y += 8.0

		# Potions as dots. Only the ones held are drawn plus one empty one for
		# reference; five permanent slots took up space to say nothing.
		var puntos: int = maxi(1, mini(5, p.potions + 1))
		for i in puntos:
			var c := Color(0.45, 0.9, 0.55) if i < p.potions else Color(0.24, 0.24, 0.29)
			draw_rect(Rect2(Vector2(x + i * 9.0, y), Vector2(6, 6)), c)

	func _panel_enemigos() -> void:
		var fuente := ThemeDB.fallback_font
		var ancho := 168.0
		var rect := Rect2(Vector2(size.x - MARGEN - ancho, MARGEN), Vector2(ancho, 52.0))
		_caja(rect)
		var vivos: int = nivel.enemigos_vivos()
		var total: int = nivel.enemigos_totales()
		var titulo := "ENEMIES"
		if nivel.oleadas != null:
			titulo = "WAVE %d" % nivel.oleadas.oleada
			total = nivel.oleadas.total_de_la_oleada()
			vivos = nivel.oleadas.vivos()
		draw_string(fuente, rect.position + Vector2(10, 20), titulo,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, TENUE)
		draw_string(fuente, rect.position + Vector2(ancho - 10, 22),
				"%d / %d" % [vivos, total], HORIZONTAL_ALIGNMENT_RIGHT, -1, 17,
				TEXTO if vivos > 0 else Color(0.45, 0.92, 0.55))
		var segundos := float(nivel.arena.tick) / float(GameConfig.TICKS_PER_SECOND)
		draw_string(fuente, rect.position + Vector2(10, 42), "TIME",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, TENUE)
		draw_string(fuente, rect.position + Vector2(ancho - 10, 42),
				"%d:%02d" % [int(segundos) / 60, int(segundos) % 60],
				HORIZONTAL_ALIGNMENT_RIGHT, -1, 13, TEXTO)

	## Level map to scale with one dot per actor. In a top-down game with
	## enemies shooting from off camera, knowing where the fire comes from
	## is the difference between dying and taking cover.
	func _minimapa() -> void:
		var data: LevelData = nivel.arena.data
		if data == null:
			return
		var origen := Vector2(size.x - MARGEN - MINIMAPA.x, size.y - MARGEN - MINIMAPA.y)
		_caja(Rect2(origen - Vector2(4, 4), MINIMAPA + Vector2(8, 8)))

		var mundo := Vector2(data.width, data.height) * GameConfig.CELL_SIZE
		var escala: float = minf(MINIMAPA.x / mundo.x, MINIMAPA.y / mundo.y)
		var desfase := origen + (MINIMAPA - mundo * escala) * 0.5
		draw_rect(Rect2(desfase, mundo * escala), Color(0.13, 0.13, 0.17))

		for r in data.wall_runs():
			var run: Rect2i = r
			draw_rect(Rect2(desfase + Vector2(run.position) * GameConfig.CELL_SIZE * escala,
					Vector2(run.size) * GameConfig.CELL_SIZE * escala),
					Color(0.34, 0.32, 0.42))

		for s in nivel.arena.spikes:
			draw_circle(desfase + (s as Node2D).global_position * escala, 1.6,
					Color(0.85, 0.35, 0.35, 0.75))
		for pot in nivel.arena.potions:
			if (pot as Potion).available:
				draw_circle(desfase + (pot as Node2D).global_position * escala, 2.0,
						Color(0.45, 0.95, 0.55))

		for a in nivel.arena.actors:
			var actor := a as Actor
			if not actor.alive:
				continue
			var punto := desfase + actor.global_position * escala
			if actor is Player:
				draw_circle(punto, 3.6, Color(0.35, 0.85, 0.95))
				draw_arc(punto, 5.5, 0.0, TAU, 12, Color(0.35, 0.85, 0.95, 0.55), 1.0)
			else:
				draw_circle(punto, 2.6, actor.body_color)

	func _ayuda() -> void:
		draw_string(ThemeDB.fallback_font, Vector2(MARGEN, size.y - MARGEN),
				"Arrows move · mouse aim · left click melee · right click shoot · "
				+ "Space dash · Shift defend · Q potion · R restart · "
				+ "F1 debug · Esc pause",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, TENUE)
