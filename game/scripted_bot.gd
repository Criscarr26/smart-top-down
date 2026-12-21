class_name ScriptedBot
extends Actor
## Automated stand-in for the human player in the benchmark.
##
## KNOWN LIMITATION, stated explicitly: scenarios 4 and 10 are
## "human player vs agent".
## A human cannot be put into a sweep of thousands of headless matches, so
## it is replaced by this fixed-rule bot with bounded noise. The
## results of those two scenarios measure the agent against a
## SIMULATED-HUMAN opponent, not against a person. The report must present them as
## such, and complement them with the matches against a real human that are played
## by hand in the qualitative benchmark.
##
## The bot mixes the three tactics an average player uses: keeping
## distance and shooting, going into melee when the rival is weak, and blocking
## when things rain down on it. The noise comes from Rng (seeded), not randf(),
## so the runs are reproducible.

var nav: NavGrid
var pathing: PathfindingComponent
var vision: VisionSensor
var target: Actor = null
var level_potions: Array = []

## Distance at which it tries to fight.
var preferred_range: float = 170.0
## Probability per tick of changing the strafe direction.
var strafe_flip_chance: float = 0.02

var _strafe_sign: float = 1.0
var _reaction_ticks: int = 0
## Simulated human reaction delay, in ticks (~130 ms).
const REACTION_DELAY := 8


func configure(p_nav: NavGrid, p_potions: Array) -> void:
	display_name = "Bot (simulated human)"
	sprite_kind = "player"
	body_color = Color(0.35, 0.85, 0.95)
	max_health = GameConfig.PLAYER_MAX_HEALTH
	health = max_health
	move_speed = GameConfig.PLAYER_SPEED
	melee_damage = GameConfig.PLAYER_MELEE_DAMAGE
	ranged_damage = GameConfig.PLAYER_RANGED_DAMAGE
	can_defend = true
	max_shield = GameConfig.MAX_SHIELD
	shield = max_shield
	auto_use_potions = false   # decides by itself, like a player
	setup_team(Team.PLAYER)
	nav = p_nav
	level_potions = p_potions
	pathing = PathfindingComponent.new(self, p_nav)
	vision = VisionSensor.new(self)
	# The bot has omnidirectional vision: a human moves the camera, and the front
	# cone would put it at an artificial disadvantage against the agent.
	vision.half_angle = PI


func think(_delta: float) -> void:
	if not alive:
		return
	vision.update(target)

	# Healing is the first thing a player with low health does.
	if is_low_health() and potions > 0:
		if try_use_potion():
			return

	if not vision.is_aware() or target == null or not target.alive:
		_wander()
		return

	# Reaction delay: it does not respond on the same tick the threat appears.
	if _reaction_ticks < REACTION_DELAY:
		_reaction_ticks += 1
		_retreat_slightly()
		return

	var dist := vision.distance_to_target()
	var to_target: Vector2 = target.global_position - global_position
	face_towards(target.global_position)

	# Under pressure and unable to heal: it blocks.
	if health_fraction() < 0.3 and dist < 70.0 and not is_shield_broken():
		set_defending(true)
		return

	# Rival weakened and close: it goes in to finish it in melee.
	if dist <= GameConfig.MELEE_RANGE * 0.9 and target.health_fraction() < 0.5:
		stop()
		try_melee(to_target)
		return

	# They are on top of it: it gets out of the way by hitting.
	if dist <= GameConfig.MELEE_RANGE * 0.9:
		try_melee(to_target)

	if vision.visible_now:
		try_ranged(to_target)

	_maintain_range(dist, to_target)


## It moves closer or farther to stay at its preferred distance, with lateral
## strafe on top so it is not a fixed target.
func _maintain_range(dist: float, to_target: Vector2) -> void:
	if _rand() < strafe_flip_chance:
		_strafe_sign = -_strafe_sign
	var dir := to_target.normalized()
	var radial := 0.0
	if dist > preferred_range * 1.15:
		radial = 1.0
	elif dist < preferred_range * 0.7:
		radial = -1.0
	var strafe := dir.orthogonal() * _strafe_sign
	var desired := (dir * radial + strafe * 0.85)
	if desired.length_squared() < 0.0001:
		stop()
		return
	# It only moves if the immediate destination is walkable: it avoids rubbing
	# against walls and spikes.
	var probe := global_position + desired.normalized() * GameConfig.CELL_SIZE
	if not nav.is_walkable_world(probe):
		_strafe_sign = -_strafe_sign
		desired = dir * radial - strafe * 0.85
		if desired.length_squared() < 0.0001:
			stop()
			return
	var keep := facing
	move_in_direction(desired)
	facing = keep


func _retreat_slightly() -> void:
	if target == null:
		return
	var away := (global_position - target.global_position)
	if away.length_squared() < 0.0001:
		return
	var probe := global_position + away.normalized() * GameConfig.CELL_SIZE
	if nav.is_walkable_world(probe):
		move_in_direction(away)


## No threat in sight: it picks up potions if there are any, otherwise it wanders.
func _wander() -> void:
	_reaction_ticks = 0
	var potion := _nearest_potion()
	if potion != null and potions == 0:
		pathing.set_goal(potion.global_position)
		var d := pathing.steer()
		if d != Vector2.ZERO:
			move_in_direction(d, 0.8)
			return
	if not pathing.has_path():
		var cells := nav.free_cells()
		if not cells.is_empty():
			var i: int = int(_rand() * cells.size()) % cells.size()
			pathing.set_goal(nav.cell_to_world(cells[i]))
	move_in_direction(pathing.steer(), 0.6)


func _nearest_potion() -> Potion:
	return Steering.nearest_potion(global_position, level_potions)


## Randomness from the arena's generator (see the note in Actor.rng).
func _rand() -> float:
	return rng.randf() if rng != null else Rng.randf()


## Breaks the cyclic references (see Actor.dispose).
func dispose() -> void:
	if pathing != null:
		pathing.actor = null
		pathing.nav = null
		pathing = null
	if vision != null:
		vision.actor = null
		vision.target = null
		vision = null
	target = null
	nav = null
	level_potions = []
	super.dispose()
