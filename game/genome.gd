class_name Genome
extends RefCounted
## One individual: the flat vector of the network's weights and biases, plus its fitness.

## Weight initialization strategies. It is variable (iii) of the quantitative
## benchmark: "initial weight configuration (random, equal
## weights, zero weights)".
enum Init { RANDOM, EQUAL, ZERO }

const INIT_NAMES := {
	Init.RANDOM: "aleatorio",
	Init.EQUAL: "iguales",
	Init.ZERO: "nulos",
}

var params := PackedFloat32Array()
var fitness: float = 0.0
## Raw metrics of the last evaluated episode; they feed the report.
var stats: Dictionary = {}


static func init_name(mode: int) -> String:
	return INIT_NAMES.get(mode, "desconocido")


static func init_from_name(text: String) -> int:
	for k in INIT_NAMES:
		if INIT_NAMES[k] == text:
			return k
	return Init.RANDOM


static func create(size: int, mode: int, scale: float = 1.0) -> Genome:
	var g := Genome.new()
	g.params.resize(size)
	match mode:
		Init.ZERO:
			# With all the weights at zero the network returns the same output for
			# any input, so the first generation is blind and all
			# progress depends on mutation. It is included because it is one of the
			# initializations being compared, and it serves precisely to show that.
			for i in size:
				g.params[i] = 0.0
		Init.EQUAL:
			for i in size:
				g.params[i] = 0.5
		_:
			for i in size:
				g.params[i] = Rng.randf_range(-scale, scale)
	return g


func clone() -> Genome:
	var g := Genome.new()
	g.params = params.duplicate()
	g.fitness = fitness
	g.stats = stats.duplicate()
	return g


func size() -> int:
	return params.size()


func to_dict() -> Dictionary:
	return {
		"params": Array(params),
		"fitness": fitness,
		"stats": stats,
	}


static func from_dict(d: Dictionary) -> Genome:
	var g := Genome.new()
	var raw: Array = d.get("params", [])
	g.params.resize(raw.size())
	for i in raw.size():
		g.params[i] = float(raw[i])
	g.fitness = float(d.get("fitness", 0.0))
	g.stats = d.get("stats", {})
	return g
