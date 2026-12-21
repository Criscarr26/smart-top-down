class_name ScenarioCatalog
extends RefCounted
## The 10 base validation scenarios, in order of increasing difficulty.

## How many enemies count as "several".
const MANY_ENEMIES := 3
## How many agents count as "several agents".
const MANY_AGENTS := 3

## Default evaluation level. It is the VALIDATION level, not one of the three
## training levels: performance is measured on a level the agent never saw;
## evaluating on a trained one would measure memory of the map instead of
## policy.
const DEFAULT_EVAL_LEVEL := "validation"


static func all(ga_config: GAConfig, genome: Genome,
		level_name: String = DEFAULT_EVAL_LEVEL) -> Array:
	var specs: Array = []

	specs.append(_make("s01_A_1v1", "One Type A enemy vs 1 agent",
			ga_config, genome, level_name, [{"type": "A", "count": 1}], 1))
	specs.append(_make("s02_B_1v1", "One Type B enemy vs 1 agent",
			ga_config, genome, level_name, [{"type": "B", "count": 1}], 1))
	specs.append(_make("s03_C_1v1", "One Type C enemy vs 1 agent",
			ga_config, genome, level_name, [{"type": "C", "count": 1}], 1))
	specs.append(_make("s04_humano_1v1", "One human player (bot) vs 1 agent",
			ga_config, genome, level_name, [], 1, ArenaSpec.Opponent.BOT))
	specs.append(_make("s05_A_varios", "Several Type A enemies vs 1 agent",
			ga_config, genome, level_name, [{"type": "A", "count": MANY_ENEMIES}], 1))
	specs.append(_make("s06_B_varios", "Several Type B enemies vs 1 agent",
			ga_config, genome, level_name, [{"type": "B", "count": MANY_ENEMIES}], 1))
	specs.append(_make("s07_C_varios", "Several Type C enemies vs 1 agent",
			ga_config, genome, level_name, [{"type": "C", "count": MANY_ENEMIES}], 1))
	specs.append(_make("s08_mixto_1agente", "Several of every enemy vs 1 agent",
			ga_config, genome, level_name,
			[{"type": "A", "count": 2}, {"type": "B", "count": 2}, {"type": "C", "count": 2}], 1))
	specs.append(_make("s09_mixto_varios", "Several of every enemy vs several agents",
			ga_config, genome, level_name,
			[{"type": "A", "count": 2}, {"type": "B", "count": 2}, {"type": "C", "count": 2}],
			MANY_AGENTS))
	specs.append(_make("s10_humano_varios", "One human player (bot) vs several agents",
			ga_config, genome, level_name, [], MANY_AGENTS, ArenaSpec.Opponent.BOT))

	# --- Scenarios with Type D (healer) -------------------------------------
	# They come AFTER the ten base scenarios and do not replace them: s01-s10
	# are the ones the scenario catalog requires, and renumbering them would
	# break comparability with earlier runs. These three measure something the
	# others cannot: whether the agent learns to PRIORITIZE. While the healer
	# lives, damage dealt to the chaser is undone, so killing in the wrong
	# order looks a lot like doing nothing.
	specs.append(_make("s11_D_1v1", "One Type D enemy (healer) vs 1 agent",
			ga_config, genome, level_name, [{"type": "D", "count": 1}], 1))
	specs.append(_make("s12_escolta", "Two Type A escorted by a healer vs 1 agent",
			ga_config, genome, level_name,
			[{"type": "A", "count": 2}, {"type": "D", "count": 1}], 1))
	specs.append(_make("s13_mixto_sanador", "One of each type, healer included, vs 1 agent",
			ga_config, genome, level_name,
			[{"type": "A", "count": 2}, {"type": "B", "count": 1},
			{"type": "C", "count": 1}, {"type": "D", "count": 1}], 1))

	return specs


static func _make(id: String, label: String, ga_config: GAConfig, genome: Genome,
		level_name: String, enemies: Array, agent_count: int,
		opponent: int = ArenaSpec.Opponent.NONE) -> ArenaSpec:
	var s := ArenaSpec.create(id, label)
	s.level_name = level_name
	s.ga_config = ga_config
	s.agent_genome = genome
	s.agent_count = agent_count
	s.opponent_kind = opponent
	s.fsm_enemies = enemies.duplicate(true)
	s.fsm_opposes_agent = true
	s.max_ticks = GameConfig.MAX_EPISODE_TICKS
	return s


## Scenarios that use the bot standing in for the human. They are listed
## separately so the report can mark them as "SIMULATED human opponent".
static func bot_substituted_ids() -> Array:
	return ["s04_humano_1v1", "s10_humano_varios"]
