class_name DefendState
extends EnemyState
## Defend - Type B.
##
## Guard up while the target is close. Defending immobilizes and uses up
## shield; if the shield breaks the enemy is exposed and cannot
## defend again until it recovers, so it leaves the state.

const EXIT_HYSTERESIS := 1.30


func enter() -> void:
	enemy.stop()
	enemy.pathing.clear_goal()


func update(_delta: float) -> void:
	var tgt := target()
	if not aware() or tgt == null or not tgt.alive:
		machine.change_to(StateMachine.IDLE)
		return

	# Shield broken: defending no longer protects, better go back to shooting.
	if enemy.is_shield_broken():
		machine.change_to(StateMachine.RANGED if machine.has(StateMachine.RANGED) else StateMachine.IDLE)
		return

	var dist := target_distance()
	if dist > enemy.profile.defend_radius * EXIT_HYSTERESIS:
		machine.change_to(StateMachine.RANGED if machine.has(StateMachine.RANGED) else StateMachine.IDLE)
		return

	enemy.face_towards(tgt.global_position)
	enemy.set_defending(true)   # it has to be reasserted every tick (see Actor.sim_tick)
