extends Node
## Sound effect playback. Autoload: Audio.
##
## It is OFF by default and only the playable level turns it on. The
## benchmark runs tens of thousands of headless episodes, where every
## shot would try to instance a player: switching it off at the root avoids that
## cost and keeps an 11-hour sweep from trying to make sound.
##
## It uses a fixed pool of players. Without it, a skirmish with six enemies
## shooting creates and destroys nodes every few frames.

const POOL_SIZE := 16
## Identical sounds fired within this window are dropped. Without this,
## three enemies shooting on the same tick sound like one saturated click
## instead of three shots.
const DEDUP_MS := 35

var enabled: bool = false
var volume_db: float = -6.0

var _pool: Array[AudioStreamPlayer2D] = []
var _next: int = 0
var _last_played: Dictionary = {}


func _ready() -> void:
	# The pool is created lazily on the first play(); if the game never
	# makes sound (benchmark), not a single player is instanced.
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ensure_pool() -> void:
	if not _pool.is_empty():
		return
	for i in POOL_SIZE:
		var p := AudioStreamPlayer2D.new()
		p.bus = "Master"
		p.max_distance = 900.0
		add_child(p)
		_pool.append(p)


## Plays an effect at a world position.
func play(sound_name: String, position: Vector2 = Vector2.ZERO,
		pitch_variation: float = 0.08) -> void:
	if not enabled:
		return
	var now := Time.get_ticks_msec()
	var last: int = int(_last_played.get(sound_name, -10000))
	if now - last < DEDUP_MS:
		return
	var stream := AssetLibrary.sound(sound_name)
	if stream == null:
		return
	_last_played[sound_name] = now

	_ensure_pool()
	var player := _pool[_next]
	_next = (_next + 1) % _pool.size()
	player.stream = stream
	player.global_position = position
	player.volume_db = volume_db
	# Pitch variation: the same WAV repeated a hundred times tires the ear.
	player.pitch_scale = 1.0 + randf_range(-pitch_variation, pitch_variation)
	player.play()


func stop_all() -> void:
	for p in _pool:
		p.stop()
