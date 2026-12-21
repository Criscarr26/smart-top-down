class_name EnemyProfile
extends Resource
## Configuration of an enemy type.
##
## The enemy types are not three different classes: they are the same Enemy with
## a different profile. Adding a "Type D" means writing another factory here, not another
## script.

@export var type_id: String = "A"
@export var display_name: String = "Enemy A"
@export var body_color: Color = Color(0.85, 0.32, 0.28)

# --- Attributes --------------------------------------------------------------
@export var max_health: float = 80.0
@export var move_speed: float = 135.0
## Inertia. It is a design lever, not a detail: a heavy chaser
## overshoots when braking and leaves gaps to counterattack; a light kiter changes
## direction sharply and is hard to corner.
@export var accel: float = GameConfig.ACCEL_DEFAULT
@export var friction: float = GameConfig.FRICTION_DEFAULT
@export var melee_damage: float = 20.0
@export var ranged_damage: float = 12.0

# --- Capabilities (which states are registered in the FSM) -------------------
@export var can_melee: bool = true
@export var can_ranged: bool = false
@export var can_defend: bool = false
@export var can_flee: bool = false
@export var can_seek_potion: bool = true
## Type D: heals wounded allies nearby.
@export var can_heal: bool = false
## If false the enemy does not move in Idle: it keeps watch by turning in place.
@export var patrols: bool = true

# --- Support (Type D) ---------------------------------------------------------
## Distance at which it can apply healing.
@export var heal_range: float = 150.0
## Distance at which it looks for patients. Greater than heal_range: it moves toward
## whoever needs it instead of waiting for them to come.
@export var heal_search_range: float = 460.0
## Health given back per simulation tick (at 60 Hz, x60 for the rate per
## second). 0.35 is 21 health per second: enough that ignoring it
## costs the match, little enough that it is not unbeatable.
@export var heal_per_tick: float = 0.35

# --- Transition thresholds (in pixels) ---------------------------------------
## State it jumps to from Idle when it detects the target.
@export var detect_state: String = "Perseguir"
## Distance at which the melee is launched.
@export var melee_range: float = GameConfig.MELEE_RANGE * 0.85
## Type B: below this distance it raises its guard.
@export var defend_radius: float = 90.0
## Type C: below this distance it flees.
@export var flee_radius: float = 130.0
## Type C: if the player gets this close, it counterattacks instead of continuing to flee.
@export var panic_melee_radius: float = 42.0
## Minimum distance it tries to keep to shoot comfortably.
@export var preferred_range: float = 190.0


# =============================================================================
# Enemy type factories
# =============================================================================

## Type A - Chases and strikes in melee. Looks for a potion if wounded.
static func type_a() -> EnemyProfile:
	var p := EnemyProfile.new()
	p.type_id = "A"
	p.display_name = "Enemy A (chaser)"
	p.body_color = UI.COLOR_A
	p.max_health = 85.0
	p.move_speed = 142.0
	# Heavy: it overshoots when braking while chasing, and that overshoot is the window
	# the player has to get around it and counterattack.
	p.accel = 900.0
	p.friction = 1300.0
	p.melee_damage = 22.0
	p.can_melee = true
	p.can_ranged = false
	p.can_defend = false
	p.can_flee = false
	p.can_seek_potion = true
	p.patrols = true
	p.detect_state = StateMachine.CHASE
	return p


## Type B - Does not move when it detects: it shoots. If the player gets close, it
## defends. Does not look for potions (never leaves its post).
static func type_b() -> EnemyProfile:
	var p := EnemyProfile.new()
	p.type_id = "B"
	p.display_name = "Enemy B (turret)"
	p.body_color = UI.COLOR_B
	p.max_health = 70.0
	p.move_speed = 0.0
	p.ranged_damage = 13.0
	p.can_melee = false
	p.can_ranged = true
	p.can_defend = true
	p.can_flee = false
	p.can_seek_potion = false
	p.patrols = false
	p.detect_state = StateMachine.RANGED
	p.defend_radius = 95.0
	return p


## Type C - Kiter: shoots from afar, flees if approached, counterattacks at
## point-blank range, and looks for a potion if wounded.
static func type_c() -> EnemyProfile:
	var p := EnemyProfile.new()
	p.type_id = "C"
	p.display_name = "Enemy C (kiter)"
	p.body_color = UI.COLOR_C
	p.max_health = 65.0
	p.move_speed = 152.0
	# Light: it changes direction almost instantly, which is what makes it hard
	# to corner and justifies its kiter role.
	p.accel = 2100.0
	p.friction = 2800.0
	p.melee_damage = 16.0
	p.ranged_damage = 12.0
	p.can_melee = true
	p.can_ranged = true
	p.can_defend = false
	p.can_flee = true
	p.can_seek_potion = true
	p.patrols = true
	p.detect_state = StateMachine.RANGED
	p.flee_radius = 135.0
	p.panic_melee_radius = 42.0
	return p


## Type D - Support healer. Does not fight up close: heals wounded allies and
## flees if pressed. Forces a decision about whom to kill first (see
## SupportState). Fragile on purpose.
static func type_d() -> EnemyProfile:
	var p := EnemyProfile.new()
	p.type_id = "D"
	p.display_name = "Enemy D (healer)"
	p.body_color = UI.COLOR_D
	p.max_health = 55.0
	p.move_speed = 138.0
	p.accel = 1500.0
	p.friction = 2000.0
	p.melee_damage = 0.0
	p.ranged_damage = 8.0
	p.can_melee = false
	p.can_ranged = true
	p.can_defend = false
	p.can_flee = true
	p.can_seek_potion = true
	p.can_heal = true
	p.patrols = true
	p.detect_state = StateMachine.SUPPORT
	p.flee_radius = 165.0
	p.preferred_range = 240.0
	return p


## Base profile of the trained agent: it has ALL actions available
## . It does not use an FSM; the neural network decides.
static func agent() -> EnemyProfile:
	var p := EnemyProfile.new()
	p.type_id = "AGENT"
	p.display_name = "Agent (RL)"
	p.body_color = UI.COLOR_AGENTE
	p.max_health = 85.0
	p.move_speed = 145.0
	p.melee_damage = 20.0
	p.ranged_damage = 12.0
	p.can_melee = true
	p.can_ranged = true
	p.can_defend = true
	p.can_flee = true
	p.can_seek_potion = true
	p.patrols = true
	return p


static func by_type(type_id: String) -> EnemyProfile:
	match type_id.to_upper():
		"A": return type_a()
		"B": return type_b()
		"C": return type_c()
		"D": return type_d()
		"AGENT": return agent()
	push_error("EnemyProfile: unknown type '%s'" % type_id)
	return type_a()
