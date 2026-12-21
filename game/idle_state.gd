class_name IdleState
extends EnemyState
## State with no target in sight.
##
## If the profile patrols (Types A and C) it moves to random walkable points.
## If not (Type B) it stays fixed, sweeping its vision cone, which is what makes
## a turret remain a threat without moving.

const REPICK_TICKS := 150      # 2.5 s before picking another patrol point
const SCAN_SPEED := 0.9        # rad/s of the watch sweep

var _patrol_point: Vector2 = Vector2.ZERO
var _has_point: bool = false


func enter() -> void:
	enemy.stop()
	_has_point = false


func update(delta: float) -> void:
	# Detection: top priority.
	if aware():
		# Sound cue when detected. In a fast top-down game it is game
		# information, not decoration: you find out you were seen without having to look
		# at that side of the screen.
		Audio.play("alert", enemy.global_position)
		machine.change_to(enemy.profile.detect_state)
		return
	if try_transition_to_potion():
		return

	# The healer goes into support even if it does not see the enemy: its job depends on the
	# state of its allies, not on having the rival in front of it.
	if machine.has(StateMachine.SUPPORT) and enemy.wounded_ally() != null:
		machine.change_to(StateMachine.SUPPORT)
		return

	if not enemy.profile.patrols or enemy.move_speed <= 0.0:
		# Static watch: it turns the cone slowly.
		enemy.facing = enemy.facing.rotated(SCAN_SPEED * delta)
		enemy.stop()
		return

	if not _has_point or machine.ticks_in_state % REPICK_TICKS == 0:
		_patrol_point = enemy.pick_patrol_point()
		_has_point = true
	enemy.pathing.set_goal(_patrol_point)
	var dir := enemy.pathing.steer()
	if dir == Vector2.ZERO:
		_has_point = false
		enemy.stop()
	else:
		# At half speed: patrolling is not chasing.
		enemy.move_in_direction(dir, 0.55)
