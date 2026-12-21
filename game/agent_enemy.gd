class_name AgentEnemy
extends Actor
## The trained enemy: the same actions as types A, B and C together
## , but without an FSM. The neural network is what decides.
##
## Decision rate: the network is queried every DECISION_INTERVAL ticks, not
## every tick. Two reasons:
##  1. Coherence. At 60 Hz the agent would change action 60 times per second and
##     produce the jitter typical of memoryless policies: advance-flee-
##     advance-flee without going anywhere. At 10 Hz actions last long enough for
##     their effect to show, which is exactly what the fitness needs to measure.
##  2. Cost. The forward pass is the expensive part of training; at 1/6 of the
##     rate the full sweep drops from hours to minutes.
## Between decisions the agent REPEATS the last action, it does not stand still.

const DECISION_INTERVAL := 6

var net: NeuralNetwork
var config: GAConfig
var nav: NavGrid
var pathing: PathfindingComponent
var target: Actor = null
var level_potions: Array = []

var current_action: int = Thresholding.NO_ACTION
var idle_ticks: int = 0
## How many times each action was chosen; feeds the qualitative benchmark.
var action_counts: Array = []

# --- Introspection ------------------------------------------------------------
## Last sensor reading and last raw output of the network.
##
## They are always kept because they were already computed: it is a reference, not
## extra work. They are what makes it possible to SHOW what the agent perceives and decides
## instead of having to take it on faith, which is the difference between an AI demo and a
## black box that moves by itself.
var last_inputs := PackedFloat32Array()
var last_outputs := PackedFloat32Array()
## Softmax probabilities of the last decision, to draw the bars.
var last_probs := PackedFloat32Array()
## Ticks since the last decision; with DECISION_INTERVAL it gives the rhythm of the pulse
## the overlay draws.
var ticks_since_decision: int = 0

var _ticks_to_decision: int = 0


func configure(p_profile: EnemyProfile, p_nav: NavGrid, p_potions: Array,
		p_net: NeuralNetwork, p_config: GAConfig) -> void:
	display_name = p_profile.display_name
	sprite_kind = "agent"
	body_color = p_profile.body_color
	max_health = p_profile.max_health
	health = max_health
	move_speed = p_profile.move_speed
	accel = p_profile.accel
	friction = p_profile.friction
	melee_damage = p_profile.melee_damage
	ranged_damage = p_profile.ranged_damage
	can_defend = true
	max_shield = GameConfig.MAX_SHIELD
	shield = max_shield
	setup_team(Team.ENEMY)

	nav = p_nav
	level_potions = p_potions
	net = p_net
	config = p_config
	pathing = PathfindingComponent.new(self, p_nav)

	action_counts.resize(AgentActions.COUNT)
	action_counts.fill(0)
	idle_ticks = 0
	current_action = Thresholding.NO_ACTION
	_ticks_to_decision = 0


## Decision layer. The Arena calls it once per tick.
func think(_delta: float) -> void:
	if not alive:
		return
	if _ticks_to_decision <= 0:
		_decide()
		_ticks_to_decision = DECISION_INTERVAL
		ticks_since_decision = 0
	else:
		ticks_since_decision += 1
	_ticks_to_decision -= 1
	_execute(current_action)


func _decide() -> void:
	var inputs := AgentSensors.read(self, target, level_potions)
	var outputs := net.forward(inputs)
	last_inputs = inputs
	last_outputs = outputs
	last_probs = Thresholding.softmax(outputs)
	current_action = Thresholding.select(
			outputs, config.thresholding_mode, config.threshold_value, rng)
	if current_action == Thresholding.NO_ACTION:
		idle_ticks += DECISION_INTERVAL
	else:
		action_counts[current_action] += 1


func _execute(action: int) -> void:
	var has_target: bool = target != null and is_instance_valid(target) and target.alive

	match action:
		AgentActions.CHASE:
			if not has_target:
				stop()
				return
			pathing.set_goal(target.global_position)
			var dir := pathing.steer()
			if dir == Vector2.ZERO:
				face_towards(target.global_position)
				stop()
			else:
				move_in_direction(dir)

		AgentActions.MELEE:
			if not has_target:
				stop()
				return
			face_towards(target.global_position)
			stop()
			try_melee(target.global_position - global_position)

		AgentActions.RANGED:
			if not has_target:
				stop()
				return
			face_towards(target.global_position)
			stop()
			try_ranged(target.global_position - global_position)

		AgentActions.FLEE:
			if not has_target:
				stop()
				return
			var point := Steering.flee_point(global_position, target.global_position, nav, rng)
			pathing.set_goal(point)
			move_in_direction(pathing.steer())
			ticks_fleeing += 1

		AgentActions.SEEK_POTION:
			var potion := Steering.nearest_potion(global_position, level_potions)
			if potion == null:
				stop()
				return
			pathing.set_goal(potion.global_position)
			move_in_direction(pathing.steer())

		AgentActions.DEFEND:
			set_defending(true)

		_:
			# NO_ACTION from threshold thresholding: the network was not sure.
			stop()


## Breaks the AgentEnemy -> PathfindingComponent -> AgentEnemy cycle
## (see Actor.dispose).
func dispose() -> void:
	if pathing != null:
		pathing.actor = null
		pathing.nav = null
		pathing = null
	net = null
	config = null
	target = null
	nav = null
	level_potions = []
	super.dispose()


## Normalized action breakdown. Basis for the qualitative summary ("the agent
## spent 40% of its decisions fleeing").
func action_distribution() -> Dictionary:
	var total := 0
	for c in action_counts:
		total += int(c)
	var out := {}
	for i in AgentActions.COUNT:
		out[AgentActions.NAMES[i]] = 0.0 if total == 0 else float(action_counts[i]) / float(total)
	return out
