class_name ChaseState
extends EnemyState
## Chase - Type A.
##
## It heads to the target's last known position using A*. If it gets it
## within melee range it switches to Attack; if it loses it and its memory runs out, it goes back to
## Idle.


func enter() -> void:
	enemy.pathing.clear_goal()


func update(_delta: float) -> void:
	if not aware():
		machine.change_to(StateMachine.IDLE)
		return
	if try_transition_to_potion():
		return

	var dist := target_distance()
	if enemy.profile.can_melee and dist <= enemy.profile.melee_range:
		machine.change_to(StateMachine.MELEE)
		return

	# It chases the last known position, not the current one: if the target
	# hid behind a wall, the enemy goes where it last saw it instead
	# of passing through the geometry by magic.
	enemy.pathing.set_goal(enemy.vision.last_known_position)
	var dir := enemy.pathing.steer()
	if dir == Vector2.ZERO:
		# Reached the last known position and nobody is there: forget and patrol.
		enemy.vision.forget()
		machine.change_to(StateMachine.IDLE)
		return
	enemy.move_in_direction(dir)
