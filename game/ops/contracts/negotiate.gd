extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func negotiation_policy(ctx: Dictionary) -> Dictionary:
	var found: Dictionary = ctx.world.require_def("action", "action/ops-world")
	if not Result.is_ok(found): return found
	return Result.success(found.value.rules.negotiation)

static func negotiate(state: Dictionary, ask: String, rng: Dictionary) -> Dictionary:
	var cloned: Dictionary = Clone.clone_value(state)
	if not Result.is_ok(cloned): return cloned
	var next: Dictionary = cloned.value
	var next_rng: Dictionary = Rng.clone_rng(rng)
	var c: Dictionary = next.contract
	var cfg: Dictionary = next.policy
	if c.status != "offered":
		return Result.success({"state": next, "rng": next_rng, "success": false, "withdrawn": false})
	c["annoyance"] += 1
	var success: bool = Rng.d100(next_rng) < next.issuerRep - c.annoyance * cfg.annoyancePenalty
	if success:
		if ask == "total": c.terms["total"] *= 1 + cfg.totalRaise
		elif ask == "advance": c.terms["advance"] = min(c.terms.total * next.advanceMax, c.terms.advance + c.terms.total * cfg.advanceRaise)
		else: c.terms["perHead"] = c.terms.perHead * (1 + cfg.totalRaise) if c.terms.perHead > 0 else c.terms.total * cfg.perHeadShare
	else: c["annoyance"] += 1
	var withdrawn: bool = c.annoyance > next.annoyanceMax
	if withdrawn:
		c["status"] = "cancelled"
		c["settled"] = true
		next["issuerRep"] = max(-100, next.issuerRep - cfg.withdrawRep)
	return Result.success({"state": next, "rng": next_rng, "success": success, "withdrawn": withdrawn})
