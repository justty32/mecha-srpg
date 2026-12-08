extends RefCounted

const Canonical = preload("res://game/core/canonical_json.gd")
const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Clone = preload("res://game/core/clone_state.gd")
const EventLog = preload("res://game/core/eventlog.gd")
const Scenario = preload("res://game/sim/scenario.gd")
const Rules = preload("res://game/rules/index.gd")
const Ai = preload("res://game/ai/index.gd")
const Adapter = preload("res://game/ai/adapters/rules_adapter.gd")


static func scenario_to_setup(db: Variant, scenario: Variant, seed: Variant, opts: Dictionary = {}) -> Dictionary:
	return Scenario.scenario_to_setup(db, scenario, seed, opts)


static func run_battle(opts: Dictionary) -> Dictionary:
	var db: Variant = opts.db
	var sim: Dictionary = opts.sim
	var seed: Variant = opts.seed
	var max_steps: Variant = _or_default(opts.get("maxSteps"), 10000)
	if not Scenario.integer(max_steps) or max_steps < 0:
		return Result.failure("maxSteps 必須是非負整數")
	var created: Dictionary = Rules.create_battle(db, sim.setup, seed)
	if not Result.is_ok(created):
		return created
	var state: Dictionary = created.value
	var ctx: Dictionary = {"db": db, "s": state}
	var started: Dictionary = Rules.start_battle(ctx)
	if not Result.is_ok(started):
		return started
	var query: Variant = Adapter.create_rules_query(db)
	var execute: Callable = Adapter.create_rules_exec(db)
	var commands: Array = []
	var ais: Dictionary = {}
	var cursors: Dictionary = {}
	var counts: Dictionary = {"rejected": 0, "attempts": 0}
	var round_number: int = -1
	var players: Dictionary = _or_default(opts.get("players"), {})
	var recording := func(s: Dictionary, cmd: Dictionary) -> Dictionary:
		if counts.attempts >= max_steps:
			return {"ok": false, "error": "maxSteps", "stop": true}
		var recorded := Clone.clone_value(cmd)
		if not Result.is_ok(recorded):
			return recorded
		counts["attempts"] += 1
		var reply: Dictionary = execute.call(s, cmd)
		if reply.ok:
			commands.append(recorded.value)
		elif reply.has("rejection"):
			counts["rejected"] += 1
		return reply
	var stopped := "stalled"
	while true:
		var runtime: Variant = Rules.rt(state)
		if failed(runtime):
			return runtime
		if runtime.outcome != null:
			stopped = "outcome"
			break
		if counts.attempts >= max_steps:
			stopped = "maxSteps"
			break
		var actor: Variant = Rules.current_actor(state)
		if failed(actor):
			return actor
		if actor == null:
			break
		var slots: Array = state.factions.keys()
		slots.sort_custom(Canonical._utf16_less)
		for slot in slots:
			var player: Dictionary = players.get(slot, {})
			if ais.has(slot) or player.get("kind") == "script":
				continue
			var profile: Dictionary = sim.slotProfiles.get(slot, {})
			var params: Dictionary = profile.get("params", {}).duplicate()
			params.merge(player.get("params", {}), true)
			var created_ai: Variant = Ai.create_faction_ai({"slot": slot, "seed": seed,
				"policy": _or_default(player.get("policy"), profile.get("policy", "tactical")),
				"params": params, "unitPolicies": sim.unitPolicies.get(slot, {})})
			if failed(created_ai):
				return created_ai
			ais[slot] = created_ai
			if round_number == state.round:
				var reply: Variant = Ai.start_round(created_ai, query, state)
				if failed(reply):
					return reply
		if round_number != state.round:
			round_number = state.round
			for faction_ai in ais.values():
				var reply: Variant = Ai.start_round(faction_ai, query, state)
				if failed(reply):
					return reply
		var slot: String = state.units[actor].owner
		var player: Dictionary = players.get(slot, {})
		var from: int = state.log.events.size()
		var before := commands.size()
		var turn: Variant
		if player.get("kind") == "script":
			var cursor: int = cursors.get(slot, 0)
			var cmd: Dictionary = player.commands[cursor] if cursor < player.commands.size() else {"kind": "end", "actor": actor}
			cursors[slot] = cursor + 1
			turn = recording.call(state, cmd)
		else:
			turn = Ai.run_unit_turn(ais[slot], query, state, actor, recording)
		if failed(turn):
			if turn.get("stop", false) and turn.error == "maxSteps":
				stopped = "maxSteps"
				break
			return turn
		var observed: Variant = observe_others(ais, slot, query, state, from)
		if failed(observed):
			return observed
		if before == commands.size():
			var next: Variant = Rules.current_actor(state)
			if failed(next):
				return next
			if next == actor:
				break
	var final_runtime: Variant = Rules.rt(state)
	if failed(final_runtime):
		return final_runtime
	if final_runtime.outcome != null:
		stopped = "outcome"
	var result: Variant = Rules.battle_result(ctx)
	if failed(result):
		return result
	if result != null:
		var events := Clone.clone_value(state.log.events)
		if not Result.is_ok(events):
			return events
		result["events"] = events.value
	var hashed := EventLog.hash_log(state.log)
	if not Result.is_ok(hashed):
		return hashed
	return Result.success({"state": state, "commands": commands, "rejected": counts.rejected,
		"stopped": stopped, "result": result, "hash": hashed.value})


static func observe_others(ais: Dictionary, slot: String, query: Variant, state: Dictionary, from: int) -> Variant:
	var events: Array = state.log.events.slice(from)
	for other in ais:
		if other != slot:
			var reply: Variant = Ai.observe_events(ais[other], query, state, events)
			if failed(reply):
				return reply
	return null


static func failed(value: Variant) -> bool:
	return value is Dictionary and value.get("ok") == false and value.has("error")


static func _or_default(value: Variant, fallback: Variant) -> Variant:
	return fallback if value == null or Undefined.is_undefined(value) else value
