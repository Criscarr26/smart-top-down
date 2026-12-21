class_name WorldBuilder
extends RefCounted
## Builds the PHYSICAL representation of the level (collidable walls) from
## the same LevelData that feeds the A* grid. Both coming from the same
## source is what guarantees the computed path exists in the real world.


## Creates a single StaticBody2D with one CollisionShape2D per horizontal run of
## wall. Grouping into runs instead of one shape per cell greatly reduces the
## broadphase cost when dozens of arenas run at once in the benchmark.
static func build_walls(data: LevelData) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.name = "Walls"
	body.collision_layer = GameConfig.LAYER_WORLD
	body.collision_mask = 0
	var cs := GameConfig.CELL_SIZE
	for r in data.wall_runs():
		var run: Rect2i = r
		var shape := RectangleShape2D.new()
		shape.size = Vector2(run.size.x * cs, run.size.y * cs)
		var col := CollisionShape2D.new()
		col.shape = shape
		col.position = Vector2(run.position.x * cs, run.position.y * cs) + shape.size * 0.5
		body.add_child(col)
	return body


static func build_nav_grid(data: LevelData) -> NavGrid:
	var nav := NavGrid.new()
	nav.build(data.region(), data.blocked_cells())
	return nav


static func build_spikes(data: LevelData) -> Array[Spike]:
	var out: Array[Spike] = []
	for cell in data.spikes:
		var s := Spike.new()
		s.position = data.cell_center(cell)
		out.append(s)
	return out


static func build_potions(data: LevelData, respawn_ticks: int = -1) -> Array[Potion]:
	var out: Array[Potion] = []
	for cell in data.potions:
		var p := Potion.new()
		p.position = data.cell_center(cell)
		p.respawn_ticks = respawn_ticks
		out.append(p)
	return out


## Draws floor and walls. The Arena calls it from its _draw instead of creating a
## node per cell: a 32x18 level is 576 cells, and with individual sprites
## it would be 576 nodes per arena for something that never moves.
##
## Uses the generated textures if they exist; if not, falls back to colored rectangles, so
## the game stays playable without having run the generators.
static func draw_level(canvas: CanvasItem, data: LevelData) -> void:
	var cs := GameConfig.CELL_SIZE
	var full := Rect2(Vector2.ZERO, Vector2(data.width, data.height) * cs)
	var floor_tex := AssetLibrary.texture("floor")
	var wall_tex := AssetLibrary.texture("wall")

	if floor_tex != null:
		# tile=true repeats the texture over the whole surface in a single call.
		canvas.draw_texture_rect(floor_tex, full, true)
	else:
		canvas.draw_rect(full, Color(0.13, 0.12, 0.16))

	# Faint grid of the A* grid. Besides giving the floor texture, it makes visible
	# the mesh the pathfinding plans on, which is exactly what you need
	# to be able to show when explaining the project.
	var lineas := Color(1, 1, 1, 0.030)
	for x in range(1, data.width):
		canvas.draw_line(Vector2(x * cs, 0.0), Vector2(x * cs, full.size.y), lineas, 1.0)
	for y in range(1, data.height):
		canvas.draw_line(Vector2(0.0, y * cs), Vector2(full.size.x, y * cs), lineas, 1.0)

	# Walls are drawn in three passes so they have volume: cast
	# shadow, body and a lit top edge. It is what separates a map of
	# flat rectangles from something that looks like a setting.
	for r in data.wall_runs():
		var run: Rect2i = r
		var rect := Rect2(Vector2(run.position) * cs, Vector2(run.size) * cs)
		canvas.draw_rect(Rect2(rect.position + Vector2(3, 4), rect.size),
				Color(0, 0, 0, 0.34))
	for r in data.wall_runs():
		var run: Rect2i = r
		var rect := Rect2(Vector2(run.position) * cs, Vector2(run.size) * cs)
		if wall_tex != null:
			canvas.draw_texture_rect(wall_tex, rect, true)
		else:
			canvas.draw_rect(rect, Color(0.33, 0.30, 0.40))
		canvas.draw_rect(Rect2(rect.position, Vector2(rect.size.x, 3.0)),
				Color(1, 1, 1, 0.13))
		canvas.draw_rect(rect, Color(0.05, 0.05, 0.08, 0.55), false, 1.0)
