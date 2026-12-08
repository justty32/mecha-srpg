extends RefCounted

const Result = preload("res://game/core/result.gd")
const Shared = preload("res://game/ops/crew/shared.gd")
const Debt = preload("res://game/ops/crew/debt.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Places = preload("res://game/ops/world/places.gd")

static func ledger_daily6(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var ids: Array = s.roster.employment.keys(); ids.sort()
	var days: Dictionary = Shared.month_days(s, ctx)
	if not Result.is_ok(days): return days
	var cfg: Dictionary = Shared.rules(ctx)
	if not Result.is_ok(cfg): return cfg
	var due: float = 0
	for id: String in ids: due += float(s.roster.employment[id].wage) / days.value
	var paid: float = min(due, max(0, s.ledger.balances.cash))
	var ratio: float = paid / due if due > 0 else 1
	var spent: Dictionary = Shared.expense(s, ctx, "cash", paid, "WagePaid", {"amount": paid})
	if not Result.is_ok(spent): return spent
	for id: String in ids:
		var e: Dictionary = s.roster.employment[id]
		var owed: float = float(e.wage) / days.value * (1 - ratio)
		if owed > 0:
			e["owed"] += owed; Shared.mood(s, id, -1)
			var emitted: Dictionary = ctx.emit.call("WageOwed", {"person": id, "amount": owed})
			if not Result.is_ok(emitted): return emitted
		elif e.wage > 0: Shared.mood(s, id, 1)
	var rt: Variant = Shared.peek_crew(s)
	var at: Dictionary = Loc.place_at(s, ctx, s.ship.pos)
	if not Result.is_ok(at): return at
	var node: Variant = Places.place_def(s, ctx, at.value if at.value != null else "")
	var docked: Dictionary = load("res://game/ops/world/move.gd").is_docked(s, ctx)
	if not Result.is_ok(docked): return docked
	if docked.value and node != null and ["city", "port", "lunar-base"].has(node.kind):
		spent = Shared.expense(s, ctx, "cash", cfg.value.dockFee * (cfg.value.sanctionFeeMult if s.get("debtState", {}).get("arrears", 0) >= 3 else 1), "DockFee", {"node": node.id})
		if not Result.is_ok(spent): return spent
	if s.clock.dom == 1:
		ids = rt.rentals.keys() if rt != null else []; ids.sort()
		for id: String in ids:
			spent = Shared.expense(s, ctx, "cash", rt.rentals[id], "SoulRent", {"person": id})
			if not Result.is_ok(spent): return spent
		if s.clock.phase == "spring": return Debt.debt_month(s, ctx)
	return Result.success(null)

static func cmd_pay(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var e: Variant = s.roster.employment.get(cmd.account)
	var owed: Variant = s.ledger.balances.debt if cmd.account == "debt" else (e.owed if e != null else null)
	if owed == null: return Shared.fail("unknown-account")
	if not Shared.is_finite_number(cmd.get("amount")) or cmd.amount <= 0 or cmd.amount > owed: return Shared.fail("invalid-amount")
	if s.ledger.balances.cash < cmd.amount: return Shared.fail("insufficient-cash")
	if cmd.account == "debt": return Debt.cmd_pay_debt(s, ctx, cmd)
	var spent: Dictionary = Shared.expense(s, ctx, "cash", cmd.amount, "WagePaid", {"person": cmd.account, "amount": cmd.amount})
	if not Result.is_ok(spent): return spent
	e["owed"] -= cmd.amount; Shared.mood(s, cmd.account, 1)
	return Shared.ok()
