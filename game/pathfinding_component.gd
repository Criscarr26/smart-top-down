class_name PathfindingComponent
extends RefCounted
## Movement layer of the two-layer architecture.
##
##  Layer 1 (decision) : the FSM or the neural network decides ONE target position.
##  Layer 2 (movement): this class turns that position into an A* path and
##                       returns, tick by tick, the direction to the next
##                       waypoint. The actor moves continuously
##                       (velocity * SIM_DT), not jumping from cell to cell.
##
## It is shared by the three FSM enemy types and the trained agent.

var nav: NavGrid
var actor: Actor

var _path: PackedVector2Array = PackedVector2Array()
var _index: int = 0
var _goal: Vector2 = Vector2.ZERO
var _has_goal: bool = false
var _ticks_since_repath: int = 999

## How many ticks must pass before recomputing the path is accepted. A* on a small grid is
## cheap, but with 50 arenas in parallel x N agents it stops being so.
var repath_interval_ticks: int = 12
## If the target moved less than this, the current path is reused.
var goal_tolerance: float = GameConfig.CELL_SIZE * 0.9
## Distance at which a waypoint counts as reached.
var waypoint_tolerance: float = 7.0
## How many ticks between relaunches of the line-of-sight raycast to the target.
var los_refresh_ticks: int = 6

var _los_cached: bool = false
var _los_age: int = 999


func _init(owner_actor: Actor, grid: NavGrid) -> void:
	actor = owner_actor
	nav = grid


func set_goal(world_pos: Vector2) -> void:
	var goal_changed := not _has_goal or _goal.distance_to(world_pos) > goal_tolerance
	_goal = world_pos
	_has_goal = true
	if goal_changed and _ticks_since_repath >= repath_interval_ticks:
		_recalculate()


func clear_goal() -> void:
	_has_goal = false
	_path = PackedVector2Array()
	_index = 0
	_los_age = 999   # forces a recompute when the next target is set


func has_path() -> bool:
	return _index < _path.size()


## Normalized direction toward the next waypoint. Vector2.ZERO if it arrived or
## if there is no possible path. Call once per tick.
func steer() -> Vector2:
	_ticks_since_repath += 1
	if not _has_goal or nav == null:
		return Vector2.ZERO

	# If the target is in a straight line of sight, go straight: it avoids the
	# zigzag of following grid waypoints in open spaces.
	#
	# The raycast is cached for a few ticks. Launching it every tick for every actor was the
	# dominant cost of the headless sweep, and at 60 Hz the view does not change
	# enough in 6 ticks (0.1 s) for the difference to be noticeable.
	_los_age += 1
	if _los_age >= los_refresh_ticks:
		_los_age = 0
		_los_cached = VisionSensor.has_line_of_sight(actor, _goal)
	if _los_cached:
		var direct: Vector2 = _goal - actor.global_position
		if direct.length() <= waypoint_tolerance:
			return Vector2.ZERO
		return direct.normalized()

	if not has_path() and _ticks_since_repath >= repath_interval_ticks:
		_recalculate()
	if not has_path():
		return Vector2.ZERO

	# Consumes the waypoints already reached.
	while _index < _path.size() \
			and actor.global_position.distance_to(_path[_index]) <= waypoint_tolerance:
		_index += 1
	if _index >= _path.size():
		return Vector2.ZERO
	return (_path[_index] - actor.global_position).normalized()


func _recalculate() -> void:
	_ticks_since_repath = 0
	_path = nav.find_path(actor.global_position, _goal)
	_index = 0
	# get_point_path includes the starting cell; skipping it avoids a jerk
	# backwards when the actor has already passed the center of its cell.
	if _path.size() > 1 and actor.global_position.distance_to(_path[0]) < waypoint_tolerance:
		_index = 1


## Current path in world coordinates (for visual debugging).
func debug_path() -> PackedVector2Array:
	return _path
