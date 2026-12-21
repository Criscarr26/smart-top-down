class_name QualitativeReport
extends RefCounted
## Builds the QUALITATIVE benchmark (the qualitative analysis) from the data of
## the quantitative one.
##
## It does not replace the hand-written analysis: it produces the observations
## that follow directly from the numbers ("the agent fled more against Type C
## than against Type A") so the report starts from measured facts and not from
## impressions.


static func generate(rows: Array, bot_scenarios: Array = []) -> String:
	if rows.is_empty():
		return "# Qualitative benchmark\n\nNo data.\n"

	var by_scenario := _group_by(rows, "escenario")
	var lines: Array = []
	lines.append("# Qualitative benchmark of the trained agent")
	lines.append("")
	lines.append("Generated automatically from %d recorded runs." % rows.size())
	lines.append("")

	# --- Summary table per scenario ------------------------------------------
	lines.append("## Summary per scenario")
	lines.append("")
	lines.append("| Scenario | Runs | Agent wins | Agent survival (s) | Agent DPS | Success rate |")
	lines.append("|---|---|---|---|---|---|")
	var ordered_ids: Array = by_scenario.keys()
	ordered_ids.sort()
	for sid in ordered_ids:
		var group: Array = by_scenario[sid]
		var label := str((group[0] as Dictionary).get("escenario_label", sid))
		lines.append("| %s | %d | %.0f%% | %.1f | %.1f | %.2f |" % [
			label, group.size(),
			_win_rate(group) * 100.0,
			_mean(group, "tiempo_vida_agente_s"),
			_mean(group, "dps_agente"),
			_mean(group, "tasa_exito"),
		])
	lines.append("")

	# --- Observations derived from the data ---------------------------------
	lines.append("## Observations")
	lines.append("")
	for obs in _observations(by_scenario):
		lines.append("- %s" % obs)
	lines.append("")

	# --- Limitations ----------------------------------------------------------
	lines.append("## Known limitations")
	lines.append("")
	for lim in limitations(bot_scenarios):
		lines.append("- %s" % lim)
	lines.append("")
	return "\n".join(lines)


## Observations derived from the data, as a list.
##
## Public so the Excel file and the Markdown report come from the SAME source.
## If the Excel file rebuilt the text on its own, the two deliverables could end
## up saying different things about the same run.
static func observations(rows: Array) -> Array:
	if rows.is_empty():
		return []
	return _observations(_group_by(rows, "escenario"))


## Methodological limitations, as a list.
static func limitations(bot_scenarios: Array = []) -> Array:
	var ids: Array = bot_scenarios if not bot_scenarios.is_empty() \
			else ScenarioCatalog.bot_substituted_ids()
	return [
		"The \"human player\" scenarios (%s) were run against the stand-in bot " % ", ".join(ids)
			+ "`ScriptedBot`, not against a person. A human cannot take part in an "
			+ "automated sweep of thousands of matches. These results measure the agent "
			+ "against a SIMULATED-HUMAN opponent with fixed rules and must be reported as "
			+ "such; complement them with manual matches against a real human.",
		"The variable sweep is OFAT (one variable at a time from a base configuration), "
			+ "not full factorial. It measures marginal effects; it does not detect interactions "
			+ "between variables.",
		"The agent receives the distance and angle to its target even when it cannot see it; "
			+ "occlusion is handled separately by the line-of-sight sensor. It is a design decision, "
			+ "but it means the agent does not have to solve search with partial information.",
	]


## Below this share of decisions, an action is considered anecdotal and is not
## compared with another: ratios between near-zero numbers trigger false
## conclusions.
const _MIN_RELEVANT_SHARE := 0.02


static func _observations(by_scenario: Dictionary) -> Array:
	var obs: Array = []

	# Comparing the flee rate between enemy types.
	var flee_a := _mean_action(by_scenario, "s01_A_1v1", "Huir")
	var flee_c := _mean_action(by_scenario, "s03_C_1v1", "Huir")
	if flee_a >= 0.0 and flee_c >= 0.0:
		# Comparing ratios when both values are near zero produces meaningless
		# sentences such as "fled more from Type A (0%) than from Type C (0%)":
		# a gap between 0.4% and 0.1% is threefold as a ratio, but it means
		# nothing. Below this threshold there is no comparison.
		if flee_a < _MIN_RELEVANT_SHARE and flee_c < _MIN_RELEVANT_SHARE:
			obs.append("The agent practically never fled in the 1v1 duels "
					+ "(%.1f%% of its decisions against Type A and %.1f%% against Type C): "
					% [flee_a * 100.0, flee_c * 100.0]
					+ "its policy is to stand and fight, whatever the opponent type.")
		elif flee_c > flee_a * 1.15:
			obs.append("Against the Type C enemy the agent fled more than against Type A "
					+ "(%.0f%% vs %.0f%% of its decisions): the kiter forces it to give up "
					% [flee_c * 100.0, flee_a * 100.0]
					+ "distance, while against the melee chaser it pays to stand its ground.")
		elif flee_a > flee_c * 1.15:
			obs.append("The agent fled more from Type A (%.0f%%) than from Type C (%.0f%%), "
					% [flee_a * 100.0, flee_c * 100.0]
					+ "which suggests it learned to avoid melee combat.")
		else:
			obs.append("The flee rate is similar against Type A and Type C (%.0f%% vs %.0f%%): "
					% [flee_a * 100.0, flee_c * 100.0]
					+ "the agent does not adapt its policy to the opponent type.")

	# Use of defense against Type B.
	var defend_b := _mean_action(by_scenario, "s02_B_1v1", "Defender")
	if defend_b >= 0.0:
		if defend_b > 0.15:
			obs.append("Against Type B (turret) the agent spent %.0f%% of its decisions "
					% (defend_b * 100.0)
					+ "defending, using the shield against ranged fire.")
		else:
			obs.append("The agent barely used defense against Type B (%.0f%%): "
					% (defend_b * 100.0)
					+ "it preferred closing the distance to blocking projectiles.")

	# Unearned wins: it wins but deals no damage.
	#
	# This check exists because it really happened in the first runs: the
	# agent scored 100% wins against Type A with 0.0 DPS. It was not winning --
	# the enemy killed itself on a spike while chasing it. Without this
	# warning, the win table reads as the agent's success and the report's
	# conclusion would be false.
	for sid in by_scenario:
		var group: Array = by_scenario[sid]
		var wr := _win_rate(group)
		var dps := _mean(group, "dps_agente")
		var kills := _mean(group, "kills_agente")
		# The discriminator is KILLS, not damage per second.
		#
		# The first version also required dps < 1.0, and so it stayed silent in
		# the real case: against Type A the agent deals 4.0 damage per second and
		# still kills 0.00 opponents. It hits but does not finish; the spike
		# does. An agent that wounds without killing and still "wins" is exactly
		# the case to flag.
		if wr >= 0.5 and kills < 0.25:
			var label := str((group[0] as Dictionary).get("escenario_label", sid))
			var oponentes: float = maxf(1.0, _mean(group, "oponentes_total"))
			# How much of that win rate was earned by finishing, and how much not.
			#
			# The previous version flatly stated that "those wins are NOT its
			# own". With the current physics that became WRONG: the agent does
			# finish in part of the episodes. Splitting the points between what it
			# earned and what the level gave it is just as clear and is also
			# true.
			var propias: float = clampf(kills / oponentes, 0.0, 1.0)
			var ajenas: float = maxf(0.0, wr - propias)
			obs.append("WARNING for \"%s\": the agent wins %.0f%% of the matches but only "
					% [label, wr * 100.0]
					+ "finishes off %.0f%% of its opponents (%.2f on average, with %.1f damage per "
					% [propias * 100.0, kills, dps]
					+ "second: it hits, but does not always finish). About %.0f points of that win "
					% [ajenas * 100.0]
					+ "rate come from opponents that die on the level's spikes, not by its hand. "
					+ "Read this row together with the success rate, never on its own.")

	# Effect of increasing the number of opponents.
	var solo := _mean_over(by_scenario, ["s01_A_1v1", "s02_B_1v1", "s03_C_1v1"], "tasa_exito")
	var many := _mean_over(by_scenario, ["s05_A_varios", "s06_B_varios", "s07_C_varios"], "tasa_exito")
	if solo >= 0.0 and many >= 0.0:
		var verb := "drops" if many < solo else ("rises" if many > solo else "stays")
		obs.append("The success rate %s from %.2f in the 1v1 duels to %.2f against several "
				% [verb, solo, many]
				+ "opponents, which is the stress test of the catalog.")

	# Advantage of playing as a group.
	var one_agent := _mean_over(by_scenario, ["s08_mixto_1agente"], "tasa_exito")
	var many_agents := _mean_over(by_scenario, ["s09_mixto_varios"], "tasa_exito")
	if one_agent >= 0.0 and many_agents >= 0.0:
		var verb := "improves" if many_agents > one_agent else "worsens"
		obs.append("With several agents against the mixed group the success rate %s "
				% verb + "(%.2f vs %.2f with a single agent)." % [many_agents, one_agent])

	# Hardest scenario.
	#
	# Several scenarios can tie at 0% wins, so keeping the first one that shows
	# up picks one at random and the claim does not hold. Ties are broken by the
	# agent's SURVIVAL TIME: between two scenarios it always loses, the hardest
	# is the one where it lasts the least.
	var worst_id := ""
	var worst_rate := 2.0
	var worst_life := INF
	var tied: Array = []
	for sid in by_scenario:
		var wr := _win_rate(by_scenario[sid])
		var life := _mean(by_scenario[sid], "tiempo_vida_agente_s")
		if wr < worst_rate or (is_equal_approx(wr, worst_rate) and life < worst_life):
			worst_rate = wr
			worst_life = life
			worst_id = str(sid)
	for sid in by_scenario:
		if is_equal_approx(_win_rate(by_scenario[sid]), worst_rate):
			tied.append(str(sid))

	if worst_id != "":
		var label := str((by_scenario[worst_id][0] as Dictionary).get("escenario_label", worst_id))
		var frase := "The hardest scenario was \"%s\": %.0f%% wins, and the agent " \
				% [label, worst_rate * 100.0] \
				+ "lasts only %.1f s on average." % worst_life
		if tied.size() > 1:
			frase += " %d scenarios are tied at that %.0f%% win rate; " \
					% [tied.size(), worst_rate * 100.0] \
					+ "the tie is broken by survival time."
		obs.append(frase)

	# Inactivity (threshold-based activation).
	var idle_total := 0.0
	var idle_n := 0
	for sid in by_scenario:
		for r in by_scenario[sid]:
			idle_total += float((r as Dictionary).get("ticks_inactivo", 0))
			idle_n += 1
	if idle_n > 0 and idle_total / float(idle_n) > 60.0:
		obs.append("The agent spent an average of %.0f ticks per episode without triggering any "
				% (idle_total / float(idle_n))
				+ "action. It is a symptom of an activation threshold set too high: the network "
				+ "does not reach the minimum confidence and the agent stands still.")

	return obs


# --- Statistical helpers -----------------------------------------------------

static func _group_by(rows: Array, key: String) -> Dictionary:
	var out := {}
	for r in rows:
		var k := str((r as Dictionary).get(key, ""))
		if not out.has(k):
			out[k] = []
		out[k].append(r)
	return out


static func _mean(group: Array, field: String) -> float:
	if group.is_empty():
		return 0.0
	var total := 0.0
	for r in group:
		total += float((r as Dictionary).get(field, 0.0))
	return total / float(group.size())


static func _mean_over(by_scenario: Dictionary, ids: Array, field: String) -> float:
	var total := 0.0
	var n := 0
	for sid in ids:
		if not by_scenario.has(sid):
			continue
		for r in by_scenario[sid]:
			total += float((r as Dictionary).get(field, 0.0))
			n += 1
	return -1.0 if n == 0 else total / float(n)


static func _win_rate(group: Array) -> float:
	if group.is_empty():
		return 0.0
	var wins := 0
	for r in group:
		if str((r as Dictionary).get("ganador", "")) == "agente":
			wins += 1
	return float(wins) / float(group.size())


## Mean share of decisions spent on one action in a scenario.
## Returns -1 if there is no data.
##
## Accepts both forms the action mix can come in: the separate `acc_<action>`
## column (the current one) and the `mezcla_acciones` dictionary (from older
## runs). Without the first case, the report went silent about behavior as soon
## as the mix was split into columns.
static func _mean_action(by_scenario: Dictionary, scenario_id: String, action: String) -> float:
	if not by_scenario.has(scenario_id):
		return -1.0
	var column := "acc_" + action
	var total := 0.0
	var n := 0
	for r in by_scenario[scenario_id]:
		var row := r as Dictionary
		if row.has(column):
			total += float(row[column])
			n += 1
			continue
		var mix = row.get("mezcla_acciones", null)
		if mix is Dictionary and mix.has(action):
			total += float(mix[action])
			n += 1
	return -1.0 if n == 0 else total / float(n)
