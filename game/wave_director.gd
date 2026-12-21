class_name WaveDirector
extends RefCounted
## Directs the waves of the playable match: what appears, when and how much.
##
## CURVE DESIGN. The first five waves are written by hand because
## they are the ones that teach the game, and each one introduces exactly ONE concept:
##   1  chasers only              -> learn to move and strike
##   2  the turret appears        -> learn to use walls as cover
##   3  the kiter appears         -> learn to corner instead of chase
##   4  the healer appears        -> learn to prioritize targets
##   5  all together              -> test of everything before
## From the sixth on, the composition is computed with a formula, so the
## mode has no artificial ending. Putting the healer in wave 1 would be more
## "difficult" and worse: the player would have no way to know why nobody dies.
##
## It advances by simulation TICKS, like everything else.

signal oleada_empezo(numero: int, composicion: Dictionary)
signal oleada_limpiada(numero: int)
signal cuenta_atras(ticks_restantes: int)

## Pause between waves, to read the bonuses and reposition.
const DESCANSO_TICKS := 210              # 3.5 s
## Cap on enemies alive at once. Above ~12 the level stops having
## gaps to move through and the difficulty comes from crowding, not from
## design.
const MAX_SIMULTANEOS := 12

const OLEADAS_DISENADAS := [
	{"A": 3},
	{"A": 3, "B": 1},
	{"A": 2, "B": 1, "C": 2},
	{"A": 2, "C": 2, "D": 1},
	{"A": 3, "B": 2, "C": 2, "D": 1},
]

var arena: Arena
var oleada: int = 0
var activa: bool = false

var _ticks_descanso: int = 0
var _vivos_de_la_oleada: Array = []


func _init(p_arena: Arena) -> void:
	arena = p_arena


## Composition of a wave (1-indexed). The designed ones come from the table; from
## there on, the formula.
static func composicion(numero: int) -> Dictionary:
	if numero <= OLEADAS_DISENADAS.size():
		return (OLEADAS_DISENADAS[numero - 1] as Dictionary).duplicate()
	var n := numero
	var out := {
		"A": 2 + int(n / 2),
		"B": maxi(1, int(n / 3)),
		"C": 1 + int(n / 4),
		"D": mini(3, 1 + int(n / 5)),
	}
	# Trim to the cap, removing first from the most numerous so the variety is not
	# erased: a wave of twelve chasers is easier and less
	# interesting than one with six mixed types.
	while _total(out) > MAX_SIMULTANEOS:
		var mayor := "A"
		for k in out:
			if int(out[k]) > int(out[mayor]):
				mayor = k
		out[mayor] = int(out[mayor]) - 1
		if int(out[mayor]) <= 0:
			out.erase(mayor)
	return out


static func _total(comp: Dictionary) -> int:
	var n := 0
	for k in comp:
		n += int(comp[k])
	return n


func total_de_la_oleada() -> int:
	return _total(composicion(maxi(1, oleada)))


func vivos() -> int:
	var n := 0
	for e in _vivos_de_la_oleada:
		if e != null and is_instance_valid(e) and (e as Actor).alive:
			n += 1
	return n


func empezar() -> void:
	activa = true
	oleada = 0
	_ticks_descanso = 0
	_lanzar_siguiente()


## One simulation tick. Returns true if a wave was just cleared.
func tick(posicion_jugador: Vector2) -> bool:
	if not activa:
		return false

	if _ticks_descanso > 0:
		_ticks_descanso -= 1
		cuenta_atras.emit(_ticks_descanso)
		if _ticks_descanso == 0:
			_lanzar_siguiente(posicion_jugador)
		return false

	if vivos() > 0:
		return false

	# Wave cleared: it is announced and the break starts.
	oleada_limpiada.emit(oleada)
	_ticks_descanso = DESCANSO_TICKS
	return true


func _lanzar_siguiente(posicion_jugador: Vector2 = Vector2.ZERO) -> void:
	oleada += 1
	_vivos_de_la_oleada.clear()
	var comp := composicion(oleada)
	for type_id in comp:
		for _i in int(comp[type_id]):
			var e := arena.spawn_wave_enemy(str(type_id), posicion_jugador)
			if e != null:
				_vivos_de_la_oleada.append(e)
	oleada_empezo.emit(oleada, comp)


func detener() -> void:
	activa = false
	_vivos_de_la_oleada.clear()


## Short description of the composition, for the wave banner.
static func describir(comp: Dictionary) -> String:
	var partes: Array = []
	for k in ["A", "B", "C", "D"]:
		if comp.has(k) and int(comp[k]) > 0:
			partes.append("%dx %s" % [int(comp[k]), k])
	return "  ".join(partes)
