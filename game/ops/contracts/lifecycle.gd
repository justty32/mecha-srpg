extends RefCounted

const Result = preload("res://game/core/result.gd")
const Offer = preload("res://game/ops/contracts/offer.gd")
const Negotiate = preload("res://game/ops/contracts/negotiate.gd")
const Tally = preload("res://game/ops/contracts/tally.gd")
const Move = preload("res://game/ops/world/move.gd")
const Events = preload("res://game/ops/state/events.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")

static func offer_contract(s: Dictionary, ctx: Dictionary, template: String, issuer: String, target: Dictionary) -> Dictionary:
	return Offer.offer_contract(s, ctx, template, issuer, target)

static func contracts_daily2(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/contracts/board.gd").contracts_daily2(s, ctx)

static func cmd_board(s: Dictionary, _ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return {"ok": false, "error": "unknown-contract"} if cmd.get("contract", "") != "" and not s.contracts.has(cmd.contract) else {"ok": true}

static func cmd_accept(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var c: Variant = s.contracts.get(cmd.contract)
	if c == null or c.status != "offered": return {"ok": false, "error": "not-offered"}
	if s.clock.day > c.deadlineDay: return {"ok": false, "error": "expired"}
	var path: Dictionary = Move.shortest_path(s, ctx, s.ship.pos, c.target.place)
	if not Result.is_ok(path): return path
	if path.value == null: return {"ok": false, "error": "unreachable"}
	var found: Dictionary = ctx.world.require_def("contract", c.template)
	if not Result.is_ok(found): return found
	var template: Dictionary = found.value
	if template.kind == "join": return load("res://game/ops/war/merc.gd").accept_join(s, ctx, c, cmd.get("ask"))
	if not Offer.eligible(s, ctx, template, c.issuer): return {"ok": false, "error": "issuer-unavailable"}
	if cmd.get("ask", "") != "":
		var cfg: Dictionary = Negotiate.negotiation_policy(ctx)
		if not Result.is_ok(cfg): return cfg
		var negotiated: Dictionary = Negotiate.negotiate({"contract": c, "issuerRep": s.factions[c.issuer].rep, "advanceMax": template.advanceMax, "annoyanceMax": template.get("annoyanceMax", cfg.value.annoyanceMax), "policy": cfg.value}, cmd.ask, s.rng)
		if not Result.is_ok(negotiated): return negotiated
		var result: Dictionary = negotiated.value
		s.contracts[c.id] = result.state.contract; s.factions[c.issuer]["rep"] = result.state.issuerRep; s["rng"] = result.rng
		var emitted: Dictionary = ctx.emit.call("ContractCancelled" if result.withdrawn else "ContractNegotiated", {"contract": c.id, "success": 1 if result.success else 0, "annoyance": result.state.contract.annoyance})
		if not Result.is_ok(emitted): return emitted
		return {"ok": true}
	c["status"] = "active"
	var emitted: Dictionary = ctx.emit.call("ContractAccepted", {"contract": c.id})
	if not Result.is_ok(emitted): return emitted
	if not c.paidAdvance and c.terms.advance > 0:
		var posted: Dictionary = Ledger.post(s, ctx, {"account": "cash", "delta": c.terms.advance, "reason": "contract-advance", "ref": Events.event_ref(emitted.value)})
		if not Result.is_ok(posted): return posted
	c["paidAdvance"] = true
	return {"ok": true}

static func cmd_drop(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var c: Variant = s.contracts.get(cmd.contract)
	if c == null or c.get("settled", false) or not ["active", "stage"].has(c.status): return {"ok": false, "error": "not-active"}
	var found: Dictionary = ctx.world.require_def("contract", c.template)
	if not Result.is_ok(found): return found
	var template: Dictionary = found.value
	if template.kind == "join":
		var dropped: Dictionary = load("res://game/ops/war/merc.gd").drop_join(s, ctx, c)
		return {"ok": true} if Result.is_ok(dropped) else dropped
	c["status"] = "cancelled"; c["settled"] = true
	var emitted: Dictionary = ctx.emit.call("ContractCancelled", {"contract": c.id})
	if not Result.is_ok(emitted): return emitted
	var ref: String = Events.event_ref(emitted.value)
	if c.paidAdvance and c.terms.advance > 0:
		var recover: float = min(c.terms.advance, max(0, s.ledger.balances.cash))
		if recover > 0:
			var posted: Dictionary = Ledger.post(s, ctx, {"account": "cash", "delta": -recover, "reason": "advance-recovery", "ref": ref})
			if not Result.is_ok(posted): return posted
		var debt: float = c.terms.advance - recover
		if debt > 0:
			var posted: Dictionary = Ledger.post(s, ctx, {"account": "debt", "delta": debt, "reason": "advance-recovery", "ref": ref})
			if not Result.is_ok(posted): return posted
	var scope: Dictionary = {"contract": c.id, "faction": c.issuer, "node": c.target.place}
	if c.target.has("rift"): scope["rift"] = c.target.rift
	var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effects(s, ctx, template.onCancel, scope)
	return {"ok": true} if Result.is_ok(applied) else applied

static func contracts_daily7(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var ids: Array = s.contracts.keys(); ids.sort()
	for id: String in ids:
		var c: Dictionary = s.contracts[id]
		if s.clock.day <= c.deadlineDay or c.get("settled", false): continue
		if c.status == "offered":
			c["status"] = "expired"; c["settled"] = true
			var emitted: Dictionary = ctx.emit.call("ContractExpired", {"contract": id})
			if not Result.is_ok(emitted): return emitted
		elif ["active", "stage"].has(c.status):
			var settled: Dictionary = Tally.settle_contract(s, ctx, id, "failed")
			if not Result.is_ok(settled): return settled
	if s.clock.dom == 1 and s.clock.day > 0 and s.get("contractsRepMonth") != s.clock.month:
		ids = s.factions.keys(); ids.sort()
		for id: String in ids: s.factions[id]["rep"] -= sign(s.factions[id].rep)
		s["contractsRepMonth"] = s.clock.month
	return Result.success(null)
