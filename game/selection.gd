class_name Selection
extends RefCounted
## Selection techniques. Two are implemented so they can be compared, and they are
## variable (vi) of the quantitative benchmark.

enum Mode { TOURNAMENT, ROULETTE }

const MODE_NAMES := {
	Mode.TOURNAMENT: "torneo",
	Mode.ROULETTE: "ruleta",
}


static func mode_name(mode: int) -> String:
	return MODE_NAMES.get(mode, "desconocido")


static func mode_from_name(text: String) -> int:
	for k in MODE_NAMES:
		if MODE_NAMES[k] == text:
			return k
	return Mode.TOURNAMENT


static func pick(population: Array, mode: int, tournament_size: int = 3) -> Genome:
	if population.is_empty():
		return null
	match mode:
		Mode.ROULETTE:
			return _roulette(population)
		_:
			return _tournament(population, tournament_size)


## Tournament: takes k random individuals and returns the best. Selective pressure
## adjustable with k, and immune to the fitness scale (it only compares).
static func _tournament(population: Array, k: int) -> Genome:
	var size := population.size()
	var best: Genome = population[Rng.randi_range(0, size - 1)]
	for _i in range(1, maxi(1, k)):
		var challenger: Genome = population[Rng.randi_range(0, size - 1)]
		if challenger.fitness > best.fitness:
			best = challenger
	return best


## Roulette: probability proportional to fitness.
##
## This project's fitness can be NEGATIVE (an agent that only takes
## damage scores below zero), and a roulette with negative weights makes no
## sense. That is why the whole population is shifted so the worst is worth 0 and
## an epsilon is added, so that even the worst individual keeps a
## minimum probability of reproducing and diversity is not lost all at once.
static func _roulette(population: Array) -> Genome:
	var min_fitness := INF
	for g in population:
		min_fitness = minf(min_fitness, (g as Genome).fitness)
	var epsilon := 0.001
	var total := 0.0
	for g in population:
		total += ((g as Genome).fitness - min_fitness) + epsilon
	if total <= 0.0:
		return population[Rng.randi_range(0, population.size() - 1)]

	var r := Rng.randf() * total
	var acc := 0.0
	for g in population:
		acc += ((g as Genome).fitness - min_fitness) + epsilon
		if r <= acc:
			return g
	return population[population.size() - 1]


## Sorts from best to worst (non-destructive).
static func sorted_by_fitness(population: Array) -> Array:
	var copy := population.duplicate()
	copy.sort_custom(func(a: Genome, b: Genome) -> bool: return a.fitness > b.fitness)
	return copy
