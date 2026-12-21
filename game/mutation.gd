class_name Mutation
extends RefCounted
## Mutation techniques. Two are implemented so they can be compared; they are
## variable (v) of the quantitative benchmark.

enum Mode { GAUSSIAN, RANDOM_RESET }

const MODE_NAMES := {
	Mode.GAUSSIAN: "gaussiana",
	Mode.RANDOM_RESET: "reemplazo_aleatorio",
}


static func mode_name(mode: int) -> String:
	return MODE_NAMES.get(mode, "desconocido")


static func mode_from_name(text: String) -> int:
	for k in MODE_NAMES:
		if MODE_NAMES[k] == text:
			return k
	return Mode.GAUSSIAN


## Mutates the genome IN PLACE.
##   rate     probability per weight of being mutated
##   strength standard deviation (GAUSSIAN) or range of the new value (RESET)
##   frozen   indexes excluded from mutation (irrelevant-sensor freezing)
static func apply(genome: Genome, mode: int, rate: float, strength: float,
		frozen: Dictionary = {}) -> void:
	match mode:
		Mode.RANDOM_RESET:
			_random_reset(genome, rate, strength, frozen)
		_:
			_gaussian(genome, rate, strength, frozen)


## Gaussian: adds normal noise to the existing weight. Local exploration -- it refines
## a policy that already works without destroying it.
static func _gaussian(genome: Genome, rate: float, strength: float, frozen: Dictionary) -> void:
	for i in genome.size():
		if frozen.has(i):
			continue
		if Rng.randf() < rate:
			genome.params[i] = clampf(
					genome.params[i] + Rng.randfn(0.0, strength), -8.0, 8.0)


## Random reset: discards the weight and puts in a new random one. Global
## exploration -- it is what allows escaping a local optimum where Gaussian
## mutation would keep going in circles.
static func _random_reset(genome: Genome, rate: float, strength: float, frozen: Dictionary) -> void:
	for i in genome.size():
		if frozen.has(i):
			continue
		if Rng.randf() < rate:
			genome.params[i] = Rng.randf_range(-strength, strength)


## Builds the set of frozen indexes from a level's irrelevant
## sensors. Returns a Dictionary used as a set (lookup
## by key is O(1); with an Array it would be O(n) for every weight of every individual of
## every generation).
static func frozen_set(net: NeuralNetwork, frozen_sensors: Array) -> Dictionary:
	var out := {}
	for s in frozen_sensors:
		for idx in net.input_weight_indices(int(s)):
			out[idx] = true
	return out
