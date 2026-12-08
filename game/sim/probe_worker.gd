extends RefCounted

const Result = preload("res://game/core/result.gd")
const ContentDb = preload("res://game/content/content_db.gd")
const Ai = preload("res://game/ai/index.gd")
const Ids = preload("res://game/core/ids.gd")
const Run = preload("res://game/sim/run.gd")


static func snapshot_db(db: Variant) -> Array:
	var definitions: Dictionary = {}
	for kind in Ids.CONTENT_KINDS:
		var table: Dictionary = {}
		for def in db.all(kind):
			table[def.id] = def
		definitions[kind] = table
	return [db.packs.duplicate(), db.registries, db.rules, definitions]


static func run_probe_trial(db: Variant, pairing: Dictionary, seed: int) -> Dictionary:
	var trial: Dictionary = {"seed": seed, "winner": null, "rounds": 0, "reason": null,
		"abilityUses": {}, "protagonistAbilityUses": {}, "error": null}
	var sim := Run.scenario_to_setup(db, pairing.scenario, seed)
	if not Result.is_ok(sim):
		trial["error"] = sim.error
		return trial
	if pairing.get("noRetreat", false):
		sim.value.setup["noRetreat"] = true
	var run := Run.run_battle({"db": db, "sim": sim.value, "seed": seed})
	if not Result.is_ok(run):
		trial["error"] = run.error
		return trial
	var battle: Dictionary = run.value
	trial["rounds"] = battle.state.round
	if battle.result == null:
		trial["error"] = "戰鬥未結算：" + battle.stopped
		return trial
	trial["winner"] = battle.result.winner
	trial["reason"] = battle.result.reason
	if battle.result.get("detail", "") != "":
		trial["reason"] += ":" + battle.result.detail
	for event in battle.state.log.events:
		if event.type != "AbilityUsed":
			continue
		var ability: String = str(event.payload.get("ability", "undefined"))
		var owner: Variant = battle.state.units.get(str(event.payload.get("unit", "undefined")), {}).get("owner")
		var definition: Dictionary = db.require_def("ability", ability)
		if not Result.is_ok(definition):
			trial["error"] = definition.error
			return trial
		if definition.value.mode == "reaction":
			continue
		trial.abilityUses[ability] = trial.abilityUses.get(ability, 0) + 1
		if owner == pairing.protagonist:
			trial.protagonistAbilityUses[ability] = trial.protagonistAbilityUses.get(ability, 0) + 1
	return trial


static func run_batch(db: Variant, tasks: Array) -> Array:
	var rows: Array = []
	for task in tasks:
		rows.append({"group": task.group, "trial": run_probe_trial(db, task.pairing, task.seed)})
	return rows


static func run_snapshot(snapshot: Array, tasks: Array) -> Variant:
	var created := ContentDb.create_content_db(snapshot[0], snapshot[1], snapshot[2], snapshot[3])
	var output: Variant = run_batch(created.value, tasks) if Result.is_ok(created) else created
	# 工人只交回統計或失敗。這條執行緒的暫存 view 不交給呼叫者。
	Ai.clear_objective_snapshot_thread_cache()
	return output
