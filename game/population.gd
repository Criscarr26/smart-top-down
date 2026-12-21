class_name Population
extends RefCounted
## The genetic algorithm's population and its generational loop:
##   initialization -> simulation -> evaluation -> reproduction -> repetition
## (the generational loop). Simulation and evaluation are done by the Trainer;
## this class takes care of reproduction.

var config: GAConfig
var genomes: Array = []
var generation: int = 0
## Indexes of parameters excluded from crossover and mutation (frozen sensors).
var frozen: Dictionary = {}

var _param_count: int = 0
## One entry per generation: best / mean / worst fitness. To plot the
## convergence curve.
var history: Array = []


func _init(p_config: GAConfig, param_count: int, frozen_set: Dictionary = {}) -> void:
	config = p_config
	_param_count = param_count
	frozen = frozen_set


func initialize() -> void:
	genomes.clear()
	generation = 0
	history.clear()
	for _i in config.population_size:
		genomes.append(Genome.create(_param_count, config.init_mode, config.init_scale))


## Seeds the population from an already trained individual.
##
## Implements seeding between stages: "when starting the training of a
## scenario, take the best agent from the previous one". The elite goes in intact and the
## rest are mutated copies of it, so the new population starts
## around a solution that already works instead of from scratch.
func seed_from(seed_genome: Genome) -> void:
	genomes.clear()
	generation = 0
	history.clear()
	genomes.append(seed_genome.clone())
	while genomes.size() < config.population_size:
		var child := seed_genome.clone()
		child.fitness = 0.0
		# Stronger mutation than the routine one: diversity is needed to
		# adapt to the new scenario, not just to refine the previous one.
		Mutation.apply(child, config.mutation_mode,
				minf(1.0, config.mutation_rate * 2.0),
				config.mutation_strength, frozen)
		genomes.append(child)


func best() -> Genome:
	if genomes.is_empty():
		return null
	var top: Genome = genomes[0]
	for g in genomes:
		if (g as Genome).fitness > top.fitness:
			top = g
	return top


func average_fitness() -> float:
	if genomes.is_empty():
		return 0.0
	var total := 0.0
	for g in genomes:
		total += (g as Genome).fitness
	return total / float(genomes.size())


## Reproduction: elitism + selection + crossover + mutation. Call AFTER
## assigning fitness to every individual.
func evolve() -> void:
	var ranked := Selection.sorted_by_fitness(genomes)
	_record_history(ranked)

	# Elitism: the best pass through untouched. Without this, an unlucky crossover
	# can lose the generation's best genome and the maximum fitness drops
	# between generations, which should never happen.
	var next_gen: Array = []
	for i in mini(config.elite_count, ranked.size()):
		next_gen.append((ranked[i] as Genome).clone())

	# Breeding pool: the top fraction according to the selection rate.
	var pool_size: int = maxi(2, int(round(ranked.size() * config.selection_rate)))
	var pool: Array = ranked.slice(0, mini(pool_size, ranked.size()))

	while next_gen.size() < config.population_size:
		var parent_a := Selection.pick(pool, config.selection_mode, config.tournament_size)
		var parent_b := Selection.pick(pool, config.selection_mode, config.tournament_size)
		if parent_a == null or parent_b == null:
			break
		var child := Crossover.combine(parent_a, parent_b, config.crossover_mode, frozen)
		Mutation.apply(child, config.mutation_mode, config.mutation_rate,
				config.mutation_strength, frozen)
		child.fitness = 0.0
		next_gen.append(child)

	genomes = next_gen
	generation += 1


func _record_history(ranked: Array) -> void:
	if ranked.is_empty():
		return
	history.append({
		"generacion": generation,
		"mejor": (ranked[0] as Genome).fitness,
		"medio": average_fitness(),
		"peor": (ranked[ranked.size() - 1] as Genome).fitness,
	})


func history_rows() -> Array:
	return history
