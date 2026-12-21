class_name PlayerProfile
extends RefCounted
## The player's high scores and accumulated stats, in user://perfil.json.
##
## It exists so the game has memory: without a record to beat, the wave
## mode is the same match repeated. It is saved per level because level 3
## (corridors with spikes) and level 1 (open arena) are not comparable, and a
## single record would mix two different things.
##
## It is written when each match ends, not continuously: it is four fields and a
## small file, but writing on every kill would mean touching disk mid-fight.

const RUTA := "user://perfil.json"

## {nivel: {puntos, oleada, bajas, combo, segundos}}
var records: Dictionary = {}
var partidas: int = 0
var bajas_totales: int = 0
var segundos_jugados: float = 0.0


static func cargar() -> PlayerProfile:
	var p := PlayerProfile.new()
	if not FileAccess.file_exists(RUTA):
		return p
	var f := FileAccess.open(RUTA, FileAccess.READ)
	if f == null:
		return p
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return p
	var d: Dictionary = parsed
	if d.get("records") is Dictionary:
		p.records = d["records"]
	p.partidas = int(d.get("partidas", 0))
	p.bajas_totales = int(d.get("bajas_totales", 0))
	p.segundos_jugados = float(d.get("segundos_jugados", 0.0))
	return p


func guardar() -> bool:
	var f := FileAccess.open(RUTA, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({
		"records": records,
		"partidas": partidas,
		"bajas_totales": bajas_totales,
		"segundos_jugados": segundos_jugados,
	}, "\t"))
	f.close()
	return true


func record_de(nivel: String) -> Dictionary:
	var r = records.get(nivel, null)
	return r if r is Dictionary else {"puntos": 0, "oleada": 0, "bajas": 0,
			"combo": 0, "segundos": 0.0}


## Records a match. Returns true if it beat the level's points record.
func registrar_partida(nivel: String, puntos: int, oleada: int, bajas: int,
		combo: int, segundos: float) -> bool:
	partidas += 1
	bajas_totales += bajas
	segundos_jugados += segundos

	var previo := record_de(nivel)
	var mejoro: bool = puntos > int(previo.get("puntos", 0))
	# Each field keeps its own all-time maximum: beating the points record should not
	# erase the furthest wave reached on another day.
	records[nivel] = {
		"puntos": maxi(puntos, int(previo.get("puntos", 0))),
		"oleada": maxi(oleada, int(previo.get("oleada", 0))),
		"bajas": maxi(bajas, int(previo.get("bajas", 0))),
		"combo": maxi(combo, int(previo.get("combo", 0))),
		"segundos": maxf(segundos, float(previo.get("segundos", 0.0))),
	}
	guardar()
	return mejoro
