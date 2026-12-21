class_name VisionSensor
extends RefCounted
## Hotline Miami-style detection: a front vision cone + line of sight
## blocked by walls. It is NOT a simple circular radius.
##
## It also keeps a short memory: after losing sight of the target the
## enemy still knows its last known position for a few ticks, so
## it does not "forget" instantly when the target crosses behind a pillar.

var actor: Actor
var vision_range: float = GameConfig.VISION_RANGE
var half_angle: float = GameConfig.VISION_HALF_ANGLE
var memory_ticks: int = GameConfig.VISION_MEMORY_TICKS

var target: Actor = null
var visible_now: bool = false
var last_known_position: Vector2 = Vector2.ZERO
var _memory_left: int = 0


func _init(owner_actor: Actor) -> void:
	actor = owner_actor


## Recomputes this tick's perception against the given target.
func update(candidate: Actor) -> void:
	target = candidate
	visible_now = _check_visible(candidate)
	if visible_now:
		last_known_position = candidate.global_position
		_memory_left = memory_ticks
	elif _memory_left > 0:
		_memory_left -= 1


## True if it sees it right now or remembers it from a moment ago.
func is_aware() -> bool:
	return visible_now or _memory_left > 0


func forget() -> void:
	_memory_left = 0
	visible_now = false


func distance_to_target() -> float:
	if target == null or not is_instance_valid(target):
		return INF
	return actor.global_position.distance_to(target.global_position)


func _check_visible(candidate: Actor) -> bool:
	if candidate == null or not is_instance_valid(candidate) or not candidate.alive:
		return false
	if not actor.alive:
		return false
	var to_target: Vector2 = candidate.global_position - actor.global_position
	var dist := to_target.length()
	if dist > vision_range:
		return false
	# Inside the front cone. At point-blank range the cone is ignored: if it is
	# right on top of you, you notice it even if it is behind you.
	if dist > GameConfig.MELEE_RANGE and absf(actor.facing.angle_to(to_target)) > half_angle:
		return false
	return has_line_of_sight(actor, candidate.global_position)


## Raycast against the world layer. Static so the neural
## network can use it too (sensor 4: clear line of sight to the player).
static func has_line_of_sight(from_actor: Actor, to_point: Vector2) -> bool:
	if from_actor == null or not is_instance_valid(from_actor):
		return false
	var space := from_actor.get_world_2d().direct_space_state
	var query := PhysicsRayQueryParameters2D.create(
			from_actor.global_position, to_point, GameConfig.LAYER_WORLD)
	query.collide_with_bodies = true
	query.collide_with_areas = false
	return space.intersect_ray(query).is_empty()
