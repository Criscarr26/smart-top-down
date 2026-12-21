class_name Actor
extends CharacterBody2D
## Common base for the player, the FSM enemies and the neuroevolution agent.
##
## Actors do NOT have their own _physics_process: the Arena walks them in a
## stable order and calls sim_tick() on each one. This removes the dependency on the
## scene tree order, which is not guaranteed when actors are instanced at
## runtime and would break the benchmark's reproducibility.

enum Team { PLAYER, ENEMY }

signal died(actor: Actor, killer: Actor)
## The Arena listens to this signal and creates the projectile; the actor does not know the scene.
signal projectile_requested(shooter: Actor, from: Vector2, dir: Vector2, damage: float)
## Hit received, for the floating numbers and the particles.
##
## It is ONLY emitted in interactive mode (see `visuals_enabled`). In the sweep there are
## tens of millions of hits and none of them has anyone listening: emitting the
## signal anyway would be pure wasted work.
signal damaged(actor: Actor, applied: float, blocked: float)

@export var team: Team = Team.ENEMY
@export var display_name: String = "Actor"
@export var body_color: Color = Color(0.8, 0.3, 0.3)

# --- Attributes --------------------------------------------------------------
var max_health: float = 100.0
var health: float = 100.0
var max_shield: float = GameConfig.MAX_SHIELD
var shield: float = GameConfig.MAX_SHIELD
var move_speed: float = 140.0
## Acceleration and braking, in px/s^2. The profiles tune them: a heavy
## chaser overshoots when braking, a kiter changes direction sharply.
var accel: float = GameConfig.ACCEL_DEFAULT
var friction: float = GameConfig.FRICTION_DEFAULT
var melee_damage: float = 22.0
var ranged_damage: float = 14.0
var can_defend: bool = true

# --- State -------------------------------------------------------------------
var alive: bool = true
var facing: Vector2 = Vector2.RIGHT
var potions: int = 0
var is_defending: bool = false
## The player keeps potions in the inventory and uses them with a key; the
## other actors consume them on pickup. The Arena checks this flag.
var auto_use_potions: bool = true

# --- Cooldowns, in ticks (never in seconds: see GameConfig) -------------------
var melee_cd: int = 0
var ranged_cd: int = 0
var shield_break_cd: int = 0
var ticks_since_defend: int = 999

# --- Metrics for the benchmark -----------------------------------------------
var damage_dealt: float = 0.0
var damage_taken: float = 0.0
## Damage absorbed by the shield. It feeds the "dodge/avoid damage" term of
## the fitness function.
var damage_blocked: float = 0.0
var kills: int = 0
var deaths: int = 0
var ticks_alive: int = 0
var potions_used: int = 0
var melee_swings: int = 0
var melee_hits: int = 0
var shots_fired: int = 0
var ticks_defending: int = 0
var ticks_fleeing: int = 0
## Ticks with a rival inside combat range. It is the shaping term that
## gives the fitness a gradient before any individual knows how to deal damage.
var ticks_engaged: int = 0

## The ARENA'S OWN generator, injected on registration.
##
## The Rng autoload is not used inside episodes: the benchmark runs several
## arenas in parallel and they would all draw from the same stream interleaved,
## so two runs with the same seed would give different results depending on
## how they overlapped. With one generator per arena, each episode is reproducible
## on its own. The Rng autoload is reserved for the genetic algorithm, which
## runs on the main thread between batches and does not suffer that overlap.
var rng: RandomNumberGenerator = null

var _collision_shape: CollisionShape2D
## Melee query objects, reused (see try_melee).
var _melee_query: PhysicsShapeQueryParameters2D

# --- Presentation (only created in interactive mode) -------------------------
var _sprite: Sprite2D = null
var _muzzle: Sprite2D = null
var _muzzle_ticks: int = 0
## Remaining ticks of the white flash when taking damage.
var _hit_flash: int = 0
## Sprite key ("player", "a", "b", "c", "agent"). Each subclass sets it.
var sprite_kind: String = "player"
## True when the actor is part of a match that is drawn. It is the gate
## for everything that only makes sense with someone watching.
var visuals_enabled: bool = false


func _ready() -> void:
	_ensure_collision()
	_build_melee_query()
	# Actors are drawn with primitive shapes so the project runs
	# without depending on external assets. Replace with Sprite2D/AnimatedSprite2D
	# when the final art is integrated.
	queue_redraw()


## Creates the CollisionShape2D if the actor was instanced from code (the
## benchmark's case, which builds the arenas without a .tscn) instead of coming from a scene.
func _ensure_collision() -> void:
	for child in get_children():
		if child is CollisionShape2D:
			_collision_shape = child
			return
	var shape := CircleShape2D.new()
	shape.radius = GameConfig.ACTOR_RADIUS
	_collision_shape = CollisionShape2D.new()
	_collision_shape.shape = shape
	add_child(_collision_shape)


func _build_melee_query() -> void:
	var shape := CircleShape2D.new()
	shape.radius = GameConfig.MELEE_RANGE
	_melee_query = PhysicsShapeQueryParameters2D.new()
	_melee_query.shape = shape
	_melee_query.collide_with_bodies = true
	_melee_query.collide_with_areas = false


## Sets the physics layers by side. The mask only includes the world:
## actors pass through each other so pathfinding does not get stuck in
## bottlenecks, and combat is resolved by explicit queries.
func setup_team(new_team: Team) -> void:
	team = new_team
	collision_layer = GameConfig.LAYER_PLAYER if team == Team.PLAYER else GameConfig.LAYER_ENEMY
	collision_mask = GameConfig.LAYER_WORLD


## Physics layer of the opposing side; used to look for targets.
func enemy_layer() -> int:
	return GameConfig.LAYER_ENEMY if team == Team.PLAYER else GameConfig.LAYER_PLAYER


func reset_stats() -> void:
	damage_dealt = 0.0
	damage_taken = 0.0
	damage_blocked = 0.0
	kills = 0
	deaths = 0
	ticks_alive = 0
	potions_used = 0
	melee_swings = 0
	melee_hits = 0
	shots_fired = 0
	ticks_defending = 0
	ticks_fleeing = 0
	ticks_engaged = 0


# =============================================================================
# Simulation cycle
# =============================================================================

## Per-tick upkeep: cooldowns, shield and counters. The Arena calls it
## BEFORE asking the brain (FSM or neural network) for its decision.
func sim_tick() -> void:
	if not alive:
		return
	ticks_alive += 1
	melee_cd = maxi(0, melee_cd - 1)
	ranged_cd = maxi(0, ranged_cd - 1)
	shield_break_cd = maxi(0, shield_break_cd - 1)

	if is_defending:
		ticks_defending += 1
		ticks_since_defend = 0
		shield = maxf(0.0, shield - GameConfig.SHIELD_DRAIN_PER_TICK)
		if shield <= 0.0:
			_break_shield()
	else:
		ticks_since_defend += 1
		if ticks_since_defend > GameConfig.SHIELD_REGEN_DELAY_TICKS and shield_break_cd == 0:
			shield = minf(max_shield, shield + GameConfig.SHIELD_REGEN_PER_TICK)

	# The guard drops on its own every tick; whoever wants to defend must reassert it.
	# That way the "defend" state always reflects the current tick's decision.
	is_defending = false


func is_shield_broken() -> bool:
	return shield_break_cd > 0


func _break_shield() -> void:
	shield = 0.0
	is_defending = false
	shield_break_cd = GameConfig.SHIELD_BREAK_TICKS
	Audio.play("shield_break", global_position)


func health_fraction() -> float:
	return 0.0 if max_health <= 0.0 else clampf(health / max_health, 0.0, 1.0)


func shield_fraction() -> float:
	return 0.0 if max_shield <= 0.0 else clampf(shield / max_shield, 0.0, 1.0)


func is_low_health() -> bool:
	return health_fraction() < GameConfig.LOW_HEALTH_FRACTION


# =============================================================================
# Movement
# =============================================================================

## Accelerates toward the given direction and applies the tick's displacement.
##
## It does not use move_and_slide() on purpose: that method reads the engine's scaled
## delta, which changes with Engine.time_scale and would break the
## benchmark's determinism (see GameConfig). Everything advances with a fixed SIM_DT.
##
## WHY THERE IS INERTIA. The first version assigned `velocity = dir * speed`,
## so an actor went from 0 to top speed and back to 0 in a single
## tick. It moved with perfect precision and for that very reason there was nothing to
## master: dodging was pressing the opposite key. With acceleration and braking
## positioning becomes a skill, the dash makes sense (it gets
## you out of inertia you cannot cancel) and enemies overshoot when braking
## while chasing, which is what opens gaps to counterattack.
func move_in_direction(dir: Vector2, speed_scale: float = 1.0) -> void:
	if not alive:
		return
	var objetivo := Vector2.ZERO
	if dir.length_squared() > 0.0001:
		var dir_n := dir.normalized()
		facing = dir_n
		objetivo = dir_n * move_speed * speed_scale
	var tasa: float = accel if objetivo != Vector2.ZERO else friction
	velocity = velocity.move_toward(objetivo, tasa * GameConfig.SIM_DT)
	_apply_motion()


## Gradual braking. For a hard stop (defending immobilizes) there is halt().
func stop() -> void:
	if not alive:
		return
	velocity = velocity.move_toward(Vector2.ZERO, friction * GameConfig.SIM_DT)
	if velocity.length_squared() > 1.0:
		_apply_motion()
	else:
		velocity = Vector2.ZERO


## Cuts the velocity on the spot, without braking. Used by the guard, which by design
## immobilizes.
func halt() -> void:
	velocity = Vector2.ZERO


## Instant push, skipping the acceleration. It is what makes the player's dash
## feel like a dash and not like "running a bit more".
func impulse(dir: Vector2, speed: float) -> void:
	if not alive or dir.length_squared() <= 0.0001:
		return
	velocity = dir.normalized() * speed
	_apply_motion()


## Moves according to the current velocity, sliding along the walls.
##
## On collision, the velocity is projected onto the wall as well as the remaining
## movement. Without that the actor kept all its inertia against the wall and shot
## off as soon as it got past it, or stayed stuck pushing against it.
func _apply_motion() -> void:
	var motion := velocity * GameConfig.SIM_DT
	# Up to 4 slides per tick: enough for corners, and bounded so
	# the cost per tick is constant.
	for _i in 4:
		if motion.length_squared() <= 0.000001:
			break
		var col := move_and_collide(motion)
		if col == null:
			break
		var normal := col.get_normal()
		velocity = velocity.slide(normal)
		motion = col.get_remainder().slide(normal)


## Current speed as a fraction of the maximum. For the HUD and the sensors.
func speed_fraction() -> float:
	if move_speed <= 0.0:
		return 0.0
	return clampf(velocity.length() / move_speed, 0.0, 1.0)


func face_towards(point: Vector2) -> void:
	var d := point - global_position
	if d.length_squared() > 0.0001:
		facing = d.normalized()


# =============================================================================
# Combat
# =============================================================================

## Melee attack in a frontal arc. Returns true if the strike was launched
## (not if it connected), because the cooldown is used up either way.
func try_melee(dir: Vector2 = Vector2.ZERO) -> bool:
	if not alive or melee_cd > 0 or is_defending:
		return false
	if dir.length_squared() > 0.0001:
		facing = dir.normalized()
	melee_cd = GameConfig.MELEE_COOLDOWN_TICKS
	melee_swings += 1
	Audio.play("melee", global_position)

	# A direct query to the physics space instead of an Area2D hitbox: an
	# Area2D needs a full tick to register overlaps, which
	# adds 1 tick of latency between the network's action and its consequence. That
	# desync muddies the genetic algorithm's fitness signal.
	#
	# The query objects are reused between strikes: creating them on every
	# attack produced constant garbage and it showed in the benchmark sweep,
	# where there are thousands of attacks per second across all the arenas.
	var space := get_world_2d().direct_space_state
	_melee_query.transform = Transform2D(0.0, global_position)
	_melee_query.collision_mask = enemy_layer()

	var connected := false
	for hit in space.intersect_shape(_melee_query, 12):
		var other := hit.get("collider") as Actor
		if other == null or other == self or not other.alive:
			continue
		var to_other: Vector2 = other.global_position - global_position
		if absf(facing.angle_to(to_other)) > GameConfig.MELEE_ARC:
			continue
		other.take_damage(melee_damage, self)
		connected = true
	if connected:
		melee_hits += 1
	return true


## Fires a projectile. The Arena materializes it when it receives the signal.
func try_ranged(dir: Vector2) -> bool:
	if not alive or ranged_cd > 0 or is_defending:
		return false
	if dir.length_squared() <= 0.0001:
		return false
	facing = dir.normalized()
	ranged_cd = GameConfig.RANGED_COOLDOWN_TICKS
	shots_fired += 1
	_muzzle_ticks = 4
	Audio.play("shoot_player" if team == Team.PLAYER else "shoot_enemy", global_position)
	# It spawns outside its own body so it does not collide with the shooter.
	var origin := global_position + facing * (GameConfig.ACTOR_RADIUS + 4.0)
	projectile_requested.emit(self, origin, facing, ranged_damage)
	return true


## Raises the guard for THIS tick. It must be called every tick you want
## to keep defending (sim_tick lowers it automatically).
func set_defending(value: bool) -> void:
	if not can_defend or is_shield_broken() or not alive:
		is_defending = false
		return
	is_defending = value
	if value:
		halt()  # defending immobilizes on the spot, by design


func try_use_potion() -> bool:
	if not alive or potions <= 0 or health >= max_health:
		return false
	potions -= 1
	potions_used += 1
	Audio.play("potion", global_position)
	heal(GameConfig.POTION_HEAL)
	return true


func take_damage(amount: float, source: Actor = null) -> float:
	if not alive or amount <= 0.0:
		return 0.0
	var applied := amount
	if is_defending and not is_shield_broken():
		applied = amount * GameConfig.SHIELD_DAMAGE_PASSTHROUGH
		var blocked := amount - applied
		damage_blocked += blocked
		shield -= blocked * GameConfig.SHIELD_COST_PER_DAMAGE
		Audio.play("shield_hit", global_position)
		if shield <= 0.0:
			_break_shield()
	else:
		Audio.play("hit", global_position)
	_hit_flash = 6
	health -= applied
	damage_taken += applied
	if source != null and is_instance_valid(source):
		source.damage_dealt += applied
	if visuals_enabled:
		damaged.emit(self, applied, amount - applied)
	if health <= 0.0:
		health = 0.0
		die(source)
	return applied


func heal(amount: float) -> void:
	if not alive:
		return
	health = minf(max_health, health + amount)


func die(killer: Actor = null) -> void:
	if not alive:
		return
	alive = false
	deaths += 1
	is_defending = false
	velocity = Vector2.ZERO
	Audio.play("death", global_position)
	if killer != null and is_instance_valid(killer) and killer != self:
		killer.kills += 1
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	visible = false
	died.emit(self, killer)


# =============================================================================
# Presentation (placeholder art)
# =============================================================================

func _draw() -> void:
	if not alive:
		return
	# The body is only drawn by hand when there is NO sprite: that way the project
	# stays playable even if the assets have not been generated.
	if _sprite == null:
		draw_circle(Vector2.ZERO, GameConfig.ACTOR_RADIUS, body_color)
		draw_line(Vector2.ZERO, facing * (GameConfig.ACTOR_RADIUS + 7.0), Color.WHITE, 2.0)
	# Health bar
	var w := 26.0
	var top := Vector2(-w * 0.5, -GameConfig.ACTOR_RADIUS - 10.0)
	draw_rect(Rect2(top, Vector2(w, 3.0)), Color(0.15, 0.15, 0.15))
	draw_rect(Rect2(top, Vector2(w * health_fraction(), 3.0)), Color(0.2, 0.9, 0.3))
	if max_shield > 0.0 and shield_fraction() > 0.0:
		var stop_ := top + Vector2(0.0, -4.0)
		draw_rect(Rect2(stop_, Vector2(w * shield_fraction(), 2.0)),
				Color(0.35, 0.65, 1.0) if not is_shield_broken() else Color(0.6, 0.3, 0.3))
	if is_defending:
		draw_arc(Vector2.ZERO, GameConfig.ACTOR_RADIUS + 5.0, 0.0, TAU, 20, Color(0.4, 0.7, 1.0), 2.0)


func _process(_delta: float) -> void:
	# Presentation only; no game logic. The Arena turns off _process
	# in benchmark mode, so this does not run during the sweep.
	_update_visuals()
	queue_redraw()


## Creates the sprite and the muzzle flash. Only the Arena calls it in
## interactive mode: in the benchmark there is nothing to draw.
func enable_visuals() -> void:
	# It is flagged BEFORE checking for a texture: without generated art the actor keeps
	# being drawn with primitives, and the effects must come out the same.
	visuals_enabled = true
	var tex := AssetLibrary.actor_texture(sprite_kind)
	if tex == null:
		return   # without generated art, it falls back to drawing with primitives
	_sprite = Sprite2D.new()
	_sprite.texture = tex
	add_child(_sprite)

	var flash := AssetLibrary.texture("muzzle_flash")
	if flash != null:
		_muzzle = Sprite2D.new()
		_muzzle.texture = flash
		_muzzle.position = Vector2(GameConfig.ACTOR_RADIUS + 6.0, 0.0)
		_muzzle.visible = false
		add_child(_muzzle)


func _update_visuals() -> void:
	if _sprite == null:
		return
	# The sprite is drawn facing +X, so it is enough to rotate it to the
	# `facing` angle for it to face where the actor is pointing.
	_sprite.rotation = facing.angle()
	if _hit_flash > 0:
		_hit_flash -= 1
		var t := float(_hit_flash) / 6.0
		_sprite.modulate = Color(1.0 + t * 1.6, 1.0 + t * 1.2, 1.0 + t * 1.2)
	else:
		_sprite.modulate = Color.WHITE
	if _muzzle != null:
		if _muzzle_ticks > 0:
			_muzzle_ticks -= 1
			_muzzle.visible = true
			_muzzle.rotation = facing.angle()
			_muzzle.position = facing * (GameConfig.ACTOR_RADIUS + 7.0)
		else:
			_muzzle.visible = false


## Breaks the cyclic references before freeing the actor.
##
## GDScript counts references but does NOT collect cycles. An Enemy points to its
## StateMachine, which points to each EnemyState, which points back to the Enemy:
## that cycle never drops to zero and the object is never freed. In a match it does not
## matter, but the benchmark creates and destroys tens of thousands of actors and
## memory grew without limit for the whole run (it showed up as
## "ObjectDB instances were leaked at exit").
##
## Subclasses override it to clean up their own references.
func dispose() -> void:
	rng = null
