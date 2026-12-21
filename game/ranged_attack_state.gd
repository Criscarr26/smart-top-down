class_name RangedAttackState
extends EnemyState
## Ranged attack (AtacarADistancia) - Type B and Type C.
##
## Type B shoots without moving (move_speed = 0 and patrols = false).
## Type C repositions to keep its preferred distance and transitions to
## Flee if the target enters its escape radius.


func enter() -> void:
	enemy.pathing.clear_goal()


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

	# Type B: the target gets too close -> guard.
	if enemy.profile.can_defend and dist <= enemy.profile.defend_radius \
			and not enemy.is_shield_broken():
		machine.change_to(StateMachine.DEFEND)
		return

	# Type C: the target gets too close -> flee.
	if enemy.profile.can_flee and dist <= enemy.profile.flee_radius:
		machine.change_to(StateMachine.FLEE)
		return

	enemy.face_towards(tgt.global_position)

	# It only shoots with a clear line of fire: otherwise it repositions. Without this
	# Type B empties its magazine into a pillar.
	if enemy.vision.visible_now:
		enemy.try_ranged(tgt.global_position - enemy.global_position)
		if enemy.profile.patrols and enemy.move_speed > 0.0:
			# Keeps the preferred distance: if it is too far it closes in a little.
			if dist > enemy.profile.preferred_range * 1.25:
				enemy.pathing.set_goal(tgt.global_position)
				enemy.move_in_direction(enemy.pathing.steer(), 0.7)
			else:
				enemy.stop()
		else:
			enemy.stop()
	else:
		if enemy.move_speed > 0.0:
			enemy.pathing.set_goal(enemy.vision.last_known_position)
			enemy.move_in_direction(enemy.pathing.steer(), 0.8)
		else:
			enemy.stop()
