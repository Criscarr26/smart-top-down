class_name SimPool
extends Node
## Runs batches of episodes in parallel.
##
## Each slot is a SubViewport with its OWN World2D. That is what gives each
## arena an isolated physics space: without it, one arena's raycasts and shape
## queries would see the bodies of the others and all the fights would
## contaminate each other. It is the mechanism that makes the full benchmark sweep
## viable: N fights advance per engine tick instead of one.
##
## It does not use threads. Godot does not allow touching the scene tree from secondary
## threads, so the parallelism here is in simulation (N worlds per
## tick), not CPU. To scale further, several Godot processes are launched.

signal batch_finished(results: Array)
signal episode_completed(index: int, result: Dictionary)

var max_parallel: int = 8

## Slot that is also DRAWN, so a fight can be watched while the batch
## runs. -1 = none, which is what the sweep uses.
##
## It only changes the presentation: `interactive` turns on the actors' sprites, _process
## and _draw, and none of the three touches the simulation state
## or the random generator. Verified by measuring: the same spec gives
## an identical result with the slot visible and without it.
var showcase_slot: int = -1
## It is rendered large once and then scaled wherever it is
## shown (the panel box shrinks it, the separate window enlarges it).
## Changing the size on the fly would force reframing the camera mid-
## match, and it is not worth it: it is one render per frame, not per tick.
var showcase_size := Vector2i(900, 560)
## Arena being drawn right now, so the interface can say which
## episode it is. null when that slot is free.
var showcase_arena: Arena = null

var _slots: Array = []
var _queue: Array = []
var _results: Array = []
var _next_index: int = 0
var _pending: int = 0
var _running: bool = false


func _init(p_max_parallel: int = 8) -> void:
	max_parallel = maxi(1, p_max_parallel)
	name = "SimPool"


## Runs all the specs and returns the results IN THE SAME ORDER.
## Usage: `var results: Array = await pool.run_batch(specs)`
func run_batch(specs: Array) -> Array:
	if _running:
		push_error("SimPool: a batch is already running")
		return []
	_queue = specs.duplicate()
	_results.clear()
	_results.resize(specs.size())
	_next_index = 0
	_pending = specs.size()
	_running = true

	if specs.is_empty():
		_running = false
		# Deferred emission so the caller's await is already hooked.
		call_deferred("emit_signal", "batch_finished", [])
		return await batch_finished

	_ensure_slots(mini(max_parallel, specs.size()))
	for slot in _slots:
		_try_start(slot)
	return await batch_finished


func _ensure_slots(count: int) -> void:
	while _slots.size() < count:
		var es_vitrina: bool = _slots.size() == showcase_slot
		var vp := SubViewport.new()
		# Own World2D = isolated physics space.
		vp.world_2d = World2D.new()
		vp.disable_3d = true
		vp.physics_object_picking = false
		if es_vitrina:
			vp.size = showcase_size
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		else:
			vp.size = Vector2i(1, 1)
			# Nothing to render: the sweep only needs the simulation.
			vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(vp)

		# The camera and the overlay hang off the viewport and not the arena: that way
		# they survive the episodes, which are created and destroyed one after
		# another.
		var cam: Camera2D = null
		var capa: AgentOverlay = null
		if es_vitrina:
			cam = Camera2D.new()
			vp.add_child(cam)
			cam.make_current()
			capa = AgentOverlay.new()
			vp.add_child(capa)

		_slots.append({"viewport": vp, "arena": null, "index": -1, "busy": false,
				"camera": cam, "overlay": capa, "vitrina": es_vitrina})


func _try_start(slot: Dictionary) -> void:
	if slot["busy"] or _queue.is_empty():
		return
	var spec: ArenaSpec = _queue.pop_front()
	var index: int = _next_index
	_next_index += 1

	var arena := Arena.new()
	arena.name = "Arena_%d" % index
	slot["viewport"].add_child(arena)
	slot["arena"] = arena
	slot["index"] = index
	slot["busy"] = true

	var vitrina: bool = slot.get("vitrina", false)
	arena.episode_finished.connect(_on_episode_finished.bind(slot), CONNECT_ONE_SHOT)
	arena.setup(spec, vitrina)
	if vitrina:
		showcase_arena = arena
		_encuadrar(slot, arena)
		var capa: AgentOverlay = slot.get("overlay")
		if capa != null and is_instance_valid(capa):
			capa.arena = arena
			capa.limpiar()


## Centers the camera on the level and sets the zoom so it fits whole. It is
## recomputed per episode because the stages rotate between levels of different
## sizes.
func _encuadrar(slot: Dictionary, arena: Arena) -> void:
	var cam: Camera2D = slot.get("camera")
	if cam == null:
		return
	var mundo: Vector2 = arena.world_size()
	if mundo.x <= 0.0 or mundo.y <= 0.0:
		return
	var vp: SubViewport = slot["viewport"]
	cam.position = mundo * 0.5
	var z: float = minf(float(vp.size.x) / mundo.x, float(vp.size.y) / mundo.y)
	cam.zoom = Vector2(z, z)


## Texture of the visible slot, to hang it from a TextureRect.
func showcase_texture() -> Texture2D:
	if showcase_slot < 0 or showcase_slot >= _slots.size():
		return null
	return (_slots[showcase_slot]["viewport"] as SubViewport).get_texture()


## Layer that draws the sensors and decisions of the observed agent.
func showcase_overlay() -> AgentOverlay:
	if showcase_slot < 0 or showcase_slot >= _slots.size():
		return null
	return _slots[showcase_slot].get("overlay")


func _on_episode_finished(result: Dictionary, slot: Dictionary) -> void:
	var index: int = slot["index"]
	_results[index] = result
	episode_completed.emit(index, result)

	var arena: Arena = slot["arena"]
	slot["arena"] = null
	slot["busy"] = false
	if arena == showcase_arena:
		showcase_arena = null
	if arena != null and is_instance_valid(arena):
		# IMMEDIATE remove_child before freeing, not just queue_free().
		#
		# queue_free() deletes at the end of the frame, but the next episode's
		# _try_start runs earlier (the deferred message queue is emptied before
		# the deletion queue). With only queue_free, the new arena was added to the same
		# SubViewport while the old one was still inside, and for one tick the two
		# fights shared a physics space: the new episode's raycasts
		# hit walls and bodies from the previous one. Taking it out of the tree already
		# unregisters it from the World2D.
		arena.dispose()
		slot["viewport"].remove_child(arena)
		arena.queue_free()

	_pending -= 1
	if _pending <= 0:
		_running = false
		# Deferred: let the last arena's queue_free be processed before
		# the caller sets up the next batch.
		call_deferred("emit_signal", "batch_finished", _results.duplicate())
		return
	# The slot is free; start the next spec as soon as it is cleaned up.
	call_deferred("_try_start", slot)


func shutdown() -> void:
	showcase_arena = null
	for slot in _slots:
		var arena = slot.get("arena")
		if arena != null and is_instance_valid(arena):
			arena.queue_free()
		var vp = slot.get("viewport")
		if vp != null and is_instance_valid(vp):
			vp.queue_free()
	_slots.clear()
