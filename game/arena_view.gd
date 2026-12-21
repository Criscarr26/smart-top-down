class_name ArenaView
extends Control
## Shows the arena being simulated, with its caption and legend.
##
## The image is the SimPool's SubViewport texture, so the same render
## feeds the lab panel and the separate window without costing a second
## draw. The agent's sensors and decisions are painted by AgentOverlay,
## which lives INSIDE the viewport because it works in world coordinates.
##
## STRUCTURE, AND WHY IT IS THIS WAY:
##   child 1  TextureRect with the arena image
##   child 2  Overlay, a Control that draws the caption and the legend on top
##
## The first version had a single child (the TextureRect) with `z_index = -1`,
## so that this Control's _draw would end up on top -- a Control draws its own
## content before its children. It seemed to work and did not: z_index is not
## relative to the parent but to the whole canvas, so the -1 sent the image
## BEHIND the screen's background ColorRect and the arena came out black. The
## caption was visible, which is what hid the bug.
##
## With two children in order the result is the same without touching z_index: children
## are drawn in tree order, so the second one ends up above the first.

const LEYENDA := [
	[UI.COLOR_AGENTE, "Agent"],
	[UI.COLOR_A, "A"],
	[UI.COLOR_B, "B"],
	[UI.COLOR_C, "C"],
	[UI.COLOR_D, "D"],
	[UI.COLOR_JUGADOR, "Bot"],
]

var pool: SimPool
## Extra text the lab puts in the corner (stage, generation...).
var subtitulo: String = ""

var _tex: TextureRect
var _overlay: Overlay


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_tex = TextureRect.new()
	_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_tex)

	_overlay = Overlay.new()
	_overlay.vista = self
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay)


func soltar() -> void:
	if _tex != null and is_instance_valid(_tex):
		_tex.texture = null


func tiene_imagen() -> bool:
	return _tex != null and is_instance_valid(_tex) and _tex.texture != null


func _process(_delta: float) -> void:
	# The texture does not exist until the pool creates its slots, and that happens
	# inside the first batch. That is why it is hooked here and not at construction.
	if pool != null and is_instance_valid(pool) and _tex != null and _tex.texture == null:
		_tex.texture = pool.showcase_texture()
	if _overlay != null:
		_overlay.queue_redraw()


## Caption and legend. It goes in a separate child to stay ABOVE the image.
class Overlay extends Control:
	var vista: ArenaView

	func _draw() -> void:
		if vista == null:
			return
		if not vista.tiene_imagen():
			UI.caja_dibujada(self, Rect2(Vector2.ZERO, size), UI.PANEL, UI.BORDE)
			UI.texto_dibujado(self, Vector2(size.x * 0.5, size.y * 0.5),
					"the arena appears here when it starts", UI.T_CUERPO, UI.APAGADO,
					HORIZONTAL_ALIGNMENT_CENTER)
			return

		var arena: Arena = null
		if vista.pool != null and is_instance_valid(vista.pool):
			arena = vista.pool.showcase_arena
		var rotulo := "waiting for an episode..."
		if arena != null and is_instance_valid(arena) and arena.spec != null:
			rotulo = "%s    %s    tick %d" % [arena.spec.scenario_id,
					arena.spec.level_name, arena.tick]
		if vista.subtitulo != "":
			rotulo += "    " + vista.subtitulo

		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, 20.0)), Color(0.04, 0.04, 0.06, 0.85))
		UI.texto_dibujado(self, Vector2(8, 14), rotulo, UI.T_PEQUENO, UI.ACENTO)

		if size.x < 300.0:
			return
		draw_rect(Rect2(Vector2(0.0, size.y - 20.0), Vector2(size.x, 20.0)),
				Color(0.04, 0.04, 0.06, 0.82))
		var x := 8.0
		for e in LEYENDA:
			draw_rect(Rect2(Vector2(x, size.y - 14.0), Vector2(9, 9)), e[0])
			UI.texto_dibujado(self, Vector2(x + 13.0, size.y - 6.0), str(e[1]),
					UI.T_MICRO, UI.TENUE)
			x += 22.0 + ThemeDB.fallback_font.get_string_size(
					str(e[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, UI.T_MICRO).x
