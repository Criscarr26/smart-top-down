class_name Crossover
extends RefCounted
## Crossover techniques. Two are implemented so they can be compared; it is variable
## (vii) of the benchmark.

enum Mode { UNIFORM, ONE_POINT }

const MODE_NAMES := {
	Mode.UNIFORM: "uniforme",
	Mode.ONE_POINT: "un_punto",
}


static func mode_name(mode: int) -> String:
	return MODE_NAMES.get(mode, "desconocido")


static func mode_from_name(text: String) -> int:
	for k in MODE_NAMES:
		if MODE_NAMES[k] == text:
			return k
	return Mode.UNIFORM


## `frozen` are parameter indexes that are NOT recombined: the child always inherits them
## from the first parent. Implements irrelevant-sensor freezing (freezing
## the sensors irrelevant to the level).
static func combine(a: Genome, b: Genome, mode: int, frozen: Dictionary = {}) -> Genome:
	match mode:
		Mode.ONE_POINT:
			return _one_point(a, b, frozen)
		_:
			return _uniform(a, b, frozen)


## Uniform crossover: for each weight, which parent it comes from is chosen at random. It mixes
## more aggressively than one-point crossover, which works well here because the weights of
## a dense network lack the contiguity that block crossover does assume.
static func _uniform(a: Genome, b: Genome, frozen: Dictionary) -> Genome:
	var child := Genome.new()
	var n := a.size()
	child.params.resize(n)
	for i in n:
		if frozen.has(i):
			child.params[i] = a.params[i]
		else:
			child.params[i] = a.params[i] if Rng.randbool() else b.params[i]
	return child


## One-point crossover: cuts the vector at one position and joins the two halves.
static func _one_point(a: Genome, b: Genome, frozen: Dictionary) -> Genome:
	var child := Genome.new()
	var n := a.size()
	child.params.resize(n)
	var cut := Rng.randi_range(1, maxi(1, n - 1))
	for i in n:
		if frozen.has(i):
			child.params[i] = a.params[i]
		else:
			child.params[i] = a.params[i] if i < cut else b.params[i]
	return child
