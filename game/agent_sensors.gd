class_name AgentSensors
extends RefCounted
## The 7 sensors that make up the network's input layer (above the minimum of 5
## the agent design requires).
##
## ALL of them come out normalized: six in [0, 1] and the angle in [-1, 1]. This is
## input and output normalization and it is not cosmetic: if one sensor delivered raw
## pixels (0-320) and another a boolean (0-1), the genetic algorithm would have to
## spend generations just discovering the scale of each weight, and the sensor with the
## large range would dominate the weighted sum by an accident of units.

enum {
	DIST_TO_TARGET = 0,   ## 0 = on top, 1 = beyond useful range
	ANGLE_TO_TARGET = 1,  ## -1 = to the left, 0 = straight ahead, 1 = to the right
	OWN_HEALTH = 2,       ## 0 = dead, 1 = full health
	LINE_OF_SIGHT = 3,    ## 0 = blocked, 1 = clear
	DIST_TO_POTION = 4,   ## 1 = no potion available
	TARGET_SHIELD = 5,    ## opponent's shield, 0..1
	OWN_ATTACK_COOLDOWN = 6,  ## 0 = ready to attack, 1 = just attacked
}

const COUNT := 7

const NAMES := [
	"dist_objetivo", "angulo_objetivo", "salud_propia", "linea_vision",
	"dist_pocion", "escudo_objetivo", "cooldown_propio",
]

## Reference range for normalizing distances.
const MAX_SENSE_RANGE := 420.0


## Indexes of sensors that carry no information in a specific curriculum
## stage. Feeds the GA's freeze mask: the weights of sensors that
## contribute nothing in that stage are not optimized.
##
## It is evaluated PER STAGE and not once for the whole training, because the
## case that really happens in this project is the shield one: only the Type B
## enemy can defend, so during the stages against Type A and against
## Type C the `escudo_objetivo` sensor is 0 on every tick of every
## episode. Optimizing its weights there is fitting noise, and that fit
## then gets in the way in the stage against Type B, where the sensor does matter.
##
##   data                 the stage's level
##   opponent_can_defend  whether any opponent in the stage can raise a guard
static func irrelevant_for_stage(data: LevelData, opponent_can_defend: bool) -> Array:
	var frozen: Array = []
	if data.potions.is_empty():
		frozen.append(DIST_TO_POTION)
	if not opponent_can_defend:
		frozen.append(TARGET_SHIELD)
	return frozen


## Reads the world state and returns the network's input vector.
static func read(agent: Actor, target: Actor, potions: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(COUNT)

	var has_target: bool = target != null and is_instance_valid(target) and target.alive

	if has_target:
		var to_target: Vector2 = target.global_position - agent.global_position
		var dist: float = to_target.length()
		out[DIST_TO_TARGET] = clampf(dist / MAX_SENSE_RANGE, 0.0, 1.0)
		out[ANGLE_TO_TARGET] = clampf(agent.facing.angle_to(to_target) / PI, -1.0, 1.0)
		out[LINE_OF_SIGHT] = 1.0 if VisionSensor.has_line_of_sight(agent, target.global_position) else 0.0
		out[TARGET_SHIELD] = target.shield_fraction()
	else:
		out[DIST_TO_TARGET] = 1.0
		out[ANGLE_TO_TARGET] = 0.0
		out[LINE_OF_SIGHT] = 0.0
		out[TARGET_SHIELD] = 0.0

	out[OWN_HEALTH] = agent.health_fraction()

	var nearest := INF
	for p in potions:
		var potion := p as Potion
		if potion == null or not potion.available:
			continue
		nearest = minf(nearest, agent.global_position.distance_to(potion.global_position))
	out[DIST_TO_POTION] = 1.0 if is_inf(nearest) else clampf(nearest / MAX_SENSE_RANGE, 0.0, 1.0)

	# The larger of the two cooldowns: it tells the network whether it has ANYTHING ready.
	var worst_cd: int = maxi(agent.melee_cd, agent.ranged_cd)
	var cd_ref := float(maxi(GameConfig.MELEE_COOLDOWN_TICKS, GameConfig.RANGED_COOLDOWN_TICKS))
	out[OWN_ATTACK_COOLDOWN] = clampf(float(worst_cd) / cd_ref, 0.0, 1.0)

	return out
