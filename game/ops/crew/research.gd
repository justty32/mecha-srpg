extends RefCounted

const Result = preload("res://game/core/result.gd")

static func research_ready(s: Dictionary, ctx: Dictionary, def: Dictionary) -> bool:
	for id: String in def.requires:
		var d: Variant = ctx.world.get_def("research", id)
		if d != null:
			if not s.research.get(d.id, {}).get("done", false): return false
		elif not s.flags.get("unlocked:" + id, 0): return false
	return true

static func finish_research(s: Dictionary, ctx: Dictionary, id: String, hours: float) -> Dictionary:
	var found: Dictionary = ctx.world.require_def("research", id)
	if not Result.is_ok(found): return found
	var def: Dictionary = found.value
	if not s.research.has(def.id): s.research[def.id] = {"def": def.id, "hoursDone": 0, "coinPaid": false, "done": false}
	var state: Dictionary = s.research[def.id]
	state["hoursDone"] = min(def.cost.techHours, hours)
	state["coinPaid"] = true
	if state.done or state.hoursDone < def.cost.techHours: return Result.success(null)
	state["done"] = true
	for unlock: Dictionary in def.unlocks: s.flags["unlocked:" + unlock.id] = 1
	var emitted: Dictionary = ctx.emit.call("ResearchDone", {"research": def.id})
	if not Result.is_ok(emitted): return emitted
	return Result.success(null)
