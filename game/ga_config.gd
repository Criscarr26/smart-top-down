class_name GAConfig
extends RefCounted
## All the optimizer's hyperparameters in a single object.
##
## Every field here is a column of the benchmark CSV and one of the
## "variables to compare" in the sweep. Keeping them together and
## serializable is what lets the harness sweep the experiment
## matrix without touching code.

# --- Population (variable i) --------------------------------------------------
var population_size: int = 24
var generations: int = 40
## Individuals that pass intact to the next generation.
var elite_count: int = 2
## Episodes each individual plays per generation. More episodes = less noisy
## fitness but more expensive evaluation.
var episodes_per_individual: int = 2

# --- Mutation (variables ii and v) -------------------------------------------
var mutation_rate: float = 0.15
var mutation_strength: float = 0.4
var mutation_mode: int = Mutation.Mode.GAUSSIAN

# --- Selection (variables iv and vi) -----------------------------------------
var selection_mode: int = Selection.Mode.TOURNAMENT
## Top fraction of the population eligible to reproduce.
var selection_rate: float = 0.5
var tournament_size: int = 3

# --- Crossover (variable vii) ------------------------------------------------
var crossover_mode: int = Crossover.Mode.UNIFORM

# --- Initial weights (variable iii) ------------------------------------------
var init_mode: int = Genome.Init.RANDOM
var init_scale: float = 1.0

# --- Thresholding (variable viii) --------------------------------------------
var thresholding_mode: int = Thresholding.Mode.SOFTMAX_ARGMAX
var threshold_value: float = 0.25

# --- Topology ----------------------------------------------------------------
## Hidden layers. [] = shallow network (input and output only), which is worth
## comparing against the deep one.
var hidden_layers: Array = [10, 6]


## Full topology: sensors -> hidden -> actuators.
func topology() -> Array:
	var t: Array = [AgentSensors.COUNT]
	t.append_array(hidden_layers)
	t.append(AgentActions.COUNT)
	return t


func is_shallow() -> bool:
	return hidden_layers.is_empty()


func duplicate_config() -> GAConfig:
	var c := GAConfig.new()
	c.population_size = population_size
	c.generations = generations
	c.elite_count = elite_count
	c.episodes_per_individual = episodes_per_individual
	c.mutation_rate = mutation_rate
	c.mutation_strength = mutation_strength
	c.mutation_mode = mutation_mode
	c.selection_mode = selection_mode
	c.selection_rate = selection_rate
	c.tournament_size = tournament_size
	c.crossover_mode = crossover_mode
	c.init_mode = init_mode
	c.init_scale = init_scale
	c.thresholding_mode = thresholding_mode
	c.threshold_value = threshold_value
	c.hidden_layers = hidden_layers.duplicate()
	return c


## Flat representation for the CSV columns.
func to_dict() -> Dictionary:
	return {
		"num_pobladores": population_size,
		"generaciones": generations,
		"elite": elite_count,
		"episodios_por_individuo": episodes_per_individual,
		"tasa_mutacion": mutation_rate,
		"fuerza_mutacion": mutation_strength,
		"tecnica_mutacion": Mutation.mode_name(mutation_mode),
		"tecnica_seleccion": Selection.mode_name(selection_mode),
		"tasa_seleccion": selection_rate,
		"tam_torneo": tournament_size,
		"tecnica_cruce": Crossover.mode_name(crossover_mode),
		"pesos_iniciales": Genome.init_name(init_mode),
		"thresholding": Thresholding.mode_name(thresholding_mode),
		"valor_umbral": threshold_value,
		"topologia": "-".join(topology().map(func(v: int) -> String: return str(v))),
	}


static func from_dict(d: Dictionary) -> GAConfig:
	var c := GAConfig.new()
	c.population_size = int(d.get("num_pobladores", c.population_size))
	c.generations = int(d.get("generaciones", c.generations))
	c.elite_count = int(d.get("elite", c.elite_count))
	c.episodes_per_individual = int(d.get("episodios_por_individuo", c.episodes_per_individual))
	c.mutation_rate = float(d.get("tasa_mutacion", c.mutation_rate))
	c.mutation_strength = float(d.get("fuerza_mutacion", c.mutation_strength))
	c.mutation_mode = Mutation.mode_from_name(str(d.get("tecnica_mutacion", "gaussiana")))
	c.selection_mode = Selection.mode_from_name(str(d.get("tecnica_seleccion", "torneo")))
	c.selection_rate = float(d.get("tasa_seleccion", c.selection_rate))
	c.tournament_size = int(d.get("tam_torneo", c.tournament_size))
	c.crossover_mode = Crossover.mode_from_name(str(d.get("tecnica_cruce", "uniforme")))
	c.init_mode = Genome.init_from_name(str(d.get("pesos_iniciales", "aleatorio")))
	c.thresholding_mode = Thresholding.mode_from_name(str(d.get("thresholding", "softmax_argmax")))
	c.threshold_value = float(d.get("valor_umbral", c.threshold_value))
	if d.has("capas_ocultas"):
		# JSON returns EVERY number as a float, so [10, 6] comes back as
		# [10.0, 6.0] and the topology would end up carrying floats where
		# NeuralNetwork expects integers. It is converted here, which is where
		# configurations saved to disk come in.
		var capas: Array = []
		for v in d["capas_ocultas"]:
			var n := int(v)
			if n > 0:
				capas.append(n)
		c.hidden_layers = capas
	return c


## Short label for file names and logs.
func label() -> String:
	return "p%d_m%.2f_%s_%s_%s_%s_%s" % [
		population_size, mutation_rate,
		Mutation.mode_name(mutation_mode),
		Selection.mode_name(selection_mode),
		Crossover.mode_name(crossover_mode),
		Genome.init_name(init_mode),
		"shallow" if is_shallow() else "deep",
	]
