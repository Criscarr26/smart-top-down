class_name Steering
extends RefCounted
## Steering helpers shared by the FSM enemies and the trained
## agent. Both need exactly the same flee logic, and duplicating it
## would make the agent and Type C flee differently by accident instead of by
## design.


## Walkable point moving away from the threat.
##
## It tries the opposite direction and keeps widening the angle. Without this, an actor that
## flees into a wall ends up vibrating stuck to it: the "away" direction
## points at the wall, the movement cancels out, and it never recovers.
static func flee_point(from: Vector2, threat: Vector2, nav: NavGrid,
		rng: RandomNumberGenerator = null) -> Vector2:
	var away := from - threat
	if away.length_squared() < 0.0001:
		# Threat exactly on top: an arbitrary direction is needed.
		var angle: float = rng.randf() * TAU if rng != null else Rng.randf() * TAU
		away = Vector2.RIGHT.rotated(angle)
	away = away.normalized()
	const DISTANCES := [5.0, 3.5, 2.0]
	const ANGLES := [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, 2.2, -2.2]
	for d in DISTANCES:
		for a in ANGLES:
			var candidate: Vector2 = from + away.rotated(a) * (GameConfig.CELL_SIZE * float(d))
			if nav.is_walkable_world(candidate):
				return candidate
	return from


## Nearest available potion in a straight line, or null.
static func nearest_potion(from: Vector2, potions: Array) -> Potion:
	var best: Potion = null
	var best_d := INF
	for p in potions:
		var potion := p as Potion
		if potion == null or not potion.available:
			continue
		var d := from.distance_squared_to(potion.global_position)
		if d < best_d:
			best_d = d
			best = potion
	return best
