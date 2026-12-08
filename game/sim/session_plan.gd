extends RefCounted

const Canonical = preload("res://game/core/canonical_json.gd")
const Result = preload("res://game/core/result.gd")
const Rules = preload("res://game/rules/index.gd")
const Ai = preload("res://game/ai/index.gd")
const Run = preload("res://game/sim/run.gd")
const Clone = preload("res://game/core/clone_state.gd")


static func prepare(context: Dictionary, query: Variant) -> Variant:
	var state: Dictionary = context.state
	var ais: Dictionary = context.ais
	var slots: Array = state.factions.keys()
	slots.sort_custom(Canonical._utf16_less)
	for slot in slots:
		if slot in context.human or ais.has(slot):
			continue
		var profile: Dictionary = context.slotProfiles.get(slot, {})
		var ai: Variant = Ai.create_faction_ai({"slot": slot, "seed": context.seed,
			"policy": profile.get("policy", "tactical"), "params": profile.get("params", {}),
			"unitPolicies": context.unitPolicies.get(slot, {})})
		if Run.failed(ai):
			return ai
		ais[slot] = ai
		if context.roundNumber == state.round:
			var reply: Variant = Ai.start_round(ai, query, state)
			if Run.failed(reply):
				return reply
	if context.roundNumber != state.round:
		context["roundNumber"] = int(state.round)
		for ai in ais.values():
			var reply: Variant = Ai.start_round(ai, query, state)
			if Run.failed(reply):
				return reply
	return null


static func plan(context: Dictionary, actor: String, db: Variant, query: Variant,
		canceled: Callable = Callable()) -> Dictionary:
	var state: Dictionary = context.state
	var slot: String = state.units[actor].owner
	var pending: Dictionary = {"actor": actor, "slot": slot, "from": state.log.events.size(),
		"entries": [], "index": 0, "limited": false}
	var record := func(copy: Dictionary, cmd: Dictionary) -> Dictionary:
		if canceled.is_valid() and canceled.call():
			return {"ok": false, "error": "ai-plan-canceled", "stop": true}
		if context.attempts + pending.entries.size() >= context.maxSteps:
			return {"ok": false, "error": "maxSteps", "stop": true}
		var recorded := Clone.clone_value(cmd)
		if not Result.is_ok(recorded):
			return recorded
		var reply: Dictionary = Rules.try_command({"db": db, "s": copy}, cmd)
		if not Run.failed(reply):
			pending.entries.append({"cmd": recorded.value, "ok": reply.ok})
		return reply
	var planned: Variant = Ai.run_unit_turn(context.ais[slot], query, state, actor, record)
	if Run.failed(planned):
		if not planned.get("stop", false) or planned.error != "maxSteps":
			return planned
		pending["limited"] = true
	elif not planned is Array:
		return Result.failure("AI 回合沒有回傳指令陣列")
	return Result.success(pending)
