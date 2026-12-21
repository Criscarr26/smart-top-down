class_name Fitness
extends RefCounted
## The agent's performance function.
##
## The reward is a design choice, not a truth. The only thing that is not
## optional is documenting why each weight is worth what it is worth. Here it is.
##
## DESIGN NOTE (important, it came from measuring):
## The first version weighted lifetime at +0.015/tick. With episodes of
## 1800 ticks, an agent that did absolutely nothing scored 27.00, and since
## fighting risks damage (-0.6/point) and death (-30), the whole population
## converged to statue agents: the training log showed
## "mejor=27.00 medio=27.00" for whole stages, that is, zero selective
## pressure. Surviving without fighting was the local optimum, and the GA found it.
##
## The fix has three parts:
##   1. Cut the survival reward a lot (0.015 -> 0.004).
##   2. Add W_TICK_ENGAGED: reward BEING in combat range. It is the
##      shaping term that gives a gradient in the first generations, when no
##      individual manages to deal damage yet and without it all fitness values would be
##      identical.
##   3. Penalize the draw when time runs out, so that letting the clock run
##      stops being an easy way out.
##
## SECOND ADJUSTMENT (also measured):
## With the previous fix the agent was still stuck at the passive value
## (-4.80) against Type B and against the bot. The reason: approaching a turret
## costs ~85 damage, and with W_DAMAGE_TAKEN=-0.6 and W_DEATH=-30 that is -81
## points against the +18 for approaching. Hiding was still optimal.
##
## The defensive penalty was lowered (damage taken -0.6 -> -0.25, death -30 -> -15)
## and the reward for fighting was raised (0.020 -> 0.030). The intended result is
## this hierarchy, which is what makes the GA explore:
##   hiding                ~ -7.8   (worst option)
##   approaching and dying ~ -5.7   (slightly better than hiding)
##   approaching and dealing damage  positive and growing
##   killing               +60 and +40 for victory (dominates everything else)
## Punishing death more produces cowardly agents; punishing it less produces
## suicidal agents. These values are a reasonable starting point, not an
## optimum: tuning them is part of the report's experimental work, and that is what
## the menu's "Entrenar agente" (train agent) screen is for; it edits them live.
##
## Breakdown of the 11 weights:
##  DAMAGE_DEALT  (+1.0/point)   Main signal. It is the only way to win.
##  DAMAGE_TAKEN  (-0.25/point)  Lower than damage dealt on purpose: if
##                               it punished equally or more, fleeing would be optimal.
##  DAMAGE_BLOCKED(+0.35/point)  The "dodge/avoid damage" term. Below
##                               what taking the hit costs, so that
##                               blocking is not better than not being hit.
##  KILL          (+60.0)        Large discrete bonus: defines the goal.
##  DEATH         (-15.0)        Dying hurts, but much less than killing
##                               rewards, or the agent would never take a risk.
##  TICK_ALIVE    (+0.004/tick)  Surviving 30 s is worth ~7 points: a minimal
##                               gradient, not a strategy.
##  TICK_ENGAGED  (+0.030/tick)  Being in combat range is worth 7.5x surviving.
##                               Pushes toward seeking a fight from generation 1.
##  POTION_USED   (+8.0)         Pushes toward discovering the healing mechanic.
##  IDLE_TICK     (-0.004/tick)  Punishes ticks with no action (threshold
##                               thresholding). Rules out the statue agent that way.
##  VICTORY       (+40.0)        Bonus for leaving the field with no live opponents.
##  DRAW          (-15.0)        Draw when time runs out.

const W_DAMAGE_DEALT := 1.0
const W_DAMAGE_TAKEN := -0.25
const W_DAMAGE_BLOCKED := 0.35
const W_KILL := 60.0
const W_DEATH := -15.0
const W_TICK_ALIVE := 0.004
const W_TICK_ENGAGED := 0.030
const W_POTION_USED := 8.0
const W_IDLE_TICK := -0.004
const W_VICTORY := 40.0
const W_DRAW := -15.0

## Distance at which the actor is considered "in combat".
const ENGAGE_RANGE := 210.0


## Description of each editable weight: field name in Weights, label for
## the interface, control limits and a help line.
##
## This list is the ONLY source for the training screen's fields,
## the JSON serialization and the restore button. Adding a new weight
## here makes it appear in all three places without touching anything else; having them
## repeated in the interface was the first thing ruled out, because a weight that
## exists in the code but not in the form is invisible and goes undocumented.
const FIELDS := [
	{"key": "damage_dealt", "label": "Damage dealt", "unidad": "per point",
		"min": 0.0, "max": 5.0, "step": 0.05,
		"hint": "Main signal: it is the only way to win."},
	{"key": "damage_taken", "label": "Damage taken", "unidad": "per point",
		"min": -3.0, "max": 0.0, "step": 0.05,
		"hint": "If it punishes as much as or more than damage dealt, fleeing becomes optimal."},
	{"key": "damage_blocked", "label": "Damage blocked", "unidad": "per point",
		"min": 0.0, "max": 3.0, "step": 0.05,
		"hint": "The 'avoid damage' term. Below what the hit costs."},
	{"key": "kill", "label": "Kill an opponent", "unidad": "bonus",
		"min": 0.0, "max": 200.0, "step": 1.0,
		"hint": "Large discrete bonus: it is what defines the goal."},
	{"key": "death", "label": "Die", "unidad": "penalty",
		"min": -100.0, "max": 0.0, "step": 1.0,
		"hint": "Very negative produces cowardly agents; near zero, suicidal ones."},
	{"key": "tick_alive", "label": "Stay alive", "unidad": "per tick",
		"min": -0.05, "max": 0.05, "step": 0.001,
		"hint": "Raising it a lot creates the statue agent: hiding becomes optimal."},
	{"key": "tick_engaged", "label": "Be in combat", "unidad": "per tick",
		"min": -0.05, "max": 0.2, "step": 0.001,
		"hint": "Shaping term: it gives a gradient before anyone knows how to deal damage."},
	{"key": "potion_used", "label": "Use a potion", "unidad": "bonus",
		"min": -20.0, "max": 40.0, "step": 0.5,
		"hint": "It pushes toward discovering the healing mechanic."},
	{"key": "idle_tick", "label": "Tick with no action", "unidad": "per tick",
		"min": -0.05, "max": 0.05, "step": 0.001,
		"hint": "It only builds up with threshold-based thresholding, which may not act."},
	{"key": "victory", "label": "Win the episode", "unidad": "bonus",
		"min": 0.0, "max": 200.0, "step": 1.0,
		"hint": "Paid when no opponents are left alive."},
	{"key": "draw", "label": "Draw on time", "unidad": "penalty",
		"min": -100.0, "max": 50.0, "step": 1.0,
		"hint": "If positive, running out the clock becomes a strategy."},
	{"key": "engage_range", "label": "Combat radius", "unidad": "pixels",
		"min": 40.0, "max": 600.0, "step": 10.0,
		"hint": "Distance at which it counts as 'in combat'. It affects the shaping."},
]


## The weights as an editable object, so they can be changed without touching the code.
##
## It travels PER EPISODE inside ArenaSpec and not in a mutable global variable, on
## purpose: the SimPool runs up to 16 arenas at once, and with shared state
## you could not train with some weights while the rest of the project evaluates with
## the usual ones, nor reproduce a run from its seed.
##
## The default values are exactly the constants above, so a
## freshly created Weights gives results identical to the previous version, which
## called the constants directly. The already delivered Excel file staying
## reproducible depends on that.
class Weights extends RefCounted:
	var damage_dealt: float = Fitness.W_DAMAGE_DEALT
	var damage_taken: float = Fitness.W_DAMAGE_TAKEN
	var damage_blocked: float = Fitness.W_DAMAGE_BLOCKED
	var kill: float = Fitness.W_KILL
	var death: float = Fitness.W_DEATH
	var tick_alive: float = Fitness.W_TICK_ALIVE
	var tick_engaged: float = Fitness.W_TICK_ENGAGED
	var potion_used: float = Fitness.W_POTION_USED
	var idle_tick: float = Fitness.W_IDLE_TICK
	var victory: float = Fitness.W_VICTORY
	var draw: float = Fitness.W_DRAW
	var engage_range: float = Fitness.ENGAGE_RANGE

	func duplicate_weights() -> Weights:
		var w := Weights.new()
		for f in Fitness.FIELDS:
			w.set(str(f["key"]), get(str(f["key"])))
		return w

	func to_dict() -> Dictionary:
		var d := {}
		for f in Fitness.FIELDS:
			d[str(f["key"])] = float(get(str(f["key"])))
		return d

	## Reads only the known keys: a JSON from another version or written by hand cannot
	## inject stray fields or break the load because of an extra key.
	func apply_dict(d: Dictionary) -> void:
		for f in Fitness.FIELDS:
			var key := str(f["key"])
			if d.has(key):
				set(key, clampf(float(d[key]), float(f["min"]), float(f["max"])))

	static func from_dict(d: Dictionary) -> Weights:
		var w := Weights.new()
		w.apply_dict(d)
		return w

	## True if any weight differs from the default value. The interface uses it to
	## warn that the results are no longer comparable with the Excel file's.
	func is_modified() -> bool:
		var base := Weights.new()
		for f in Fitness.FIELDS:
			var key := str(f["key"])
			if not is_equal_approx(float(get(key)), float(base.get(key))):
				return true
		return false


## Default weights, the ones documented above.
static func defaults() -> Weights:
	return Weights.new()


static func evaluate(agent: Actor, victory: bool, draw: bool = false,
		idle_ticks: int = 0, w: Weights = null) -> float:
	if w == null:
		w = Weights.new()
	var score := 0.0
	score += agent.damage_dealt * w.damage_dealt
	score += agent.damage_taken * w.damage_taken
	score += agent.damage_blocked * w.damage_blocked
	score += float(agent.kills) * w.kill
	score += float(agent.deaths) * w.death
	score += float(agent.ticks_alive) * w.tick_alive
	score += float(agent.ticks_engaged) * w.tick_engaged
	score += float(agent.potions_used) * w.potion_used
	score += float(idle_ticks) * w.idle_tick
	if victory:
		score += w.victory
	if draw:
		score += w.draw
	return score


## Term-by-term breakdown, so the report can show what an agent's
## fitness is made of and not just the final number.
static func breakdown(agent: Actor, victory: bool, draw: bool = false,
		idle_ticks: int = 0, w: Weights = null) -> Dictionary:
	if w == null:
		w = Weights.new()
	return {
		"dano_hecho": agent.damage_dealt * w.damage_dealt,
		"dano_recibido": agent.damage_taken * w.damage_taken,
		"dano_bloqueado": agent.damage_blocked * w.damage_blocked,
		"kills": float(agent.kills) * w.kill,
		"muertes": float(agent.deaths) * w.death,
		"tiempo_vida": float(agent.ticks_alive) * w.tick_alive,
		"en_combate": float(agent.ticks_engaged) * w.tick_engaged,
		"pociones": float(agent.potions_used) * w.potion_used,
		"inactividad": float(idle_ticks) * w.idle_tick,
		"victoria": w.victory if victory else 0.0,
		"empate": w.draw if draw else 0.0,
		"total": evaluate(agent, victory, draw, idle_ticks, w),
	}
