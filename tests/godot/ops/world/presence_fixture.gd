extends RefCounted
const Rules = preload("res://game/rules/index.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Scenario = preload("res://game/sim/scenario.gd")

static func setup(db: RefCounted, engageable: bool = false) -> Dictionary:
	var scenario := Scenario.scenario_to_setup(db, "scenario/skirmish-whitegloves", 1)
	if not scenario.ok: return scenario
	var original: Dictionary = scenario.value.setup
	var players: Array = original.units.filter(func(unit: Dictionary) -> bool: return unit.id == "player-2")
	if players.size() != 1: return Result.failure("presence fixture requires original player-2")
	var copied := Clone.clone_value(players[0])
	if not copied.ok: return copied
	var player: Dictionary = copied.value
	player["id"] = "p"; player["pos"] = {"x": 1, "y": 1}
	var battle := original.duplicate()
	battle.merge({"id": "wanchao-presence-test", "maxRounds": 3,
		"map": {"width": 6, "height": 4, "fill": "terrain/plain", "exits": []},
		"units": [player, {"id": "e", "owner": "enemy", "pos": {"x": 5, "y": 3}, "monster": {"species": "species/hound", "grade": "D"}},
			{"id": "lord", "owner": "enemy", "pos": {"x": 2, "y": 1}, "monster": {"species": "species/tidespine", "grade": "S", "def": "monster/tidespine-chittagong"}, "presence": {"aura": "effect/kx-tidal-dread", "engageable": engageable}}],
		"objectives": [{"kind": "survive", "params": {"rounds": 3}, "for": "player", "onComplete": "win"}, {"kind": "eliminate", "params": {"slots": ["player"]}, "for": "enemy", "onComplete": "win"}]}, true)
	return Result.success(battle)

static func create(db: RefCounted, engageable: bool = false) -> Dictionary:
	var prepared := setup(db, engageable)
	if not prepared.ok: return prepared
	var created: Dictionary = Rules.create_battle(db, prepared.value, 1)
	if not created.ok: return created
	var ctx := {"db": db, "s": created.value}
	var started: Variant = Rules.start_battle(ctx)
	if failed(started): return started
	return Result.success({"setup": prepared.value, "ctx": ctx})

static func failed(value: Variant) -> bool:
	return value is Dictionary and value.get("ok") == false

static func no_error(t: RefCounted, value: Variant, label: String) -> bool:
	t.ok(not failed(value), label)
	if failed(value): printerr("PRESENCE_ERROR ", label, " ", value.error)
	return not failed(value)

static func termination_issues(ctx: Dictionary) -> Array:
	# 原 test/fuzz/invariants.ts::termination 的完整條件。
	var runtime: Dictionary = Rules.rt(ctx.s)
	var result: Variant = Rules.battle_result(ctx)
	var issues: Array = []
	if runtime.outcome == null: return issues
	if runtime.maxRounds != null and ctx.s.round > runtime.maxRounds: issues.append("round exceeds maxRounds")
	if runtime.outcome.winner != null and not ctx.s.factions.has(runtime.outcome.winner): issues.append("unknown winner")
	if result == null or failed(result): issues.append("outcome without battleResult"); return issues
	for id: String in runtime.unitStatus:
		var status: String = runtime.unitStatus[id]
		var matches: Array = result.units.filter(func(unit: Dictionary) -> bool: return unit.id == id)
		var actual: Variant = matches[0].get("status", Undefined.value()) if not matches.is_empty() else Undefined.value()
		var valid: bool = Undefined.is_undefined(actual) if status == "presence" else actual == "alive" if status == "active" else actual in ["derelict-recovered", "derelict-lost"] if status == "derelict" else actual == status
		if not valid: issues.append("result status mismatch " + id)
	return issues
