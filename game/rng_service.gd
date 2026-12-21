extends Node
## The project's single source of randomness. Autoload: Rng.
##
## Never use global randf()/randi() in the game code: the benchmark must
## be reproducible, and for that all randomness has to come from a
## generator with an explicit seed that is reset at the start of each episode.

var _rng := RandomNumberGenerator.new()
var _seed: int = 0

func _ready() -> void:
	reseed(12345)

## Resets the generator. Call at the start of each episode and each training
## run with a seed derived from the index, so the run is
## repeatable but the episodes are not identical to each other.
func reseed(new_seed: int) -> void:
	_seed = new_seed
	_rng.seed = new_seed
	_rng.state = 0

func get_seed() -> int:
	return _seed

func randf() -> float:
	return _rng.randf()

func randf_range(from: float, to: float) -> float:
	return _rng.randf_range(from, to)

func randi_range(from: int, to: int) -> int:
	return _rng.randi_range(from, to)

func randfn(mean: float, deviation: float) -> float:
	return _rng.randfn(mean, deviation)

func randbool() -> bool:
	return _rng.randf() < 0.5

## Unit vector in a random direction.
func rand_direction() -> Vector2:
	return Vector2.RIGHT.rotated(_rng.randf() * TAU)

## Picks a random element from an array (null if it is empty).
func pick(arr: Array) -> Variant:
	if arr.is_empty():
		return null
	return arr[_rng.randi_range(0, arr.size() - 1)]

## Returns a shuffled copy (Fisher-Yates with the seeded generator).
func shuffled(arr: Array) -> Array:
	var out := arr.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp: Variant = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out
