class_name NavGrid
extends RefCounted
## Logical representation of the level for A*, built on AStarGrid2D.
##
## The level exists twice, as the specification asks:
##  - here, as a grid of walkable / solid cells (path decision)
##  - in the scene tree, as StaticBody2D with collisions (physical movement)
## Both are generated from the same source (LevelData), so they cannot diverge.

var astar := AStarGrid2D.new()
var region: Rect2i = Rect2i()
var cell_size: float = GameConfig.CELL_SIZE


## Builds the grid. `solid_cells` are the coordinates of non-walkable cells.
func build(grid_region: Rect2i, solid_cells: Array) -> void:
	region = grid_region
	astar.region = grid_region
	astar.cell_size = Vector2(cell_size, cell_size)
	# Centers the points in the cell: world = id * cell_size + offset.
	astar.offset = Vector2(cell_size, cell_size) * 0.5

	# Euclidean heuristic: it is the project's only one and it is justified because
	# movement allows diagonals (Manhattan would overestimate and stop
	# being admissible). Multiple variants are only compared for the
	# genetic optimizer, not for pathfinding.
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_EUCLIDEAN
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_EUCLIDEAN

	# ONLY_IF_NO_OBSTACLES instead of ALWAYS: with ALWAYS the agent cuts corners
	# through the diagonal between two walls, and then the physical body gets
	# stuck on the corner because that path does not exist in the real world.
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES

	astar.update()  # must come BEFORE marking solid cells

	for c in solid_cells:
		var cell: Vector2i = c
		if astar.is_in_boundsv(cell):
			astar.set_point_solid(cell, true)


func world_to_cell(world_pos: Vector2) -> Vector2i:
	return Vector2i(floori(world_pos.x / cell_size), floori(world_pos.y / cell_size))


func cell_to_world(cell: Vector2i) -> Vector2:
	return Vector2(cell) * cell_size + Vector2(cell_size, cell_size) * 0.5


func is_solid(cell: Vector2i) -> bool:
	if not astar.is_in_boundsv(cell):
		return true
	return astar.is_point_solid(cell)


func is_walkable_world(world_pos: Vector2) -> bool:
	return not is_solid(world_to_cell(world_pos))


## Nearest free cell in growing rings. Needed because an actor
## can end up overlapping a wall (pushed, adjusted spawn) and A* would fail
## when asked for a path from a solid cell.
func nearest_free_cell(cell: Vector2i, max_radius: int = 6) -> Vector2i:
	if not is_solid(cell):
		return cell
	for r in range(1, max_radius + 1):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				# Only the perimeter of the current ring.
				if absi(dx) != r and absi(dy) != r:
					continue
				var probe := cell + Vector2i(dx, dy)
				if not is_solid(probe):
					return probe
	return cell


## Path in world coordinates. Empty if there is no way.
func find_path(from_world: Vector2, to_world: Vector2) -> PackedVector2Array:
	var from_cell := nearest_free_cell(world_to_cell(from_world))
	var to_cell := nearest_free_cell(world_to_cell(to_world))
	if not astar.is_in_boundsv(from_cell) or not astar.is_in_boundsv(to_cell):
		return PackedVector2Array()
	if from_cell == to_cell:
		return PackedVector2Array([to_world])
	return astar.get_point_path(from_cell, to_cell)


## All the walkable cells of the level (to pick patrol destinations and
## escape points).
func free_cells() -> Array:
	var out: Array = []
	for x in range(region.position.x, region.end.x):
		for y in range(region.position.y, region.end.y):
			var c := Vector2i(x, y)
			if not astar.is_point_solid(c):
				out.append(c)
	return out
