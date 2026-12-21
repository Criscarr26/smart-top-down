class_name Trainer
extends Node
## Neuroevolution training loop with an incremental curriculum.
##
## Implements the generational loop (initialization -> simulation -> evaluation
## -> reproduction -> repetition -> validation) with seeding between stages: the
## training advances scenario by scenario and each stage STARTS WITH THE
## BEST AGENT FROM THE PREVIOUS ONE, instead of starting from scratch every time.
##
## Curriculum stages, in the order the curriculum requires:
##   1. against enemy Type A
##   2. against enemy Type B
##   3. against enemy Type C
##   4. against "human player" (stand-in bot, see ScriptedBot)

signal stage_started(stage_index: int, stage_name: String)
signal generation_completed(stage_index: int, generation: int, stats: Dictionary)
signal training_finished(best: Genome)

var config: GAConfig
var pool: SimPool
var population: Population

## Level used in each stage. The three training levels are rotated so the
## agent does not memorize the geometry of just one; the validation level is left
## out on purpose.
var training_levels: Array = []
var log_enabled: bool = true

## Fitness weights used for training. null = the ones documented in Fitness.
## The "Entrenar agente" screen puts the ones the user edits here.
var fitness_weights: Fitness.Weights = null
## Length of each training episode, in ticks.
var episode_ticks: int = GameConfig.TRAINING_EPISODE_TICKS

## Stop request. It is checked BETWEEN generations, not inside the batch: the
## SimPool cannot cancel arenas halfway and cutting it would leave slots taken and
## an unresolved `await`. The current batch finishes (seconds) and it exits there,
## returning the best genome found up to that point.
var abort: bool = false
## Cooperative pause. It is checked between generations, at the same point as
## `abort`: leaving a batch halfway would require cancelling arenas, and the SimPool
## cannot do that without keeping slots taken.
var paused: bool = false

## Raw results of the last batch, so the generation can be summarized with real
## data (wins, ticks, actions) instead of only the fitness.
var _last_results: Array = []

var _net_template: NeuralNetwork
var _frozen: Dictionary = {}
var _stage_bests: Array = []
var _curve: Array = []


func _init(p_config: GAConfig, p_pool: SimPool) -> void:
	config = p_config
	pool = p_pool
	name = "Trainer"
	training_levels = LevelMaps.training_levels()


## Default stages: the curriculum's 4 base opponents.
static func default_curriculum() -> Array:
	return [
		{"name": "vs_tipo_A", "type": "A", "count": 1, "opponent": ArenaSpec.Opponent.NONE},
		{"name": "vs_tipo_B", "type": "B", "count": 1, "opponent": ArenaSpec.Opponent.NONE},
		{"name": "vs_tipo_C", "type": "C", "count": 1, "opponent": ArenaSpec.Opponent.NONE},
		{"name": "vs_humano_bot", "type": "", "count": 0, "opponent": ArenaSpec.Opponent.BOT},
		# Fifth stage, added with Type D. It goes last because it is the only one
		# that requires prioritizing between two targets, and seeding it with an agent that
		# already knows how to fight is what gives it some chance of figuring that out.
		{"name": "vs_escolta_D", "type": "", "count": 0, "opponent": ArenaSpec.Opponent.NONE,
			"squad": [{"type": "A", "count": 1}, {"type": "D", "count": 1}]},
	]


## Trains the full curriculum and returns the best final genome.
func train(curriculum: Array = []) -> Genome:
	if curriculum.is_empty():
		curriculum = default_curriculum()

	_net_template = NeuralNetwork.new(config.topology())
	population = Population.new(config, _net_template.param_count(), {})
	_stage_bests.clear()
	_curve.clear()

	var carried: Genome = null
	for stage_index in curriculum.size():
		if abort:
			break
		var stage: Dictionary = curriculum[stage_index]
		stage_started.emit(stage_index, str(stage.get("name", "etapa")))

		# The freeze mask is recomputed in each stage: which sensors are
		# irrelevant depends on the stage's opponent, not on the whole run.
		_frozen = _build_frozen_set(stage)
		population.frozen = _frozen

		if carried == null:
			population.initialize()
		else:
			# Seeding between stages: seed with the best of the previous stage.
			population.seed_from(carried)

		for gen in config.generations:
			var specs := _build_generation_specs(stage, stage_index, gen)
			var results: Array = await pool.run_batch(specs)
			_assign_fitness(results)
			var stats := _generation_stats(stage_index, gen, str(stage.get("name", "")))
			_curve.append(stats)
			generation_completed.emit(stage_index, gen, stats)
			if log_enabled:
				print("  [%s] gen %2d/%d  best=%8.2f  mean=%8.2f"
						% [stage.get("name", ""), gen + 1, config.generations,
						stats["mejor"], stats["medio"]])
			if abort:
				break
			while paused and not abort:
				await get_tree().process_frame
			if abort:
				break
			# In the last generation there is no need to reproduce.
			if gen < config.generations - 1:
				population.evolve()

		var stage_best := population.best()
		if stage_best != null:
			carried = stage_best.clone()
			_stage_bests.append({"etapa": stage.get("name", ""), "fitness": carried.fitness})

	training_finished.emit(carried)
	return carried


## One spec per individual and per episode. The individual's index travels in the
## seed so two individuals of the same generation do not play identical
## matches, but the whole generation is reproducible.
func _build_generation_specs(stage: Dictionary, stage_index: int, generation: int) -> Array:
	var specs: Array = []
	for i in population.genomes.size():
		for e in config.episodes_per_individual:
			var spec := ArenaSpec.create("train_%s" % stage.get("name", ""), "Training")
			# Rotates the three training levels between episodes.
			spec.level_name = training_levels[(generation + e) % training_levels.size()]
			spec.opponent_kind = int(stage.get("opponent", ArenaSpec.Opponent.NONE))
			var type_id := str(stage.get("type", ""))
			if type_id != "" and int(stage.get("count", 0)) > 0:
				spec.with_enemies(type_id, int(stage.get("count", 1)))
			# A stage can pit SEVERAL types at once (the healer's
			# escort). The "type" field covers the single-type case, which is
			# the four base stages; "squad" covers the rest.
			if stage.get("squad") is Array:
				for entrada in (stage["squad"] as Array):
					spec.with_enemies(str((entrada as Dictionary).get("type", "A")),
							int((entrada as Dictionary).get("count", 1)))
			spec.agent_count = 1
			spec.agent_genome = population.genomes[i]
			spec.ga_config = config
			spec.fsm_opposes_agent = true
			spec.fitness_weights = fitness_weights
			spec.seed = _episode_seed(stage_index, generation, i, e)
			spec.max_ticks = episode_ticks
			specs.append(spec)
	return specs


func _episode_seed(stage_index: int, generation: int, individual: int, episode: int) -> int:
	# A simple mix, but enough to decorrelate the four dimensions.
	return int(Rng.get_seed()) \
			+ stage_index * 1_000_003 \
			+ generation * 10_007 \
			+ individual * 101 \
			+ episode * 7


## An individual's fitness is the MEAN of its episodes. Using the maximum
## would reward whoever got lucky with an easy seed, and the GA would end up
## selecting by luck instead of by policy.
func _assign_fitness(results: Array) -> void:
	_last_results = results
	var per_individual: int = maxi(1, config.episodes_per_individual)
	for i in population.genomes.size():
		var genome: Genome = population.genomes[i]
		var total := 0.0
		var counted := 0
		for e in per_individual:
			var idx: int = i * per_individual + e
			if idx >= results.size():
				continue
			var r = results[idx]
			if r == null or not (r is Dictionary):
				continue
			total += float(r.get("fitness", 0.0))
			counted += 1
			if e == 0:
				genome.stats = r
		genome.fitness = 0.0 if counted == 0 else total / float(counted)


## Generation summary. Besides the fitness it includes what really happened in
## the episodes: how many were won, how many ticks were simulated and what the
## decisions were spent on. Without this, a metrics panel could only show the
## fitness, which is a unitless number; with this it can show "wins 40%".
func _generation_stats(stage_index: int, generation: int, stage_name: String) -> Dictionary:
	var ranked := Selection.sorted_by_fitness(population.genomes)
	var victorias := 0
	var episodios := 0
	var ticks := 0
	var kills := 0
	var acciones: Dictionary = {}
	for r in _last_results:
		if not (r is Dictionary):
			continue
		var d := r as Dictionary
		episodios += 1
		ticks += int(d.get("ticks", 0))
		kills += int(d.get("kills_agente", 0))
		if str(d.get("ganador", "")) == "agente":
			victorias += 1
		var mezcla = d.get("mezcla_acciones", null)
		if mezcla is Dictionary:
			for k in (mezcla as Dictionary):
				acciones[k] = float(acciones.get(k, 0.0)) + float((mezcla as Dictionary)[k])
	for k in acciones:
		acciones[k] = float(acciones[k]) / float(maxi(1, episodios))

	return {
		"etapa_idx": stage_index,
		"etapa": stage_name,
		"generacion": generation,
		"mejor": (ranked[0] as Genome).fitness if not ranked.is_empty() else 0.0,
		"medio": population.average_fitness(),
		"peor": (ranked[ranked.size() - 1] as Genome).fitness if not ranked.is_empty() else 0.0,
		"episodios": episodios,
		"victorias": victorias,
		"tasa_victoria": 0.0 if episodios == 0 else float(victorias) / float(episodios),
		"ticks": ticks,
		"kills": kills,
		"acciones": acciones,
	}


## Freezes the weights of the sensors irrelevant to THIS stage
## (irrelevant-sensor freezing). It only freezes a sensor if it is irrelevant in
## ALL the levels the stage rotates: if it matters in any, it has to keep
## being optimized.
func _build_frozen_set(stage: Dictionary) -> Dictionary:
	# The only opponent that can defend is Type B; the human's stand-in bot
	# also blocks when under pressure.
	var opponent_type := str(stage.get("type", ""))
	var opponent_can_defend: bool = opponent_type == "B" \
			or int(stage.get("opponent", ArenaSpec.Opponent.NONE)) == ArenaSpec.Opponent.BOT
	if stage.get("squad") is Array:
		for entrada in (stage["squad"] as Array):
			if str((entrada as Dictionary).get("type", "")) == "B":
				opponent_can_defend = true

	var common: Array = []
	var first := true
	for level_name in training_levels:
		var data := LevelMaps.by_name(level_name)
		var irrelevant := AgentSensors.irrelevant_for_stage(data, opponent_can_defend)
		if first:
			common = irrelevant.duplicate()
			first = false
		else:
			common = common.filter(func(s): return irrelevant.has(s))

	if log_enabled:
		if common.is_empty():
			print("  [%s] no frozen sensors" % stage.get("name", ""))
		else:
			var names: Array = common.map(func(s: int) -> String: return AgentSensors.NAMES[s])
			print("  [%s] frozen sensors (irrelevant-sensor freezing): %s"
					% [stage.get("name", ""), ", ".join(names)])
	return Mutation.frozen_set(_net_template, common)


## Full convergence curve, for plotting.
func convergence_curve() -> Array:
	return _curve


func stage_summary() -> Array:
	return _stage_bests
