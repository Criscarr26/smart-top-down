class_name EnemyState
extends RefCounted
## Base class of the finite state machine.
##
## The update(delta) signature is kept for readability and because it is the FSM
## convention, but the value that arrives is ALWAYS GameConfig.SIM_DT, never the engine's
## delta. States that need to measure time must use
## machine.ticks_in_state, not accumulate delta.

var enemy: Enemy
var machine: StateMachine
var state_name: String = "state"


func setup(p_enemy: Enemy, p_machine: StateMachine) -> void:
	enemy = p_enemy
	machine = p_machine


## Runs once when entering the state.
func enter() -> void:
	pass


## Runs once per simulation tick while the state is active.
func update(_delta: float) -> void:
	pass


## Runs once when leaving the state.
func exit() -> void:
	pass


# --- Helpers shared by several states ----------------------------------------

func target() -> Actor:
	return enemy.target


func target_distance() -> float:
	return enemy.vision.distance_to_target()


func aware() -> bool:
	return enemy.vision.is_aware()


## Transition shared by all the types that can heal: if health
## is low and there is a reachable potion, going for it takes priority over
## continuing to fight.
func try_transition_to_potion() -> bool:
	if not enemy.profile.can_seek_potion:
		return false
	if not enemy.is_low_health():
		return false
	if enemy.nearest_potion() == null:
		return false
	machine.change_to(StateMachine.SEEK_POTION)
	return true
