class_name ArenaSpec
extends RefCounted
## Declarative description of a fight. The Arena reads it and sets up the scenario.
## It is the benchmark harness's unit of work: one ArenaSpec = one episode.

enum Opponent { NONE, HUMAN, BOT }

var level_name: String = "level_01"
## Who takes the "player" side: nobody, a human at the keyboard, or the bot.
var opponent_kind: int = Opponent.BOT
## FSM enemies to instance, as [{"type": "A", "count": 2}, ...].
var fsm_enemies: Array = []
## How many trained agents take part.
var agent_count: int = 1
## Genome the agents load. If null, random weights are used.
var agent_genome: Genome = null
var ga_config: GAConfig = null
## Fitness function weights for THIS episode. If null, the ones in
## Fitness are used. It travels here and not in a mutable global because the SimPool runs several
## arenas at once: with shared state, changing the weights to train
## would also alter the episodes being evaluated.
var fitness_weights: Fitness.Weights = null
var seed: int = 0
var max_ticks: int = GameConfig.MAX_EPISODE_TICKS

## Whether the episode ends when a side has nobody left alive.
##
## It is true in ALL the benchmark scenarios: there, the end of a side is
## exactly the condition being measured. The wave match sets it to false
## because between one wave and the next the enemy side is legitimately empty; there the
## end is decided by the wave director or the player's death.
var finish_on_side_wipe: bool = true

## IMPORTANT MODELING:
## In the game, enemies A/B/C and the agent are all the player's enemies.
## But the benchmark scenarios ("one Type A enemy vs 1 agent") pit them
## AGAINST EACH OTHER. When this is true, the FSM enemies are placed on the side
## opposite the agent so they can fight. In the playable match it is false and
## they all share a side against the human player.
var fsm_opposes_agent: bool = true

## Readable label of the scenario, for the CSV.
var scenario_id: String = "custom"
var scenario_label: String = "Custom scenario"


static func create(p_scenario_id: String, p_label: String) -> ArenaSpec:
	var s := ArenaSpec.new()
	s.scenario_id = p_scenario_id
	s.scenario_label = p_label
	return s


func with_enemies(type_id: String, count: int) -> ArenaSpec:
	fsm_enemies.append({"type": type_id, "count": count})
	return self


func total_fsm_enemies() -> int:
	var n := 0
	for e in fsm_enemies:
		n += int(e.get("count", 0))
	return n


func duplicate_spec() -> ArenaSpec:
	var s := ArenaSpec.new()
	s.level_name = level_name
	s.opponent_kind = opponent_kind
	s.fsm_enemies = fsm_enemies.duplicate(true)
	s.agent_count = agent_count
	s.agent_genome = agent_genome
	s.ga_config = ga_config
	s.fitness_weights = fitness_weights
	s.seed = seed
	s.max_ticks = max_ticks
	s.finish_on_side_wipe = finish_on_side_wipe
	s.fsm_opposes_agent = fsm_opposes_agent
	s.scenario_id = scenario_id
	s.scenario_label = scenario_label
	return s
