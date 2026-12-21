class_name NeuralNetwork
extends RefCounted
## Dense feedforward network. The weights are NOT trained by backpropagation: they are the
## genome the genetic algorithm optimizes, so the network only needs to know how to
## do a forward pass.
##
## All the parameters (weights + biases) live in a single flat PackedFloat32Array.
## That makes crossover and mutation operations on a vector, without
## having to walk nested structures.

## Layer sizes, from input to output. E.g.: [7, 10, 6].
var layer_sizes: Array = []
var params := PackedFloat32Array()

## Starting index of each layer inside `params`, precomputed.
var _layer_offsets: Array = []
var _param_count: int = 0


func _init(sizes: Array) -> void:
	set_topology(sizes)


func set_topology(sizes: Array) -> void:
	assert(sizes.size() >= 2, "The network needs at least an input and an output layer")
	layer_sizes = sizes.duplicate()
	_layer_offsets.clear()
	_param_count = 0
	for i in range(sizes.size() - 1):
		_layer_offsets.append(_param_count)
		var n_in: int = int(sizes[i])
		var n_out: int = int(sizes[i + 1])
		_param_count += n_in * n_out + n_out   # weights + biases
	params.resize(_param_count)


func param_count() -> int:
	return _param_count


func input_size() -> int:
	return int(layer_sizes[0])


func output_size() -> int:
	return int(layer_sizes[layer_sizes.size() - 1])


func set_params(values: PackedFloat32Array) -> void:
	if values.size() != _param_count:
		push_error("NeuralNetwork: expected %d parameters, got %d"
				% [_param_count, values.size()])
		return
	params = values


## Forward propagation.
##
## Hidden activation: tanh. It was chosen over ReLU because it bounds the output to
## [-1, 1] and keeps magnitudes comparable between layers, which is exactly what
## output normalization asks for ("normalize the neurons' outputs so the
## weightings make sense"). With ReLU the
## activations can grow without limit and the genetic algorithm ends up rewarding
## genomes with huge weights instead of better policies.
##
## Output layer: linear. The conversion to an action is done by Thresholding, which is
## a benchmark variable and that is why it is not hard-wired here.
func forward(inputs: PackedFloat32Array) -> PackedFloat32Array:
	if inputs.size() != input_size():
		push_error("NeuralNetwork: expected %d inputs, got %d"
				% [input_size(), inputs.size()])
		return PackedFloat32Array()

	var activations := inputs
	for layer in range(layer_sizes.size() - 1):
		var n_in: int = int(layer_sizes[layer])
		var n_out: int = int(layer_sizes[layer + 1])
		var offset: int = _layer_offsets[layer]
		var is_last: bool = layer == layer_sizes.size() - 2

		var next := PackedFloat32Array()
		next.resize(n_out)
		for j in n_out:
			var sum := 0.0
			var base := offset + j * n_in
			for i in n_in:
				sum += activations[i] * params[base + i]
			sum += params[offset + n_in * n_out + j]   # bias
			next[j] = sum if is_last else tanh(sum)
		activations = next
	return activations


## Indexes inside `params` of the weights that leave a specific INPUT
## neuron. They are used by the freeze mask that implements the recommendation
## of freezing irrelevant sensors ("freeze the optimization of the sensors related to
## mechanics unrelated to the level").
func input_weight_indices(input_index: int) -> Array:
	var out: Array = []
	if layer_sizes.size() < 2 or input_index < 0 or input_index >= input_size():
		return out
	var n_in := input_size()
	var n_out: int = int(layer_sizes[1])
	var offset: int = _layer_offsets[0]
	for j in n_out:
		out.append(offset + j * n_in + input_index)
	return out


func describe() -> String:
	return "NN%s (%d params)" % [str(layer_sizes), _param_count]
