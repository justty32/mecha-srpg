extends RefCounted

const Result = preload("res://game/core/result.gd")
const Cond = preload("res://game/ops/content/cond.gd")
const Events = preload("res://game/ops/state/events.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")

static func tally_heads(contract: Dictionary, unit_died_events: Array) -> float:
	if not contract.get("settled", false) and ["active", "stage"].has(contract.status):
		var ids: Array = []
		for event: Dictionary in unit_died_events:
			if event.type == "UnitDied" and event.payload.get("unit") is String: ids.append(event.payload.unit)
		ids.sort()
		for id: String in ids:
			if not contract.heads.has(id): contract.heads[id] = 1
	var keys: Array = contract.heads.keys(); keys.sort()
	var total: float = 0
	for id: String in keys: total += contract.heads[id]
	return total

static func settle_contract(s: Dictionary, ctx: Dictionary, id: String, outcome: String, reward_factor: float = 1) -> Dictionary:
	var c: Variant = s.contracts.get(id)
	if c == null or c.get("settled", false) or not ["active", "stage"].has(c.status): return Result.success(null)
	var found: Dictionary = ctx.world.require_def("contract", c.template)
	if not Result.is_ok(found): return found
	var template: Dictionary = found.value
	var scope: Dictionary = {"contract": id, "faction": c.issuer, "node": c.target.place}
	if c.target.has("rift"): scope["rift"] = c.target.rift
	var stages: Array = template.get("stages", [])
	var stage: Variant = stages[c.stageIdx] if c.stageIdx < stages.size() else null
	var effects: Variant = load("res://game/ops/content/opseffect.gd")
	if outcome == "done" and stage != null and c.stageIdx + 1 < stages.size():
		var applied: Dictionary = effects.apply_ops_effects(s, ctx, stage.get("effects", []), scope)
		if not Result.is_ok(applied): return applied
		c["stageIdx"] += 1; c["status"] = "stage"
		if stages[c.stageIdx].has("days"): c["deadlineDay"] = s.clock.day + stages[c.stageIdx].days
		var emitted: Dictionary = ctx.emit.call("ContractStage", {"contract": id, "stage": c.stageIdx})
		if not Result.is_ok(emitted): return emitted
		return Result.success(null)
	c["settled"] = true; c["status"] = "failed" if outcome == "failed" else "done"
	var emitted: Dictionary = ctx.emit.call("ContractFailed" if outcome == "failed" else "ContractDone", {"contract": id, "partial": 1 if outcome == "partial" else 0})
	if not Result.is_ok(emitted): return emitted
	var ref: String = Events.event_ref(emitted.value)
	if outcome != "failed":
		var heads: float = tally_heads(c, [])
		var bonus: float = 0
		for b: Dictionary in template.pay.get("bonus", []):
			var condition: Dictionary = Cond.eval_ops_cond(s, ctx, b.cond, scope)
			if not Result.is_ok(condition): return condition
			if condition.value:
				var amount: Dictionary = Cond.eval_ops_num(s, ctx, b.amount, scope)
				if not Result.is_ok(amount): return amount
				bonus += amount.value
		var earned: float = (c.terms.total + c.terms.perHead * heads + bonus) * (0.5 if outcome == "partial" else reward_factor)
		var posted: Dictionary = Ledger.post(s, ctx, {"account": "cash", "delta": max(0, earned - (c.terms.advance if c.paidAdvance else 0)), "reason": "contract", "ref": ref})
		if not Result.is_ok(posted): return posted
		if stage != null:
			var applied: Dictionary = effects.apply_ops_effects(s, ctx, stage.get("effects", []), scope)
			if not Result.is_ok(applied): return applied
	var completed_effects: Dictionary = effects.apply_ops_effects(s, ctx, template.onFail if outcome == "failed" else template.onComplete, scope)
	if not Result.is_ok(completed_effects): return completed_effects
	return Result.success(null)
