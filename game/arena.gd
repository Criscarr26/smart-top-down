class_name Arena
extends Node2D
## A combat instance: sets up the level, runs the simulation tick by tick and
## produces the episode result.
##
## It is the same class for playing and for training. That the playable match and the
## thousands of benchmark matches run exactly the same code is what
## makes the trained agent behave the same in both; if training
## used a separate simulator, what was learned would not transfer.
##
## TICK ORDER (fixed, hence the reproducibility):
##   1. actor upkeep (cooldowns, shield)
##   2. target reassignment (every TARGET_REFRESH_TICKS)
##   3. decision + action of each actor, in stable creation order
##   4. projectiles
##   5. potion pickup
##   6. spikes
##   7. end condition

signal episode_finished(result: Dictionary)

const TARGET_REFRESH_TICKS := 15

var spec: ArenaSpec
var data: LevelData
var nav: NavGrid

var actors: Array = []        # creation order; do NOT reorder
var projectiles: Array = []
var potions: Array = []
var spikes: Array = []
var agents: Array = []        # AgentEnemy only
var opponents: Array = []     # everything that fights against the agents

var tick: int = 0
var running: bool = false
var interactive: bool = false
var finished_reason: String = ""

## This arena's own generator. It is what allows running episodes in
## parallel without their randomness interfering (see the note in Actor.rng).
var rng := RandomNumberGenerator.new()

var _walls: StaticBody2D
var _actor_container: Node2D
var _projectile_container: Node2D

## This episode's fitness weights, already resolved.
var _weights: Fitness.Weights
## Local copy of the combat radius: _tick_engagement reads it every tick and
## for every pair of actors, and going down to the object's property in that loop
## shows when 16 arenas run at once.
var _engage_range: float = Fitness.ENGAGE_RANGE


func setup(p_spec: ArenaSpec, p_interactive: bool = false) -> void:
	spec = p_spec
	interactive = p_interactive
	rng.seed = p_spec.seed
	rng.state = 0

	_weights = spec.fitness_weights if spec.fitness_weights != null else Fitness.defaults()
	_engage_range = _weights.engage_range

	data = LevelMaps.by_name(spec.level_name)
	nav = WorldBuilder.build_nav_grid(data)

	_walls = WorldBuilder.build_walls(data)
	add_child(_walls)

	_actor_container = Node2D.new()
	_actor_container.name = "Actors"
	add_child(_actor_container)
	_projectile_container = Node2D.new()
	_projectile_container.name = "Projectiles"
	add_child(_projectile_container)

	for s in WorldBuilder.build_spikes(data):
		spikes.append(s)
		add_child(s)
		if interactive:
			s.enable_visuals()
	for p in WorldBuilder.build_potions(data):
		potions.append(p)
		add_child(p)
		if interactive:
			p.enable_visuals()

	_spawn_all()
	_assign_targets()
	tick = 0
	running = true
	queue_redraw()


func _physics_process(_delta: float) -> void:
	# The engine's delta is deliberately ignored: the simulation advances with
	# GameConfig.SIM_DT so that speeding up with Engine.time_scale does not change the
	# result. See the note in GameConfig.
	if running:
		step()


## One complete simulation tick.
func step() -> void:
	tick += 1

	for a in actors:
		(a as Actor).sim_tick()

	if tick % TARGET_REFRESH_TICKS == 0:
		_assign_targets()

	for a in actors:
		var actor := a as Actor
		if not actor.alive:
			continue
		if actor is Enemy:
			(actor as Enemy).think(GameConfig.SIM_DT)
		elif actor is AgentEnemy:
			(actor as AgentEnemy).think(GameConfig.SIM_DT)
		elif actor is ScriptedBot:
			(actor as ScriptedBot).think(GameConfig.SIM_DT)
		elif actor is Player:
			(actor as Player).think(GameConfig.SIM_DT)

	_tick_projectiles()
	_tick_potions()
	_tick_spikes()
	_tick_engagement()
	_check_end_conditions()


# =============================================================================
# Building the scenario
# =============================================================================

func _spawn_all() -> void:
	# The agents take the enemy spawn positions, and their
	# opponents the player's: they end up separated by the width of the level, which
	# is what makes the episode start with an approach phase instead of
	# everyone bunched together.
	var agent_points := _spawn_points(spec.agent_count, data.enemy_spawns)
	for i in spec.agent_count:
		_spawn_agent(agent_points[i])

	var opponent_count := spec.total_fsm_enemies()
	if spec.opponent_kind != ArenaSpec.Opponent.NONE:
		opponent_count += 1
	var opponent_points := _spawn_points(opponent_count, data.player_spawns)
	var idx := 0

	if spec.opponent_kind == ArenaSpec.Opponent.HUMAN:
		_spawn_player(opponent_points[idx]); idx += 1
	elif spec.opponent_kind == ArenaSpec.Opponent.BOT:
		_spawn_bot(opponent_points[idx]); idx += 1

	for entry in spec.fsm_enemies:
		var type_id := str(entry.get("type", "A"))
		for _i in int(entry.get("count", 1)):
			_spawn_fsm_enemy(type_id, opponent_points[idx])
			idx += 1

	# The healer (Type D) needs to see its teammates. It is given the LIVE list
	# of actors, not a copy: it is read every few ticks and copying it on every
	# read would be constant garbage in a sweep of tens of thousands of
	# episodes. It is injected at the end because until here they do not all exist.
	for a in actors:
		if a is Enemy:
			(a as Enemy).squad = actors


## Returns `count` spawn positions. Uses the map's while there are any, and
## then random free cells; it never fails for lack of defined points.
func _spawn_points(count: int, preferred: Array) -> Array:
	var out: Array = []
	for cell in preferred:
		if out.size() >= count:
			break
		out.append(data.cell_center(cell))
	if out.size() < count:
		var pool := _shuffled(nav.free_cells())
		for c in pool:
			if out.size() >= count:
				break
			var world: Vector2 = nav.cell_to_world(c)
			var too_close := false
			for existing in out:
				if (existing as Vector2).distance_to(world) < GameConfig.CELL_SIZE * 2.0:
					too_close = true
					break
			if not too_close:
				out.append(world)
	# Last resort: repeat the level center.
	while out.size() < count:
		out.append(data.cell_center(Vector2i(data.width / 2, data.height / 2)))
	return out


func _spawn_agent(at: Vector2) -> void:
	var config: GAConfig = spec.ga_config if spec.ga_config != null else GAConfig.new()
	var net := NeuralNetwork.new(config.topology())
	if spec.agent_genome != null and spec.agent_genome.size() == net.param_count():
		net.set_params(spec.agent_genome.params)
	else:
		net.set_params(Genome.create(net.param_count(), config.init_mode, config.init_scale).params)

	var agent := AgentEnemy.new()
	agent.position = at
	_register(agent)
	agent.configure(EnemyProfile.agent(), nav, potions, net, config)
	agent.setup_team(Actor.Team.ENEMY)
	_enable_visuals(agent)
	agents.append(agent)


func _spawn_fsm_enemy(type_id: String, at: Vector2) -> void:
	var enemy := Enemy.new()
	enemy.position = at
	_register(enemy)
	enemy.configure(EnemyProfile.by_type(type_id), nav, potions)
	# In the benchmark scenarios the FSM enemies are the agent's RIVALS,
	# so they go on the opposite side. In the playable match they share
	# a side with the agent against the human player.
	enemy.setup_team(Actor.Team.PLAYER if spec.fsm_opposes_agent else Actor.Team.ENEMY)
	_enable_visuals(enemy)
	if spec.fsm_opposes_agent:
		opponents.append(enemy)


func _spawn_bot(at: Vector2) -> void:
	var bot := ScriptedBot.new()
	bot.position = at
	_register(bot)
	bot.configure(nav, potions)
	_enable_visuals(bot)
	opponents.append(bot)


func _spawn_player(at: Vector2) -> void:
	var player := Player.new()
	player.position = at
	_register(player)
	player.configure()
	_enable_visuals(player)
	opponents.append(player)


## Creates the actor's sprite, already with its final `sprite_kind`. Only in
## interactive mode.
func _enable_visuals(actor: Actor) -> void:
	if interactive:
		actor.enable_visuals()


## Instances an FSM enemy at runtime, at least `minimo` pixels from a
## given point (usually the player). The wave director uses it.
##
## The benchmark never calls it: its scenarios are fully declared in the
## ArenaSpec before starting, which is what makes them reproducible. Spawning
## enemies mid-episode is a playable-mode mechanic.
func spawn_wave_enemy(type_id: String, lejos_de: Vector2, minimo: float = 250.0) -> Enemy:
	var candidatas := _shuffled(nav.free_cells())
	var punto := Vector2.ZERO
	var encontrado := false
	for c in candidatas:
		var mundo: Vector2 = nav.cell_to_world(c)
		if mundo.distance_to(lejos_de) >= minimo:
			punto = mundo
			encontrado = true
			break
	if not encontrado:
		# Small level or player in the center: the farthest point available
		# is accepted instead of not spawning.
		var mejor := -1.0
		for c in candidatas:
			var mundo: Vector2 = nav.cell_to_world(c)
			var d := mundo.distance_to(lejos_de)
			if d > mejor:
				mejor = d
				punto = mundo
		if mejor < 0.0:
			return null

	_spawn_fsm_enemy(type_id, punto)
	var nuevo := actors[actors.size() - 1] as Enemy
	if interactive and nuevo != null:
		nuevo.enable_visuals()
	# The squad is the live list, but the ones that already existed got it before
	# this one was born; it is enough to give it to the new one.
	if nuevo != null:
		nuevo.squad = actors
	_assign_targets()
	return nuevo


## Fisher-Yates with the arena's generator.
func _shuffled(arr: Array) -> Array:
	var out := arr.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out


func _register(actor: Actor) -> void:
	actor.rng = rng
	actor.projectile_requested.connect(_on_projectile_requested)
	_actor_container.add_child(actor)
	actors.append(actor)
	# In the benchmark there is nothing to draw: turning off each actor's _process
	# saves one queue_redraw per actor per frame across dozens of arenas.
	actor.set_process(interactive)
	# NOTE: enable_visuals() is NOT called here. `sprite_kind` is set by configure(),
	# which runs after _register(), so doing it here would give every
	# actor the default sprite (the player's). Each _spawn_* calls it when it
	# finishes configuring.


# =============================================================================
# Tick subsystems
# =============================================================================

## Each actor targets the nearest live rival on the opposing side.
func _assign_targets() -> void:
	for a in actors:
		var actor := a as Actor
		if not actor.alive:
			continue
		var best: Actor = null
		var best_d := INF
		for b in actors:
			var other := b as Actor
			if other == actor or not other.alive or other.team == actor.team:
				continue
			var d := actor.global_position.distance_squared_to(other.global_position)
			if d < best_d:
				best_d = d
				best = other
		if actor is Enemy:
			(actor as Enemy).target = best
		elif actor is AgentEnemy:
			(actor as AgentEnemy).target = best
		elif actor is ScriptedBot:
			(actor as ScriptedBot).target = best


func _on_projectile_requested(shooter: Actor, from: Vector2, dir: Vector2, damage: float) -> void:
	var p := Projectile.new()
	_projectile_container.add_child(p)
	p.setup(shooter, from, dir, damage)
	p.set_process(interactive)
	if interactive:
		p.enable_visuals()
	projectiles.append(p)


func _tick_projectiles() -> void:
	# Walked backwards so items can be deleted without invalidating the indexes.
	for i in range(projectiles.size() - 1, -1, -1):
		var p := projectiles[i] as Projectile
		if p == null or not is_instance_valid(p):
			projectiles.remove_at(i)
			continue
		if not p.sim_tick():
			projectiles.remove_at(i)
			p.queue_free()


func _tick_potions() -> void:
	for p in potions:
		(p as Potion).sim_tick()
	for a in actors:
		var actor := a as Actor
		if not actor.alive:
			continue
		for p in potions:
			var potion := p as Potion
			if not potion.available:
				continue
			if actor.global_position.distance_to(potion.global_position) \
					<= GameConfig.POTION_PICKUP_RADIUS + GameConfig.ACTOR_RADIUS:
				if potion.take():
					actor.potions += 1
					# Enemies drink it on the spot; the player and the bot
					# keep it and decide when to use it.
					if actor.auto_use_potions:
						actor.try_use_potion()
				break


func _tick_spikes() -> void:
	for a in actors:
		var actor := a as Actor
		if not actor.alive:
			continue
		for s in spikes:
			if (s as Spike).kills(actor.global_position):
				Audio.play("spike", actor.global_position)
				actor.die(null)   # no attacker: the spike credits the kill to nobody
				break


## The episode ends when a whole SIDE falls, not when the actors of
## a specific list fall. It is counted by team because in the playable match the
## FSM enemies share a side with the agent against the human player, and
## looking only at `agents` and `opponents` those enemies would not count at all.
## Counts the ticks each actor spends in combat range of a live rival.
## It is the fitness function's shaping term: without it, the genetic
## algorithm cannot tell an agent that looks for a fight from one that hides
## until one of them learns by chance to deal damage.
func _tick_engagement() -> void:
	for a in actors:
		var actor := a as Actor
		if not actor.alive:
			continue
		for b in actors:
			var other := b as Actor
			if other == actor or not other.alive or other.team == actor.team:
				continue
			if actor.global_position.distance_to(other.global_position) <= _engage_range:
				actor.ticks_engaged += 1
				break


func _check_end_conditions() -> void:
	var player_alive := 0
	var player_total := 0
	var enemy_alive := 0
	var enemy_total := 0
	for a in actors:
		var actor := a as Actor
		if actor.team == Actor.Team.PLAYER:
			player_total += 1
			if actor.alive:
				player_alive += 1
		else:
			enemy_total += 1
			if actor.alive:
				enemy_alive += 1

	if spec.finish_on_side_wipe and enemy_total > 0 and enemy_alive == 0:
		_finish("bando_enemigo_eliminado")
	elif player_total > 0 and player_alive == 0:
		_finish("bando_jugador_eliminado")
	elif tick >= spec.max_ticks:
		_finish("tiempo_agotado")


func _finish(reason: String) -> void:
	if not running:
		return
	running = false
	finished_reason = reason
	episode_finished.emit(build_result())


# =============================================================================
# Episode result (the report's 4 metrics)
# =============================================================================

func build_result() -> Dictionary:
	var seconds := float(tick) / float(GameConfig.TICKS_PER_SECOND)

	var agent_damage := 0.0
	var agent_kills := 0
	var agent_ticks := 0
	var agent_taken := 0.0
	var agent_potions := 0
	var agents_alive := 0
	var idle_ticks := 0
	var action_mix := {}
	for a in agents:
		var ag := a as AgentEnemy
		agent_damage += ag.damage_dealt
		agent_kills += ag.kills
		agent_ticks += ag.ticks_alive
		agent_taken += ag.damage_taken
		agent_potions += ag.potions_used
		idle_ticks += ag.idle_ticks
		if ag.alive:
			agents_alive += 1
		var dist := ag.action_distribution()
		for k in dist:
			action_mix[k] = float(action_mix.get(k, 0.0)) + float(dist[k])
	var n_agents: int = maxi(1, agents.size())
	for k in action_mix:
		action_mix[k] = float(action_mix[k]) / float(n_agents)

	var opp_damage := 0.0
	var opp_ticks := 0
	var opponents_alive := 0
	for o in opponents:
		var op := o as Actor
		opp_damage += op.damage_dealt
		opp_ticks += op.ticks_alive
		if op.alive:
			opponents_alive += 1

	var winner := "empate"
	if agents_alive > 0 and opponents_alive == 0:
		winner = "agente"
	elif agents_alive == 0 and opponents_alive > 0:
		winner = "oponente"

	# Average lifetime per side, in seconds.
	var agent_life := float(agent_ticks) / float(n_agents) / float(GameConfig.TICKS_PER_SECOND)
	var opp_life := 0.0
	if not opponents.is_empty():
		opp_life = float(opp_ticks) / float(opponents.size()) / float(GameConfig.TICKS_PER_SECOND)

	# DPS: damage dealt divided by the time the side was alive.
	var agent_dps := 0.0 if agent_life <= 0.0 else agent_damage / agent_life
	var opp_dps := 0.0 if opp_life <= 0.0 else opp_damage / opp_life

	# Success rate: how many opponents the agent killed out of the total there were.
	var success_rate := 0.0
	if not opponents.is_empty():
		success_rate = clampf(float(agent_kills) / float(opponents.size()), 0.0, 1.0)

	var victory := winner == "agente"
	var draw := winner == "empate"
	var fitness_total := 0.0
	var engaged_ticks := 0
	for a in agents:
		fitness_total += Fitness.evaluate(
				a as Actor, victory, draw, (a as AgentEnemy).idle_ticks, _weights)
		engaged_ticks += (a as Actor).ticks_engaged

	return {
		"escenario": spec.scenario_id,
		"escenario_label": spec.scenario_label,
		"nivel": spec.level_name,
		"semilla": spec.seed,
		"motivo_fin": finished_reason,
		"duracion_s": seconds,
		"ticks": tick,
		# --- the report's 4 metrics ---
		"ganador": winner,
		"tiempo_vida_agente_s": agent_life,
		"tiempo_vida_oponente_s": opp_life,
		"dps_agente": agent_dps,
		"dps_oponente": opp_dps,
		"tasa_exito": success_rate,
		# --- analysis support ---
		"dano_hecho_agente": agent_damage,
		"dano_recibido_agente": agent_taken,
		"kills_agente": agent_kills,
		"pociones_agente": agent_potions,
		# How many agents ENTERED combat, not just how many are still alive. Without
		# this column the table cannot tell a one-agent scenario from
		# a several-agent one where almost all died: in both cases
		# "agentes_vivos" ends at 1 or 0.
		"agentes_total": agents.size(),
		"agentes_vivos": agents_alive,
		"oponentes_vivos": opponents_alive,
		"oponentes_total": opponents.size(),
		"ticks_inactivo": idle_ticks,
		"ticks_en_combate": engaged_ticks,
		"fitness": fitness_total,
		"mezcla_acciones": action_mix,
	}


## Sum of the agents' fitness. The trainer uses it.
func agent_fitness() -> float:
	var victory := true
	for o in opponents:
		if (o as Actor).alive:
			victory = false
			break
	var draw := finished_reason == "tiempo_agotado"
	var total := 0.0
	for a in agents:
		total += Fitness.evaluate(
				a as Actor, victory, draw, (a as AgentEnemy).idle_ticks, _weights)
	return total


# =============================================================================
# Presentation
# =============================================================================

func _draw() -> void:
	if not interactive or data == null:
		return
	WorldBuilder.draw_level(self, data)


func world_size() -> Vector2:
	if data == null:
		return Vector2.ZERO
	return Vector2(data.width, data.height) * GameConfig.CELL_SIZE


## Frees the cyclic references of all actors before destroying the
## arena. Without this, the benchmark sweep leaves behind every enemy it has
## created and the process memory grows for hours (see Actor.dispose).
func dispose() -> void:
	running = false
	for a in actors:
		var actor := a as Actor
		if actor != null and is_instance_valid(actor):
			actor.dispose()
	actors.clear()
	agents.clear()
	opponents.clear()
	projectiles.clear()
	potions.clear()
	spikes.clear()
	nav = null
	data = null
