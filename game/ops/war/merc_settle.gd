extends RefCounted

const Result = preload("res://game/core/result.gd")
const Merc = preload("res://game/ops/war/merc.gd")
const Forces = preload("res://game/ops/war/forces.gd")
const Cond = preload("res://game/ops/content/cond.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Events = preload("res://game/ops/state/events.gd")

static func join_pay(s: Dictionary, ctx: Dictionary, c: Dictionary, op: Dictionary, dropped: bool = false) -> Dictionary:
	var terms: Dictionary = Merc.join_terms(ctx, c)
	if not Result.is_ok(terms): return terms
	var m: Dictionary = c.merc
	var cfg: Dictionary = Merc.merc_rules(ctx, c)
	if not Result.is_ok(cfg): return cfg
	var remaining: float = Forces.strength(op.force, Forces.model_power(ctx)) if c.get("side") == "target" else op.enemyStr
	var abstract_heads: float = max(0, m.initialEnemy - remaining - m.enemyPower) / cfg.value.headPower
	var total_heads: float = c.heads.size() + abstract_heads
	var contribution: float = min(1, m.playerHeads / total_heads) if total_heads > 0 else 0
	var share: float = 0
	if not dropped:
		var evaluated: Dictionary = Cond.eval_ops_num(s, ctx, terms.value.share)
		if not Result.is_ok(evaluated): return evaluated
		share = max(0, evaluated.value - c.get("violations", 0) * cfg.value.violationShare)
	var base: Dictionary = Cond.eval_ops_num(s, ctx, terms.value.base)
	if not Result.is_ok(base): return base
	return Result.success({"pay": base.value + share * c.terms.total * contribution - m.attachedLoss, "contribution": contribution})

static func settle_join(s: Dictionary, ctx: Dictionary, c: Dictionary, op: Dictionary, dropped: bool) -> Dictionary:
	if c.get("settled", false): return Result.success(null)
	var payment: Dictionary = join_pay(s, ctx, c, op, dropped)
	if not Result.is_ok(payment): return payment
	var event: Variant = null
	for i: int in range(s.log.size() - 1, -1, -1):
		var e: Dictionary = s.log[i]
		if e.type == "OperationResolved" and e.payload.get("operation") == op.id: event = e; break
	if event == null:
		var emitted: Dictionary = ctx.emit.call("AllySupplied", {"contract": c.id, "operation": op.id, "reason": "departure" if dropped else "settlement"})
		if not Result.is_ok(emitted): return emitted
		event = emitted.value
	var ref: String = Events.event_ref(event)
	var posted: Dictionary = Ledger.post(s, ctx, {"account": "cash", "delta": payment.value.pay, "reason": "join-pay", "ref": ref})
	if not Result.is_ok(posted): return posted
	var loss: Dictionary = load("res://game/ops/war/merc_supply.gd").return_loans(s, ctx, c, ref)
	if not Result.is_ok(loss): return loss
	c["settled"] = true
	var won: bool = op.phase != "done" if c.get("side") == "target" else op.phase == "done"
	c["status"] = "cancelled" if dropped else ("done" if won else "failed")
	var cfg: Dictionary = Merc.merc_rules(ctx, c)
	if not Result.is_ok(cfg): return cfg
	var reputation: float = -5 if dropped else ((cfg.value.winRep[0] + floor((cfg.value.winRep[1] - cfg.value.winRep[0]) * payment.value.contribution + 0.5) if won else 2) if c.merc.battles > 0 else 0)
	var changed: Dictionary = Merc.rep(s, ctx, c.issuer, reputation, "join-settle")
	if not Result.is_ok(changed): return changed
	if s.get("pendingBattle", {}).get("contract") == c.id: s.erase("pendingBattle")
	var emitted: Dictionary = ctx.emit.call("JoinSettled", {"contract": c.id, "operation": op.id, "pay": payment.value.pay - loss.value, "contribution": payment.value.contribution, "status": c.status})
	return Result.success(null) if Result.is_ok(emitted) else emitted

static func drop_join(s: Dictionary, ctx: Dictionary, c: Dictionary) -> Dictionary:
	c.merc["droppedDay"] = s.clock.day
	var settled: Dictionary = settle_join(s, ctx, c, Merc.join_operation(s, c), true)
	if not Result.is_ok(settled): return settled
	var emitted: Dictionary = ctx.emit.call("ContractCancelled", {"contract": c.id, "kind": "join"})
	return Result.success(null) if Result.is_ok(emitted) else emitted

static func on_operation_end(s: Dictionary, ctx: Dictionary, op: Dictionary) -> Dictionary:
	for slot: Dictionary in op.mercSlots:
		var c: Variant = s.contracts.get(slot.contract)
		if c == null: continue
		if c.status == "active":
			var settled: Dictionary = settle_join(s, ctx, c, op, false)
			if not Result.is_ok(settled): return settled
		elif c.status == "offered":
			c["status"] = "expired"
			var emitted: Dictionary = ctx.emit.call("ContractExpired", {"contract": c.id})
			if not Result.is_ok(emitted): return emitted
	return Result.success(null)
