class_name StateMachine
extends RefCounted
## The enemies' finite state machine.
##
## The three types (A, B, C) share this infrastructure and the same
## Enemy script; the only thing that changes is WHICH states are registered and with which thresholds,
## defined in EnemyProfile. Changing an enemy's behavior
## means changing its profile, not touching its code.

const IDLE := "Idle"
const CHASE := "Perseguir"
const MELEE := "Atacar"
const RANGED := "AtacarADistancia"
const DEFEND := "Defender"
const FLEE := "Huir"
const SEEK_POTION := "BuscarPocion"
const SUPPORT := "Apoyar"

var states: Dictionary = {}
var current: EnemyState = null
var current_name: String = ""
var previous_name: String = ""
var ticks_in_state: int = 0

## History of visited states, for the qualitative benchmark (it lets you say
## "against Type C the agent spent 40% of the time fleeing").
var visit_counts: Dictionary = {}


func add_state(state_name: String, state: EnemyState, enemy: Enemy) -> void:
	state.state_name = state_name
	state.setup(enemy, self)
	states[state_name] = state


func has(state_name: String) -> bool:
	return states.has(state_name)


func start(state_name: String) -> void:
	current = null
	current_name = ""
	change_to(state_name)


func change_to(state_name: String) -> void:
	if not states.has(state_name):
		# A profile that does not register the target state simply does not transition.
		# E.g.: Type B has no Huir (flee), so a flee request is ignored.
		return
	if state_name == current_name:
		return
	if current != null:
		current.exit()
	previous_name = current_name
	current = states[state_name]
	current_name = state_name
	ticks_in_state = 0
	visit_counts[state_name] = int(visit_counts.get(state_name, 0)) + 1
	current.enter()


func tick(delta: float) -> void:
	if current == null:
		return
	ticks_in_state += 1
	current.update(delta)


## Normalized time breakdown per state. Feeds the qualitative summary.
func state_distribution() -> Dictionary:
	var total := 0
	for k in visit_counts:
		total += int(visit_counts[k])
	if total == 0:
		return {}
	var out := {}
	for k in visit_counts:
		out[k] = float(visit_counts[k]) / float(total)
	return out
