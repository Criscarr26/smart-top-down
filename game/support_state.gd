class_name SupportState
extends EnemyState
## Support - Type D (healer).
##
## WHY THIS ENEMY EXISTS. Types A, B and C are all solved with the
## same decision: "get close and hit". None of them changes the ORDER in which it pays
## to kill the others. The healer does: while it is alive, the damage done
## to the chaser gets undone, so the player (and the trained agent) has
## to choose between the immediate threat and the one that multiplies the others. It is
## tactical depth that does not cost a single new combat mechanic.
##
## It is kept deliberately fragile (low health, no melee) so the right
## decision is reachable, not a wall.

## Health fraction below which an ally counts as wounded.
const UMBRAL_HERIDO := 0.92
## How many ticks between choosing again whom to heal. Without this, the healer
## switches patient every tick as soon as two allies are even and ends up
## oscillating between the two without reaching either.
const REELEGIR_TICKS := 30

var _paciente: Actor = null


func enter() -> void:
	_paciente = enemy.wounded_ally(UMBRAL_HERIDO)


func update(_delta: float) -> void:
	if machine.ticks_in_state % REELEGIR_TICKS == 0:
		_paciente = enemy.wounded_ally(UMBRAL_HERIDO)

	# Threat on top of it: surviving comes first, it will heal again later.
	var dist := target_distance()
	if aware() and dist <= enemy.profile.flee_radius and machine.has(StateMachine.FLEE):
		machine.change_to(StateMachine.FLEE)
		return

	if _paciente == null or not is_instance_valid(_paciente) or not _paciente.alive:
		_paciente = enemy.wounded_ally(UMBRAL_HERIDO)
		if _paciente == null:
			# Nobody to heal: it harasses from afar like a mobile turret.
			machine.change_to(StateMachine.RANGED if machine.has(StateMachine.RANGED)
					else StateMachine.IDLE)
			return

	var hacia: Vector2 = _paciente.global_position - enemy.global_position
	var d: float = hacia.length()

	if d > enemy.profile.heal_range:
		# Out of range: approach by path, not in a straight line (there are spikes).
		enemy.pathing.set_goal(_paciente.global_position)
		var dir := enemy.pathing.steer()
		if dir != Vector2.ZERO:
			enemy.move_in_direction(dir)
		else:
			enemy.face_towards(_paciente.global_position)
			enemy.stop()
		return

	# In range: it plants itself and heals. Healing immobilizes, like defending, so
	# it has a cost and can be punished.
	enemy.face_towards(_paciente.global_position)
	enemy.stop()
	var antes: float = _paciente.health
	_paciente.heal(enemy.profile.heal_per_tick)
	enemy.healing_done += _paciente.health - antes
	enemy.healing_target = _paciente


func exit() -> void:
	enemy.healing_target = null
