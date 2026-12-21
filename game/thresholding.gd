class_name Thresholding
extends RefCounted
## Turns the network's raw output into ONE action.
##
## It is variable (viii) of the quantitative benchmark: "neural network
## thresholding technique to trigger the actions". Three are
## implemented so they can be compared, not just one.

enum Mode {
	SOFTMAX_ARGMAX,   ## deterministic: the action with the highest probability
	FIXED_THRESHOLD,  ## only fires if it passes a threshold; otherwise does nothing
	STOCHASTIC,       ## samples from the softmax distribution
}

const MODE_NAMES := {
	Mode.SOFTMAX_ARGMAX: "softmax_argmax",
	Mode.FIXED_THRESHOLD: "umbral_fijo",
	Mode.STOCHASTIC: "muestreo_softmax",
}

## Action returned when no neuron passes the threshold in FIXED_THRESHOLD.
const NO_ACTION := -1


static func mode_name(mode: int) -> String:
	return MODE_NAMES.get(mode, "desconocido")


static func mode_from_name(text: String) -> int:
	for k in MODE_NAMES:
		if MODE_NAMES[k] == text:
			return k
	return Mode.SOFTMAX_ARGMAX


## Numerically stable softmax (subtracts the maximum before exponentiating; without that,
## high-magnitude outputs overflow exp() and return NaN, which in a GA
## propagates silently and poisons the whole population).
static func softmax(values: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(values.size())
	if values.is_empty():
		return out
	var max_v := values[0]
	for v in values:
		max_v = maxf(max_v, v)
	var total := 0.0
	for i in values.size():
		var e: float = exp(values[i] - max_v)
		out[i] = e
		total += e
	if total <= 0.0:
		return out
	for i in out.size():
		out[i] = out[i] / total
	return out


## Applies the given technique. `threshold` is only used in FIXED_THRESHOLD.
static func select(values: PackedFloat32Array, mode: int, threshold: float = 0.25,
		rng: RandomNumberGenerator = null) -> int:
	if values.is_empty():
		return NO_ACTION
	match mode:
		Mode.FIXED_THRESHOLD:
			return _fixed_threshold(values, threshold)
		Mode.STOCHASTIC:
			return _stochastic(values, rng)
		_:
			return _argmax(softmax(values))


static func _argmax(values: PackedFloat32Array) -> int:
	var best := 0
	for i in range(1, values.size()):
		if values[i] > values[best]:
			best = i
	return best


## Fixed threshold on the softmax probability: the strongest action only
## fires if the network is reasonably sure. If none makes it, the agent
## stays still that cycle. It produces more cautious agents than pure argmax, which
## always picks something even if all six outputs are tied.
static func _fixed_threshold(values: PackedFloat32Array, threshold: float) -> int:
	var probs := softmax(values)
	var best := _argmax(probs)
	return best if probs[best] >= threshold else NO_ACTION


## Sampling from the softmax distribution. It introduces exploration into the
## behavior; it uses the arena's generator so as not to break
## reproducibility when episodes run in parallel.
static func _stochastic(values: PackedFloat32Array, rng: RandomNumberGenerator) -> int:
	var probs := softmax(values)
	var r: float = rng.randf() if rng != null else Rng.randf()
	var acc := 0.0
	for i in probs.size():
		acc += probs[i]
		if r <= acc:
			return i
	return probs.size() - 1
