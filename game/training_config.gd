class_name TrainingConfig
extends RefCounted
## The training form: it builds the controls, reads them, writes them
## and saves them to disk.
##
## It is kept apart from the lab on purpose. The training screen used to
## be a single 44 KB file that built the interface, held the form
## state, orchestrated the Trainer, drew the curve and wrote the files.
## ONE thing lives here: the configuration. The lab uses it without knowing how
## it is made, and adding a new fitness weight does not require touching the screen.

signal cambio

const RUTA_AJUSTES := "user://ajustes_entrenamiento.json"

## Curriculum stages. The fourth uses the stand-in bot: a
## human does not fit inside a loop of thousands of episodes.
const ETAPAS := [
	["vs_tipo_A", "Against Type A (chases and strikes)"],
	["vs_tipo_B", "Against Type B (turret that defends)"],
	["vs_tipo_C", "Against Type C (shoots and flees)"],
	["vs_humano_bot", "Against the human's stand-in bot"],
	["vs_escolta_D", "Against a Type A escorted by a healer"],
]

var pesos: Fitness.Weights = Fitness.defaults()
var ga: GAConfig = ExperimentMatrix.baseline()

var _campos_fitness: Dictionary = {}
var _campos_ga: Dictionary = {}
var _checks: Array = []
var _capas: LineEdit
var _spin_paralelo: SpinBox
var _spin_velocidad: SpinBox
var _spin_semilla: SpinBox
var _spin_segundos: SpinBox
var _check_vitrina: CheckBox
var _aviso: Label


# =============================================================================
# Construction
# =============================================================================

func construir(col: VBoxContainer) -> void:
	col.add_child(UI.seccion("FITNESS FUNCTION"))
	col.add_child(UI.parrafo("The heuristic: it defines what counts as playing well. "
			+ "Changing it changes the problem, not just the search."))
	for f in Fitness.FIELDS:
		var key := str(f["key"])
		var s := _fila_num(col, str(f["label"]), float(pesos.get(key)),
				float(f["min"]), float(f["max"]), float(f["step"]), str(f["hint"]))
		s.value_changed.connect(func(_v: float) -> void: _revisar_aviso())
		_campos_fitness[key] = s

	_aviso = UI.parrafo("", UI.T_MICRO, UI.AVISO)
	col.add_child(_aviso)

	col.add_child(UI.seccion("GENETIC ALGORITHM"))
	col.add_child(UI.parrafo("How the solution is searched for: the sweep's eight variables, "
			+ "plus the network topology."))
	_campos_ga["population_size"] = _fila_num(col, "Population (i)", ga.population_size,
			2, 200, 1, "More exploration per generation, and more cost.")
	_campos_ga["generations"] = _fila_num(col, "Generations", ga.generations,
			1, 200, 1, "Evaluate-reproduce cycles per stage.")
	_campos_ga["elite_count"] = _fila_num(col, "Elite", ga.elite_count,
			0, 20, 1, "They pass through intact. Without this the best can be lost.")
	_campos_ga["episodes_per_individual"] = _fila_num(col, "Episodes/individual",
			ga.episodes_per_individual, 1, 10, 1, "Its fitness is the MEAN of these.")
	_campos_ga["mutation_rate"] = _fila_num(col, "Mutation rate (ii)", ga.mutation_rate,
			0.0, 1.0, 0.01, "Probability that each weight mutates.")
	_campos_ga["mutation_strength"] = _fila_num(col, "Mutation strength", ga.mutation_strength,
			0.0, 3.0, 0.05, "Noise deviation, or range of the reset.")
	_campos_ga["mutation_mode"] = _fila_opt(col, "Mutation technique (v)",
			[Mutation.mode_name(Mutation.Mode.GAUSSIAN),
			Mutation.mode_name(Mutation.Mode.RANDOM_RESET)], ga.mutation_mode,
			"Gaussian refines; reset escapes local optima.")
	_campos_ga["selection_mode"] = _fila_opt(col, "Selection technique (vi)",
			[Selection.mode_name(Selection.Mode.TOURNAMENT),
			Selection.mode_name(Selection.Mode.ROULETTE)], ga.selection_mode,
			"Tournament compares; roulette has to shift negative fitness.")
	_campos_ga["selection_rate"] = _fila_num(col, "Selection rate (iv)", ga.selection_rate,
			0.05, 1.0, 0.05, "Top fraction that can reproduce.")
	_campos_ga["tournament_size"] = _fila_num(col, "Tournament size", ga.tournament_size,
			2, 10, 1, "Larger means more selective pressure.")
	_campos_ga["crossover_mode"] = _fila_opt(col, "Crossover technique (vii)",
			[Crossover.mode_name(Crossover.Mode.UNIFORM),
			Crossover.mode_name(Crossover.Mode.ONE_POINT)], ga.crossover_mode,
			"Uniform mixes weight by weight; one-point cuts the vector.")
	_campos_ga["init_mode"] = _fila_opt(col, "Initial weights (iii)",
			[Genome.init_name(Genome.Init.RANDOM), Genome.init_name(Genome.Init.EQUAL),
			Genome.init_name(Genome.Init.ZERO)], ga.init_mode,
			"With zero weights the first generation is blind.")
	_campos_ga["thresholding_mode"] = _fila_opt(col, "Thresholding (viii)",
			[Thresholding.mode_name(Thresholding.Mode.SOFTMAX_ARGMAX),
			Thresholding.mode_name(Thresholding.Mode.FIXED_THRESHOLD),
			Thresholding.mode_name(Thresholding.Mode.STOCHASTIC)], ga.thresholding_mode,
			"How the network's output is turned into ONE action.")
	_campos_ga["threshold_value"] = _fila_num(col, "Threshold value", ga.threshold_value,
			0.0, 1.0, 0.01, "Only used by 'umbral_fijo' (fixed threshold).")
	_capas = _fila_texto(col, "Hidden layers", _capas_a_texto(ga.hidden_layers),
			"Commas: 10,6. Empty = shallow network (alternative to the deep one).")

	col.add_child(UI.seccion("RUN"))
	col.add_child(UI.parrafo("Each stage starts from the best agent of the previous one "
			+ "by seeding with it. Unchecking stages makes the run cheaper."))
	for e in ETAPAS:
		var chk := CheckBox.new()
		chk.text = str(e[1])
		chk.button_pressed = true
		chk.add_theme_font_size_override("font_size", UI.T_PEQUENO)
		chk.toggled.connect(func(_on: bool) -> void: cambio.emit())
		col.add_child(chk)
		_checks.append(chk)

	_spin_segundos = _fila_num(col, "Episode length (s)",
			float(GameConfig.TRAINING_EPISODE_TICKS) / float(GameConfig.TICKS_PER_SECOND),
			5, 60, 1, "Unresolved after 30 s counts as a draw.")
	_spin_paralelo = _fila_num(col, "Parallel arenas", 16, 1, 32, 1,
			"Each with its own World2D. 16 was the best point measured.")
	_spin_velocidad = _fila_num(col, "Speed-up (x)", 30, 1, 60, 1,
			"It can be changed WHILE running. It does not change the result.")
	_spin_semilla = _fila_num(col, "Seed", 20260408, 0, 99999999, 1,
			"Same seed and same settings = same run.")

	_check_vitrina = CheckBox.new()
	_check_vitrina.text = "Draw one arena live"
	_check_vitrina.button_pressed = true
	_check_vitrina.add_theme_font_size_override("font_size", UI.T_PEQUENO)
	col.add_child(_check_vitrina)

	for s in [_spin_segundos, _spin_paralelo, _spin_velocidad]:
		s.value_changed.connect(func(_v: float) -> void: cambio.emit())
	for k in ["population_size", "generations", "episodes_per_individual"]:
		(_campos_ga[k] as SpinBox).value_changed.connect(
				func(_v: float) -> void: cambio.emit())
	_revisar_aviso()


func _fila(padre: VBoxContainer, etiqueta: String, control: Control, hint: String) -> void:
	var caja := VBoxContainer.new()
	caja.add_theme_constant_override("separation", 1)
	var fila := HBoxContainer.new()
	fila.add_theme_constant_override("separation", UI.ESPACIO)
	var l := UI.etiqueta(etiqueta, UI.T_PEQUENO)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fila.add_child(l)
	control.tooltip_text = hint
	fila.add_child(control)
	caja.add_child(fila)
	# The help is in plain view and not only in the tooltip: in a demo in front of
	# someone, a tooltip you have to discover with the mouse might as well not be there.
	caja.add_child(UI.parrafo(hint, UI.T_MICRO, UI.APAGADO))
	padre.add_child(caja)


func _fila_num(padre: VBoxContainer, etiqueta: String, valor: float, minimo: float,
		maximo: float, paso: float, hint: String) -> SpinBox:
	var s := UI.spin(valor, minimo, maximo, paso)
	_fila(padre, etiqueta, s, hint)
	return s


func _fila_opt(padre: VBoxContainer, etiqueta: String, items: Array, sel: int,
		hint: String) -> OptionButton:
	var o := UI.opciones(items, sel)
	_fila(padre, etiqueta, o, hint)
	return o


func _fila_texto(padre: VBoxContainer, etiqueta: String, valor: String,
		hint: String) -> LineEdit:
	var e := LineEdit.new()
	e.text = valor
	e.custom_minimum_size = Vector2(104, 0)
	_fila(padre, etiqueta, e, hint)
	return e


# =============================================================================
# Form <-> data
# =============================================================================

func leer() -> void:
	for f in Fitness.FIELDS:
		var key := str(f["key"])
		pesos.set(key, float((_campos_fitness[key] as SpinBox).value))
	ga.population_size = int((_campos_ga["population_size"] as SpinBox).value)
	ga.generations = int((_campos_ga["generations"] as SpinBox).value)
	ga.elite_count = int((_campos_ga["elite_count"] as SpinBox).value)
	ga.episodes_per_individual = int((_campos_ga["episodes_per_individual"] as SpinBox).value)
	ga.mutation_rate = float((_campos_ga["mutation_rate"] as SpinBox).value)
	ga.mutation_strength = float((_campos_ga["mutation_strength"] as SpinBox).value)
	ga.threshold_value = float((_campos_ga["threshold_value"] as SpinBox).value)
	ga.selection_rate = float((_campos_ga["selection_rate"] as SpinBox).value)
	ga.tournament_size = int((_campos_ga["tournament_size"] as SpinBox).value)
	ga.mutation_mode = (_campos_ga["mutation_mode"] as OptionButton).selected
	ga.selection_mode = (_campos_ga["selection_mode"] as OptionButton).selected
	ga.crossover_mode = (_campos_ga["crossover_mode"] as OptionButton).selected
	ga.init_mode = (_campos_ga["init_mode"] as OptionButton).selected
	ga.thresholding_mode = (_campos_ga["thresholding_mode"] as OptionButton).selected
	ga.hidden_layers = _texto_a_capas(_capas.text)
	# Elitism cannot carry over more individuals than there are: the
	# next population would fill up with copies and leave no room for children.
	ga.elite_count = mini(ga.elite_count, maxi(0, ga.population_size - 1))


func volcar() -> void:
	for f in Fitness.FIELDS:
		var key := str(f["key"])
		(_campos_fitness[key] as SpinBox).value = float(pesos.get(key))
	(_campos_ga["population_size"] as SpinBox).value = ga.population_size
	(_campos_ga["generations"] as SpinBox).value = ga.generations
	(_campos_ga["elite_count"] as SpinBox).value = ga.elite_count
	(_campos_ga["episodes_per_individual"] as SpinBox).value = ga.episodes_per_individual
	(_campos_ga["mutation_rate"] as SpinBox).value = ga.mutation_rate
	(_campos_ga["mutation_strength"] as SpinBox).value = ga.mutation_strength
	(_campos_ga["threshold_value"] as SpinBox).value = ga.threshold_value
	(_campos_ga["selection_rate"] as SpinBox).value = ga.selection_rate
	(_campos_ga["tournament_size"] as SpinBox).value = ga.tournament_size
	(_campos_ga["mutation_mode"] as OptionButton).selected = ga.mutation_mode
	(_campos_ga["selection_mode"] as OptionButton).selected = ga.selection_mode
	(_campos_ga["crossover_mode"] as OptionButton).selected = ga.crossover_mode
	(_campos_ga["init_mode"] as OptionButton).selected = ga.init_mode
	(_campos_ga["thresholding_mode"] as OptionButton).selected = ga.thresholding_mode
	_capas.text = _capas_a_texto(ga.hidden_layers)
	_revisar_aviso()


func restaurar() -> void:
	pesos = Fitness.defaults()
	ga = ExperimentMatrix.baseline()
	for c in _checks:
		(c as CheckBox).button_pressed = true
	_spin_paralelo.value = 16
	_spin_velocidad.value = 30
	_spin_semilla.value = 20260408
	_spin_segundos.value = float(GameConfig.TRAINING_EPISODE_TICKS) \
			/ float(GameConfig.TICKS_PER_SECOND)
	_check_vitrina.button_pressed = true
	volcar()
	cambio.emit()


# --- Accessors ----------------------------------------------------------------

func paralelo() -> int: return int(_spin_paralelo.value)
func velocidad() -> int: return int(_spin_velocidad.value)
func semilla() -> int: return int(_spin_semilla.value)
func segundos_episodio() -> float: return float(_spin_segundos.value)
func vitrina() -> bool: return _check_vitrina.button_pressed
func spin_velocidad() -> SpinBox: return _spin_velocidad


func curriculum() -> Array:
	var todas := Trainer.default_curriculum()
	var out: Array = []
	for i in ETAPAS.size():
		if i < _checks.size() and (_checks[i] as CheckBox).button_pressed:
			out.append(todas[i])
	return out


## UPPER bound on the cost. Episodes that end with a side eliminated last
## less than the cutoff, so in practice it comes out lower.
func estimacion() -> Dictionary:
	var etapas := curriculum().size()
	var pob := int((_campos_ga["population_size"] as SpinBox).value)
	var gens := int((_campos_ga["generations"] as SpinBox).value)
	var eps := int((_campos_ga["episodes_per_individual"] as SpinBox).value)
	var episodios := etapas * gens * pob * eps
	var rendimiento := maxf(1.0, float(paralelo()) * float(velocidad()))
	return {
		"etapas": etapas, "generaciones": gens, "poblacion": pob, "episodios_ind": eps,
		"episodios": episodios,
		"minutos": float(episodios) * segundos_episodio() / rendimiento / 60.0,
	}


func _revisar_aviso() -> void:
	if _aviso == null:
		return
	var base := Fitness.defaults()
	var modificado := false
	for f in Fitness.FIELDS:
		var key := str(f["key"])
		if not is_equal_approx(float((_campos_fitness[key] as SpinBox).value),
				float(base.get(key))):
			modificado = true
			break
	_aviso.text = "" if not modificado else \
			"Modified fitness: the absolute value is no longer comparable with the Excel file. " \
			+ "Wins and the success rate still are."


# =============================================================================
# Persistence
# =============================================================================

func guardar() -> bool:
	leer()
	var etapas: Array = []
	for c in _checks:
		etapas.append((c as CheckBox).button_pressed)
	var f := FileAccess.open(RUTA_AJUSTES, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({
		"pesos_fitness": pesos.to_dict(),
		"config_ga": ga.to_dict(),
		"capas_ocultas": ga.hidden_layers,
		"etapas": etapas,
		"paralelo": paralelo(), "velocidad": velocidad(), "semilla": semilla(),
		"segundos_por_episodio": segundos_episodio(), "vitrina": vitrina(),
	}, "\t"))
	f.close()
	return true


func cargar() -> bool:
	if not FileAccess.file_exists(RUTA_AJUSTES):
		return false
	var f := FileAccess.open(RUTA_AJUSTES, FileAccess.READ)
	if f == null:
		return false
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return false
	var d: Dictionary = parsed
	if d.get("pesos_fitness") is Dictionary:
		pesos.apply_dict(d["pesos_fitness"])
	if d.get("config_ga") is Dictionary:
		var bruto: Dictionary = (d["config_ga"] as Dictionary).duplicate()
		# to_dict() does not serialize the layers; they go in their own key.
		if d.get("capas_ocultas") is Array:
			bruto["capas_ocultas"] = d["capas_ocultas"]
		ga = GAConfig.from_dict(bruto)
	if d.get("etapas") is Array:
		var etapas: Array = d["etapas"]
		for i in mini(etapas.size(), _checks.size()):
			(_checks[i] as CheckBox).button_pressed = bool(etapas[i])
	_spin_paralelo.value = int(d.get("paralelo", _spin_paralelo.value))
	_spin_velocidad.value = int(d.get("velocidad", _spin_velocidad.value))
	_spin_semilla.value = int(d.get("semilla", _spin_semilla.value))
	_spin_segundos.value = float(d.get("segundos_por_episodio", _spin_segundos.value))
	_check_vitrina.button_pressed = bool(d.get("vitrina", _check_vitrina.button_pressed))
	volcar()
	cambio.emit()
	return true


# =============================================================================
# Helpers
# =============================================================================

func habilitar(si: bool) -> void:
	for k in _campos_fitness:
		(_campos_fitness[k] as Control).editable = si
	for k in _campos_ga:
		var c: Control = _campos_ga[k]
		if c is SpinBox:
			(c as SpinBox).editable = si
		elif c is OptionButton:
			(c as OptionButton).disabled = not si
	_capas.editable = si
	for c in _checks:
		(c as CheckBox).disabled = not si
	_check_vitrina.disabled = not si
	# The speed-up is left live: changing it on the fly is safe and is what
	# lets you drop to x2 to watch the fight and go back up.
	_spin_velocidad.editable = true


static func _capas_a_texto(capas: Array) -> String:
	var partes: Array = []
	for c in capas:
		partes.append(str(int(c)))
	return ", ".join(partes)


## Accepts "10,6", "10 6", "10, 6" and empty (= shallow network). Ignores anything that is not
## a positive integer instead of failing: it is a free-form field in a demo.
static func _texto_a_capas(texto: String) -> Array:
	var out: Array = []
	for parte in texto.replace(";", ",").replace(" ", ",").split(",", false):
		var n := int(str(parte).strip_edges())
		if n > 0:
			out.append(n)
	return out
