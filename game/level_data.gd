class_name LevelData
extends RefCounted
## Definition of a level from an ASCII map.
##
## ASCII was chosen over TileMap for a concrete project reason: the
## benchmark builds and destroys dozens of arenas per second in headless mode, and
## an ASCII map is parsed without touching disk or instancing resources. It is also the
## same source of truth for the two representations the spec requires (logical
## grid for A* and physical collisions for movement), so they cannot
## fall out of sync.
##
## Legend:
##   #  solid wall            ^  spike (kills on contact)
##   .  walkable floor        +  healing potion
##   P  player spawn          E  enemy spawn

var width: int = 0
var height: int = 0
var walls: Array[Vector2i] = []
var spikes: Array[Vector2i] = []
var potions: Array[Vector2i] = []
var player_spawns: Array[Vector2i] = []
var enemy_spawns: Array[Vector2i] = []
var name: String = "level"


static func from_ascii(map_name: String, rows: Array) -> LevelData:
	var data := LevelData.new()
	data.name = map_name
	data.height = rows.size()
	if data.height == 0:
		push_error("LevelData '%s': empty map" % map_name)
		return data
	data.width = String(rows[0]).length()

	for y in rows.size():
		var line := String(rows[y])
		# Fails loudly: a short row misaligns the whole level and produces
		# pathfinding bugs that are hard to track down.
		if line.length() != data.width:
			push_error("LevelData '%s': row %d is %d long, expected %d"
					% [map_name, y, line.length(), data.width])
		for x in line.length():
			var cell := Vector2i(x, y)
			match line[x]:
				"#": data.walls.append(cell)
				"^": data.spikes.append(cell)
				"+": data.potions.append(cell)
				"P": data.player_spawns.append(cell)
				"E": data.enemy_spawns.append(cell)
				_: pass
	return data


func region() -> Rect2i:
	return Rect2i(0, 0, width, height)


## Non-walkable cells for A*.
##
## Spikes DO go in here even though they are not physically solid. It is deliberate:
## an actor that plans its path avoids them, but one that moves in a straight line -- fleeing,
## chasing on sight, or following the neural network's raw output --
## can step on them and die. That asymmetry is exactly what makes spikes
## real selection pressure for the genetic algorithm.
func blocked_cells() -> Array:
	var out: Array = []
	out.append_array(walls)
	out.append_array(spikes)
	return out


func cell_center(cell: Vector2i) -> Vector2:
	return Vector2(cell) * GameConfig.CELL_SIZE + Vector2.ONE * (GameConfig.CELL_SIZE * 0.5)


## Horizontal runs of wall, to generate one CollisionShape2D per run instead
## of one per cell. With 50 arenas in parallel the difference in
## broadphase cost is noticeable.
func wall_runs() -> Array:
	var wall_set := {}
	for w in walls:
		wall_set[w] = true
	var runs: Array = []
	for y in height:
		var x := 0
		while x < width:
			if not wall_set.has(Vector2i(x, y)):
				x += 1
				continue
			var start := x
			while x < width and wall_set.has(Vector2i(x, y)):
				x += 1
			runs.append(Rect2i(start, y, x - start, 1))
	return runs
