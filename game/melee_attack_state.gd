class_name MeleeAttackState
extends EnemyState
## Attack - melee. Used by Type A and, as a forced point-blank counterattack,
## by Type C.
##
## It exits with hysteresis (1.35x the entry range) to avoid flickering
## Attack <-> Chase when the target hovers right at the edge of the range.

const EXIT_HYSTERESIS := 1.35


func update(_delta: float) -> void:
	if not aware():
		machine.change_to(StateMachine.IDLE)
		return
	if try_transition_to_potion():
		return

	var tgt := target()
	if tgt == null or not tgt.alive:
		machine.change_to(StateMachine.IDLE)
		return

	var dist := target_distance()
	if dist > enemy.profile.melee_range * EXIT_HYSTERESIS:
		# Type C goes back to its ranged game; Type A resumes the hunt.
		machine.change_to(StateMachine.FLEE if enemy.profile.can_flee else StateMachine.CHASE)
		return

	enemy.face_towards(tgt.global_position)
	enemy.stop()
	enemy.try_melee(tgt.global_position - enemy.global_position)
