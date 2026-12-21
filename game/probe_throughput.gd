extends Node
## Performance diagnostic: measures simulation ticks per real second with N
## arenas in parallel. It is the measure that decides whether the full benchmark
## sweep is viable on this computer or the forward pass has to move to C#.
##
## It runs as a SCENE, not with --script: in --script mode the project's
## class_name cache is not populated and the project's own classes (Arena, Genome,
## Enemy...) resolve to bare GDScript, with "Nonexistent
## function 'new'" errors. It is a limitation of script mode, not of the project.
##
## Usage:
##   godot --headless --path . res://game/probe_throughput.tscn -- [arenas] [speed-up]

var n_arenas: int = 4
var speed: float = 40.0
var seconds: int = 4

var _arenas: Array = []
var _start_ms: int = 0


func _ready() -> void:
	var user_args := OS.get_cmdline_user_args()
	if user_args.size() > 0:
		n_arenas = maxi(1, int(user_args[0]))
	if user_args.size() > 1:
		speed = maxf(1.0, float(user_args[1]))

	Engine.max_fps = 0
	Engine.physics_ticks_per_second = int(GameConfig.TICKS_PER_SECOND * speed)
	Engine.max_physics_steps_per_frame = maxi(256, int(speed) * 8)

	print("--- probe throughput ---")
	print("parallel arenas:             %d" % n_arenas)
	print("requested speed-up:          x%.0f" % speed)
	print("physics_ticks_per_second:    %d" % Engine.physics_ticks_per_second)
	print("max_physics_steps_per_frame: %d" % Engine.max_physics_steps_per_frame)

	for i in n_arenas:
		var vp := SubViewport.new()
		vp.world_2d = World2D.new()
		vp.size = Vector2i(1, 1)
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(vp)

		var spec := ArenaSpec.create("probe", "probe")
		spec.level_name = "validation"
		spec.ga_config = ExperimentMatrix.baseline()
		spec.agent_count = 1
		spec.opponent_kind = ArenaSpec.Opponent.NONE
		spec.with_enemies("A", 1)
		spec.with_enemies("C", 1)
		spec.seed = 1000 + i
		spec.max_ticks = 1_000_000_000   # it must not end: here we measure speed

		var arena := Arena.new()
		vp.add_child(arena)
		arena.setup(spec, false)
		_arenas.append(arena)

	_start_ms = Time.get_ticks_msec()
	await get_tree().create_timer(float(seconds)).timeout
	_report()


func _report() -> void:
	var elapsed := float(Time.get_ticks_msec() - _start_ms) / 1000.0
	var total_ticks := 0
	for a in _arenas:
		total_ticks += (a as Arena).tick
	var per_arena: float = float(total_ticks) / float(n_arenas) / maxf(0.001, elapsed)
	var aggregate: float = float(total_ticks) / maxf(0.001, elapsed)

	print("")
	print("real time:             %.2f s" % elapsed)
	print("ticks/s per arena:     %.0f   (x1 would be 60)" % per_arena)
	print("aggregate ticks/s:     %.0f" % aggregate)
	print("effective speed-up:    x%.1f  (x%.0f requested)" % [per_arena / 60.0, speed])
	print("")
	print("A 60 s game episode (3600 ticks) takes %.1f real s."
			% (3600.0 / maxf(1.0, per_arena)))
	print("The 10 scenarios x 1 repetition take ~%.0f s."
			% (10.0 * 3600.0 / maxf(1.0, aggregate)))
	get_tree().quit()
