class_name ScoreSystem
extends RefCounted
## Score, kill streak and events of the playable match.
##
## WHY A STREAK MULTIPLIER. Without it, the game's optimal strategy is
## hiding behind a corner and killing one at a time: slow, safe and
## boring. With a 3-second window between kills, chaining forces you to
## move toward the next enemy while they are still shooting at you, which
## is exactly the risk that makes a top-down game interesting. It is the same idea
## as the agent's fitness function: the reward defines the game that ends up
## being played.
##
## It advances by TICKS, not engine seconds, like the rest of the
## simulation. That way the combo window lasts the same no matter what happens to the
## engine speed.

signal puntos_cambiaron(total: int)
signal combo_cambio(cadena: int, multiplicador: float)
## Short text for the HUD to announce ("STREAK x3", "CLEAN WAVE").
signal evento(texto: String, color: Color)

## Window to chain the next kill.
const VENTANA_COMBO_TICKS := 180        # 3 s
const COMBO_MAXIMO := 8
## How much each link adds to the multiplier.
const PASO_MULTIPLICADOR := 0.35

## Base points per type. The healer is worth more than anyone on purpose: the
## points system should reward the same priority good play rewards.
const PUNTOS_BASE := {
	"A": 100, "B": 140, "C": 120, "D": 220, "AGENT": 260, "": 80,
}

const BONUS_OLEADA_LIMPIA := 500        ## finishing a wave without taking damage
const BONUS_PRECISION := 300            ## >70% melee accuracy in the wave

var puntos: int = 0
var combo: int = 0
var combo_maximo: int = 0
var bajas: int = 0
## Damage taken since the wave started; decides the clean-wave bonus.
var dano_en_oleada: float = 0.0

var _ticks_combo: int = 0


func multiplicador() -> float:
	return 1.0 + float(combo) * PASO_MULTIPLICADOR


## Ticks left in the window, as a fraction. Feeds the HUD bar.
func fraccion_combo() -> float:
	if combo <= 0:
		return 0.0
	return clampf(float(_ticks_combo) / float(VENTANA_COMBO_TICKS), 0.0, 1.0)


## One simulation tick. The window only runs while a streak is alive.
func tick() -> void:
	if combo <= 0:
		return
	_ticks_combo -= 1
	if _ticks_combo <= 0:
		_romper_combo()


func registrar_baja(type_id: String) -> int:
	bajas += 1
	combo = mini(COMBO_MAXIMO, combo + 1)
	combo_maximo = maxi(combo_maximo, combo)
	_ticks_combo = VENTANA_COMBO_TICKS

	var base: int = int(PUNTOS_BASE.get(type_id.to_upper(), PUNTOS_BASE[""]))
	var ganados := int(round(float(base) * multiplicador()))
	puntos += ganados
	puntos_cambiaron.emit(puntos)
	combo_cambio.emit(combo, multiplicador())
	if combo >= 2:
		evento.emit("STREAK x%d" % combo, UI.AVISO)
	return ganados


func registrar_dano(cantidad: float) -> void:
	dano_en_oleada += cantidad


## Closes a wave and pays out the bonuses. `precision` is the fraction of
## melee hits that connected, in 0..1.
func cerrar_oleada(precision: float) -> int:
	var extra := 0
	if dano_en_oleada <= 0.0:
		extra += BONUS_OLEADA_LIMPIA
		evento.emit("CLEAN WAVE  +%d" % BONUS_OLEADA_LIMPIA, UI.EXITO)
	if precision >= 0.70:
		extra += BONUS_PRECISION
		evento.emit("ACCURACY %d%%  +%d" % [int(precision * 100.0), BONUS_PRECISION], UI.ACENTO)
	dano_en_oleada = 0.0
	if extra > 0:
		puntos += extra
		puntos_cambiaron.emit(puntos)
	return extra


func _romper_combo() -> void:
	if combo >= 3:
		evento.emit("streak lost", UI.TENUE)
	combo = 0
	_ticks_combo = 0
	combo_cambio.emit(0, 1.0)


func reiniciar() -> void:
	puntos = 0
	combo = 0
	combo_maximo = 0
	bajas = 0
	dano_en_oleada = 0.0
	_ticks_combo = 0
