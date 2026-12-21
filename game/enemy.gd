class_name Enemy
extends Actor
## Enemy driven by an FSM. A single script for types A, B and C: what
## changes between them is the EnemyProfile, which decides which states are registered and
## with which thresholds it transitions.

var profile: EnemyProfile
var vision: VisionSensor
var pathing: PathfindingComponent
var machine: StateMachine

var nav: NavGrid
var target: Actor = null
## Live reference to the level's potions; the Arena injects it.
var level_potions: Array = []
## All the actors in the arena, injected after spawning. Only the
## healer (Type D) uses it to find wounded allies. It is a reference to the Arena's live
## list, not a copy: the states read it every few ticks and
## copying it would be garbage per tick.
var squad: Array = []

## Health given back to allies. Type D's metric, analogous to damage_dealt.
var healing_done: float = 0.0
## Who it is healing right now, to draw the beam. null if nobody.
var healing_target: Actor = null

var _free_cells_cache: Array = []


func configure(p_profile: EnemyProfile, p_nav: NavGrid, p_potions: Array) -> void:
	profile = p_profile
	nav = p_nav
	level_potions = p_potions

	display_name = profile.display_name
	sprite_kind = profile.type_id.to_lower()
	body_color = profile.body_color
	max_health = profile.max_health
	health = profile.max_health
	move_speed = profile.move_speed
	accel = profile.accel
	friction = profile.friction
	melee_damage = profile.melee_damage
	ranged_damage = profile.ranged_damage
	can_defend = profile.can_defend
	max_shield = GameConfig.MAX_SHIELD if profile.can_defend else 0.0
	shield = max_shield

	setup_team(Team.ENEMY)
	vision = VisionSensor.new(self)
	pathing = PathfindingComponent.new(self, p_nav)
	_build_state_machine()


## Registers only the states the profile enables. Type B, for example,
## will never have "Huir" (flee), so a flee request is ignored without breaking anything
## (see StateMachine.change_to).
func _build_state_machine() -> void:
	machine = StateMachine.new()
	machine.add_state(StateMachine.IDLE, IdleState.new(), self)
	if profile.can_melee:
		machine.add_state(StateMachine.CHASE, ChaseState.new(), self)
		machine.add_state(StateMachine.MELEE, MeleeAttackState.new(), self)
	if profile.can_ranged:
		machine.add_state(StateMachine.RANGED, RangedAttackState.new(), self)
	if profile.can_defend:
		machine.add_state(StateMachine.DEFEND, DefendState.new(), self)
	if profile.can_flee:
		machine.add_state(StateMachine.FLEE, FleeState.new(), self)
	if profile.can_seek_potion:
		machine.add_state(StateMachine.SEEK_POTION, SeekPotionState.new(), self)
	if profile.can_heal:
		machine.add_state(StateMachine.SUPPORT, SupportState.new(), self)
	machine.start(StateMachine.IDLE)


## Decision layer. The Arena calls it once per tick, after sim_tick().
func think(delta: float) -> void:
	if not alive:
		return
	vision.update(target)
	machine.tick(delta)


# =============================================================================
# Environment queries used by the states
# =============================================================================

## Nearest available potion, or null. Measured in straight-line distance (not
## path distance) because doing it with A* would cost one pathfind per potion per tick.
func nearest_potion() -> Potion:
	return Steering.nearest_potion(global_position, level_potions)


## The most wounded live ally within the search radius, or null.
##
## It lives here and not in SupportState for the same reason as nearest_potion(): the
## states make decisions, the enemy answers questions about its surroundings. That way
## IdleState can check whether there is work to do without duplicating the search.
##
## Prioritizes by health FRACTION, not absolute health: healing one missing
## 40 out of 70 pays off more than one missing 40 out of 200.
func wounded_ally(umbral: float = 0.92) -> Actor:
	if not profile.can_heal:
		return null
	var mejor: Actor = null
	var peor := umbral
	for a in squad:
		var otro := a as Actor
		if otro == null or otro == self or not is_instance_valid(otro):
			continue
		if not otro.alive or otro.team != team:
			continue
		if otro.global_position.distance_to(global_position) > profile.heal_search_range:
			continue
		var f := otro.health_fraction()
		if f < peor:
			peor = f
			mejor = otro
	return mejor


func pick_patrol_point() -> Vector2:
	if _free_cells_cache.is_empty():
		_free_cells_cache = nav.free_cells()
	if _free_cells_cache.is_empty():
		return global_position
	var i: int = rng.randi_range(0, _free_cells_cache.size() - 1) if rng != null \
			else Rng.randi_range(0, _free_cells_cache.size() - 1)
	return nav.cell_to_world(_free_cells_cache[i])


## Delegates to Steering so Type C and the trained agent flee with
## exactly the same logic: if they diverged, a comparison between the two in
## the benchmark would be measuring the difference in implementation, not in policy.
func flee_point_from(threat: Vector2) -> Vector2:
	return Steering.flee_point(global_position, threat, nav, rng)


func state_name() -> String:
	return machine.current_name if machine != null else ""


# =============================================================================
# Debug overlay
# =============================================================================
## Current state, health, transition
## radii and line of sight to the target (green if it sees it, red if not).
##
## It is toggled with the F1 key in the playable match. It serves two purposes:
## debugging transitions that "do not fire", and being able to SHOW the FSM
## working during the project defense instead of describing it.
static var debug_draw: bool = false


func _draw() -> void:
	super._draw()
	if not alive:
		return

	# Type D's healing beam. It is always drawn (not only in debug)
	# because it is game information: without seeing it, an enemy regaining health
	# looks like a bug instead of something you have to go and cut off.
	if healing_target != null and is_instance_valid(healing_target) and healing_target.alive:
		var hacia: Vector2 = healing_target.global_position - global_position
		draw_line(Vector2.ZERO, hacia, Color(0.55, 1.0, 0.65, 0.55), 2.5)
		draw_arc(hacia, GameConfig.ACTOR_RADIUS + 4.0, 0.0, TAU, 16,
				Color(0.55, 1.0, 0.65, 0.75), 1.5)

	if not debug_draw:
		return

	# Vision cone (detection
	# is a cone, so what is really checked is what gets drawn).
	var half := GameConfig.VISION_HALF_ANGLE
	var base := facing.angle()
	draw_arc(Vector2.ZERO, GameConfig.VISION_RANGE, base - half, base + half,
			24, Color(1, 1, 1, 0.18), 1.0)
	draw_line(Vector2.ZERO, Vector2.RIGHT.rotated(base - half) * GameConfig.VISION_RANGE,
			Color(1, 1, 1, 0.12), 1.0)
	draw_line(Vector2.ZERO, Vector2.RIGHT.rotated(base + half) * GameConfig.VISION_RANGE,
			Color(1, 1, 1, 0.12), 1.0)

	# The profile's own transition radii.
	if profile.can_melee:
		draw_arc(Vector2.ZERO, profile.melee_range, 0, TAU, 20, Color(1, 0.3, 0.3, 0.45), 1.0)
	if profile.can_defend:
		draw_arc(Vector2.ZERO, profile.defend_radius, 0, TAU, 24, Color(0.4, 0.7, 1, 0.4), 1.0)
	if profile.can_flee:
		draw_arc(Vector2.ZERO, profile.flee_radius, 0, TAU, 24, Color(1, 0.8, 0.2, 0.4), 1.0)

	# Line to the target: green if there is direct line of sight, red if it is blocked.
	if target != null and is_instance_valid(target) and target.alive:
		var local: Vector2 = target.global_position - global_position
		var col := Color(0.3, 1.0, 0.4, 0.7) if vision.visible_now else Color(1.0, 0.3, 0.3, 0.5)
		draw_line(Vector2.ZERO, local, col, 1.5)

	# State and health above the head.
	var font := ThemeDB.fallback_font
	var label := "%s  %d" % [state_name(), int(health)]
	draw_string(font, Vector2(-26, -GameConfig.ACTOR_RADIUS - 18), label,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.9))


## Breaks the Enemy -> StateMachine -> EnemyState -> Enemy cycle (see Actor.dispose).
func dispose() -> void:
	if machine != null:
		for key in machine.states:
			var state := machine.states[key] as EnemyState
			if state != null:
				state.enemy = null
				state.machine = null
		machine.states.clear()
		machine.current = null
		machine = null
	if vision != null:
		vision.actor = null
		vision.target = null
		vision = null
	if pathing != null:
		pathing.actor = null
		pathing.nav = null
		pathing = null
	target = null
	healing_target = null
	squad = []
	level_potions = []
	_free_cells_cache = []
	nav = null
	super.dispose()
