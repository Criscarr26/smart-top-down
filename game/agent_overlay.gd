class_name AgentOverlay
extends Node2D
## Draws what the agent PERCEIVES and what it DECIDES, on top of the arena.
##
## It is the piece that turns the neural network from a black box into something that can be
## shown. Over each agent it paints:
##   - the 7 sensors as bars, with their name and normalized value
##   - the network's 6 outputs as probability bars, with the chosen one
##     marked
##   - the A* path it is following
##   - the current action above its head
##   - the trail of where it has been
##
## It is all real data read from the agent: `last_inputs` and `last_probs` are
## exactly the vectors that went into and came out of the network in its last
## decision, not a reconstruction.
##
## PRESENTATION ONLY. It lives outside the Arena, is told which agent to watch, and does not
## exist during the sweep.

const MAX_RASTRO := 220
const ANCHO_PANEL := 132.0

## Which layers to show. The interface toggles them.
var mostrar_sensores: bool = true
var mostrar_salidas: bool = true
var mostrar_ruta: bool = true
var mostrar_rastro: bool = true

var agente: AgentEnemy = null
## Arena being observed. When it is set, the overlay hooks itself to the
## first agent it finds; that way whoever uses it does not have to chase the
## agent change in each episode.
var arena: Arena = null

var _rastro: PackedVector2Array = PackedVector2Array()
var _ultimo_registrado: Vector2 = Vector2.INF


func _ready() -> void:
	z_index = 90


func _process(_delta: float) -> void:
	var siguiente: AgentEnemy = null
	if arena != null and is_instance_valid(arena) and not arena.agents.is_empty():
		siguiente = arena.agents[0] as AgentEnemy
	refrescar(siguiente)


## Called every frame from whoever draws the arena.
func refrescar(nuevo_agente: AgentEnemy) -> void:
	if nuevo_agente != agente:
		agente = nuevo_agente
		_rastro = PackedVector2Array()
		_ultimo_registrado = Vector2.INF
	if agente != null and is_instance_valid(agente) and agente.alive:
		var p := agente.global_position
		# It is only stored when it really moves: without this filter, a still
		# agent fills the trail with identical points and erases its own history.
		if _ultimo_registrado == Vector2.INF or p.distance_squared_to(_ultimo_registrado) > 90.0:
			_rastro.append(p)
			_ultimo_registrado = p
			if _rastro.size() > MAX_RASTRO:
				_rastro.remove_at(0)
	queue_redraw()


func limpiar() -> void:
	_rastro = PackedVector2Array()
	_ultimo_registrado = Vector2.INF
	queue_redraw()


func _draw() -> void:
	if agente == null or not is_instance_valid(agente):
		return

	if mostrar_rastro and _rastro.size() >= 2:
		# Gradient by segments: the recent part glows, the old part fades. A flat-colored
		# trail does not say which way it was going.
		for i in range(1, _rastro.size()):
			var t := float(i) / float(_rastro.size())
			draw_line(_rastro[i - 1], _rastro[i],
					Color(UI.COLOR_AGENTE.r, UI.COLOR_AGENTE.g, UI.COLOR_AGENTE.b,
					0.08 + 0.42 * t), 1.0 + 1.4 * t)

	if not agente.alive:
		return

	var origen := agente.global_position

	if mostrar_ruta:
		_dibujar_ruta(origen)

	# Pulse ring: it closes as the next decision approaches.
	var fase := 1.0 - float(agente.ticks_since_decision) / float(AgentEnemy.DECISION_INTERVAL)
	draw_arc(origen, GameConfig.ACTOR_RADIUS + 6.0 + 4.0 * fase, 0.0, TAU, 20,
			Color(UI.COLOR_AGENTE.r, UI.COLOR_AGENTE.g, UI.COLOR_AGENTE.b, 0.25 + 0.35 * fase), 1.5)

	# Current action above the head.
	var accion := AgentActions.name_of(agente.current_action)
	if agente.current_action == Thresholding.NO_ACTION:
		accion = "(no action)"
	UI.texto_dibujado(self, origen + Vector2(0, -GameConfig.ACTOR_RADIUS - 22.0),
			accion, 12, UI.COLOR_AGENTE, HORIZONTAL_ALIGNMENT_CENTER)

	if mostrar_sensores:
		_panel_sensores(origen + Vector2(-ANCHO_PANEL - 26.0, -58.0))
	if mostrar_salidas:
		_panel_salidas(origen + Vector2(26.0, -58.0))


func _dibujar_ruta(origen: Vector2) -> void:
	if agente.pathing == null:
		return
	var puntos := agente.pathing.debug_path()
	if puntos.is_empty():
		return
	var previo := origen
	for punto in puntos:
		draw_line(previo, punto, Color(1.0, 1.0, 1.0, 0.28), 1.0)
		draw_circle(punto, 2.0, Color(1.0, 1.0, 1.0, 0.35))
		previo = punto


func _panel_sensores(esquina: Vector2) -> void:
	var valores := agente.last_inputs
	if valores.size() < AgentSensors.COUNT:
		return
	var alto := 14.0 + AgentSensors.COUNT * 12.0
	UI.caja_dibujada(self, Rect2(esquina, Vector2(ANCHO_PANEL, alto)),
			Color(0.05, 0.05, 0.08, 0.82), Color(UI.ACENTO.r, UI.ACENTO.g, UI.ACENTO.b, 0.35))
	UI.texto_dibujado(self, esquina + Vector2(6, 11), "SENSORS", 9, UI.ACENTO)
	for i in AgentSensors.COUNT:
		var y := esquina.y + 20.0 + i * 12.0
		var v := float(valores[i])
		# The angle comes in [-1, 1]; it is remapped so the bar makes sense.
		var fraccion: float = (v + 1.0) * 0.5 if i == AgentSensors.ANGLE_TO_TARGET else v
		UI.texto_dibujado(self, Vector2(esquina.x + 6, y + 7), AgentSensors.NAMES[i],
				9, UI.TENUE)
		var barra_x := esquina.x + 74.0
		draw_rect(Rect2(Vector2(barra_x, y), Vector2(38.0, 7.0)), Color(0.18, 0.18, 0.23))
		draw_rect(Rect2(Vector2(barra_x, y), Vector2(38.0 * clampf(fraccion, 0.0, 1.0), 7.0)),
				UI.ACENTO)
		UI.texto_dibujado(self, Vector2(esquina.x + ANCHO_PANEL - 4, y + 7),
				"%.2f" % v, 9, UI.TEXTO, HORIZONTAL_ALIGNMENT_RIGHT)


func _panel_salidas(esquina: Vector2) -> void:
	var probs := agente.last_probs
	if probs.size() < AgentActions.COUNT:
		return
	var alto := 14.0 + AgentActions.COUNT * 12.0
	UI.caja_dibujada(self, Rect2(esquina, Vector2(ANCHO_PANEL, alto)),
			Color(0.05, 0.05, 0.08, 0.82), Color(UI.EXITO.r, UI.EXITO.g, UI.EXITO.b, 0.35))
	UI.texto_dibujado(self, esquina + Vector2(6, 11), "NETWORK -> ACTION", 9, UI.EXITO)
	for i in AgentActions.COUNT:
		var y := esquina.y + 20.0 + i * 12.0
		var p := float(probs[i])
		var elegida: bool = i == agente.current_action
		UI.texto_dibujado(self, Vector2(esquina.x + 6, y + 7), AgentActions.NAMES[i],
				9, UI.TEXTO if elegida else UI.TENUE)
		var barra_x := esquina.x + 74.0
		draw_rect(Rect2(Vector2(barra_x, y), Vector2(38.0, 7.0)), Color(0.18, 0.18, 0.23))
		draw_rect(Rect2(Vector2(barra_x, y), Vector2(38.0 * clampf(p, 0.0, 1.0), 7.0)),
				UI.EXITO if elegida else Color(0.30, 0.45, 0.35))
		UI.texto_dibujado(self, Vector2(esquina.x + ANCHO_PANEL - 4, y + 7),
				"%.2f" % p, 9, UI.TEXTO if elegida else UI.TENUE,
				HORIZONTAL_ALIGNMENT_RIGHT)
