class_name Player
extends Actor
## Player controlled with keyboard + mouse (twin-stick, like Hotline Miami):
## the arrow keys move, the mouse aims.
##
## Controls:
##   Arrows        move (4 cardinal directions, combinable diagonally)
##   Space         quick dash in the direction of movement
##   Left click    melee attack toward the mouse
##   Right click   ranged attack toward the mouse
##   Shift         defend (immobilizes, uses shield)
##   Q             use a potion from the inventory
##
## SCOPE NOTE: everything added here is safe for the benchmark. The
## sweep never instances a Player -- its scenarios use ScriptedBot as a
## stand-in for the human (ArenaSpec.Opponent.BOT) or no human opponent at
## all. That is why the dash can exist without invalidating the 800 rows of the
## already delivered Excel file: it does not appear in any of them.

## Dash duration, in ticks. Short on purpose: it is for dodging a
## projectile or crossing a covered corridor, not for traveling.
const DASH_TICKS := 10                 # ~0.17 s
const DASH_SPEED_SCALE := 3.2
const DASH_COOLDOWN_TICKS := 72        # 1.2 s

var aim_direction: Vector2 = Vector2.RIGHT

## Ticks left in the current dash (0 = not dashing).
var dash_ticks: int = 0
var dash_cd: int = 0
var _dash_dir: Vector2 = Vector2.RIGHT
## Recent positions for the trail. Presentation only.
var _rastro: Array = []


func configure() -> void:
	display_name = "Player"
	sprite_kind = "player"
	body_color = Color(0.35, 0.85, 0.95)
	max_health = GameConfig.PLAYER_MAX_HEALTH
	health = max_health
	move_speed = GameConfig.PLAYER_SPEED
	# More agile than any enemy: the player's edge is control, not
	# stats. Reaches top speed in ~0.10 s and stops in ~0.06 s.
	accel = 1650.0
	friction = 2600.0
	melee_damage = GameConfig.PLAYER_MELEE_DAMAGE
	ranged_damage = GameConfig.PLAYER_RANGED_DAMAGE
	can_defend = true
	max_shield = GameConfig.MAX_SHIELD
	shield = max_shield
	auto_use_potions = false   # the player decides when to use them
	setup_team(Team.PLAYER)


## Dash recharge fraction, for the HUD bar. 1.0 = ready.
func dash_ready_fraction() -> float:
	if dash_cd <= 0:
		return 1.0
	return 1.0 - float(dash_cd) / float(DASH_COOLDOWN_TICKS)


## Decision layer. The Arena calls it once per tick.
func think(_delta: float) -> void:
	if not alive:
		return

	# The counters go down here and not in _process: think() runs exactly once
	# per simulation tick, so the dash lasts the same at any
	# engine speed. In _process it would depend on frames per second.
	dash_cd = maxi(0, dash_cd - 1)

	_update_aim()
	_actualizar_rastro()

	# The dash takes over while it lasts: no attacking or defending, only moving.
	# That is what gives it its cost and turns it into a decision.
	#
	# It uses impulse() and not move_in_direction(): with normal acceleration the start
	# would eat half of the 10 ticks and the dash would feel like "running
	# a bit more". Skipping the ramp, it shoots off from the first tick, which
	# is exactly what lets you escape inertia that cannot be cancelled.
	if dash_ticks > 0:
		dash_ticks -= 1
		impulse(_dash_dir, move_speed * DASH_SPEED_SCALE)
		facing = aim_direction
		return

	var move := Vector2(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		Input.get_action_strength("move_down") - Input.get_action_strength("move_up")
	)

	if Input.is_action_just_pressed("dash") and dash_cd == 0:
		# With no movement keys, the dash goes where the mouse points:
		# that way it is never left "without a direction" and fails dead.
		_dash_dir = move.normalized() if move.length_squared() > 0.0001 else aim_direction
		dash_ticks = DASH_TICKS
		dash_cd = DASH_COOLDOWN_TICKS
		Audio.play("dash", global_position)
		return

	# Defending immobilizes, so it is evaluated before movement.
	if Input.is_action_pressed("defend") and not is_shield_broken():
		set_defending(true)
		facing = aim_direction
		return

	if move.length_squared() > 0.0001:
		# It moves with the arrows but faces the mouse: the body goes one
		# way and the weapon points another, which is what makes twin-stick good.
		var previous_facing := aim_direction
		move_in_direction(move)
		facing = previous_facing
	else:
		stop()

	if Input.is_action_just_pressed("use_potion"):
		try_use_potion()
	if Input.is_action_pressed("attack_melee"):
		try_melee(aim_direction)
	if Input.is_action_pressed("attack_ranged"):
		try_ranged(aim_direction)


func _update_aim() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var mouse := get_global_mouse_position()
	var d := mouse - global_position
	if d.length_squared() > 1.0:
		aim_direction = d.normalized()
		facing = aim_direction


func _actualizar_rastro() -> void:
	if dash_ticks > 0:
		_rastro.push_front(global_position)
		while _rastro.size() > 6:
			_rastro.pop_back()
	elif not _rastro.is_empty():
		_rastro.pop_back()


func _draw() -> void:
	super._draw()
	if not alive:
		return
	# Dash trail: faded copies of the recent positions.
	for i in _rastro.size():
		var alpha := 0.30 * (1.0 - float(i) / float(maxi(1, _rastro.size())))
		var local: Vector2 = (_rastro[i] as Vector2) - global_position
		draw_circle(local, GameConfig.ACTOR_RADIUS * 0.85, Color(0.45, 0.9, 1.0, alpha))
	if dash_ticks > 0:
		draw_arc(Vector2.ZERO, GameConfig.ACTOR_RADIUS + 3.0, 0.0, TAU, 18,
				Color(0.6, 0.95, 1.0, 0.8), 2.0)
