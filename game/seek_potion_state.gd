class_name SeekPotionState
extends EnemyState
## Seek potion (BuscarPocion) - Type A and Type C.
##
## A* path to the nearest available potion. The Arena resolves the pickup
## by proximity; enemies consume it on the spot (unlike the
## player, who keeps it in the inventory and decides when to use it).

const GIVE_UP_TICKS := 600     # 10 s searching without success -> gives up


func enter() -> void:
	enemy.pathing.clear_goal()


func update(_delta: float) -> void:
	# Already healed (picked up the potion): back to combat.
	if not enemy.is_low_health():
		_return_to_combat()
		return

	var potion := enemy.nearest_potion()
	if potion == null or machine.ticks_in_state > GIVE_UP_TICKS:
		# None left: fighting on wounded is better than standing still.
		_return_to_combat()
		return

	enemy.pathing.set_goal(potion.global_position)
	var dir := enemy.pathing.steer()
	if dir == Vector2.ZERO:
		_return_to_combat()
		return
	enemy.move_in_direction(dir)

	# If the target catches it while it runs off to heal, Type A defends itself
	# the only way it knows: by hitting.
	if enemy.profile.can_melee and target_distance() <= enemy.profile.melee_range:
		var tgt := target()
		if tgt != null and tgt.alive:
			enemy.try_melee(tgt.global_position - enemy.global_position)


func _return_to_combat() -> void:
	if aware():
		machine.change_to(enemy.profile.detect_state)
	else:
		machine.change_to(StateMachine.IDLE)
