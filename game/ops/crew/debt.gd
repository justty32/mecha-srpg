extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")

const Result = preload("res://game/core/result.gd")
const Shared = preload("res://game/ops/crew/shared.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Events = preload("res://game/ops/state/events.gd")
const SELENE: String = "faction-ops/selene-whitegloves"

static func _state(s: Dictionary) -> Dictionary:
	if not s.has("debtState"): s["debtState"] = {"arrears": 0, "due": 0, "paid": 0, "seized": []}
	return s.debtState

static func _cleared(s: Dictionary, ctx: Dictionary) -> Dictionary:
	if s.ledger.balances.debt > 0: return Result.success(null)
	var debt: Dictionary = _state(s)
	if debt.has("credit"): return Result.success(null)
	var cfg: Dictionary = Shared.rules(ctx)
	if not Result.is_ok(cfg): return cfg
	debt["credit"] = {"limit": cfg.value.creditLimit}
	var emitted: Dictionary = ctx.emit.call("DebtCleared", {"limit": debt.credit.limit})
	return Result.success(null) if Result.is_ok(emitted) else emitted

static func _payment(s: Dictionary, ctx: Dictionary, amount: float, reason: String) -> Dictionary:
	var posted: Dictionary = Ledger.post(s, ctx, {"account": "cash", "delta": -amount, "counter": "debt", "reason": reason})
	if not Result.is_ok(posted): return posted
	posted = Ledger.post(s, ctx, {"account": "debt", "delta": -amount, "counter": "cash", "reason": reason})
	if not Result.is_ok(posted): return posted
	var debt: Dictionary = _state(s)
	var before: float = debt.paid
	debt["paid"] += min(amount, max(0, debt.due - debt.paid))
	if debt.arrears > 0 and before < debt.due and debt.paid >= debt.due:
		debt["arrears"] -= 1
		var emitted: Dictionary = ctx.emit.call("DebtCured", {"arrears": debt.arrears})
		if not Result.is_ok(emitted): return emitted
		if debt.arrears < 3:
			emitted = ctx.emit.call("SeleneEmbargo", {"active": 0})
			if not Result.is_ok(emitted): return emitted
	return _cleared(s, ctx)

static func _market_value(s: Dictionary, ctx: Dictionary, mech_id: String) -> Dictionary:
	var frame: Dictionary = ctx.db.require_def("frame", s.mechs[mech_id].frame)
	if not Result.is_ok(frame): return frame
	var grades: Array = ["D", "C", "B", "A", "S", "SS", "SSS"]
	var value: float = 0
	for market: Dictionary in ctx.world.all("market"):
		for list: Dictionary in market.lists:
			if list.kind != "frame": continue
			for item: Dictionary in list.items:
				var def: Variant = ctx.db.get_def("frame", item.def)
				if def != null and def.id == frame.value.id: value = max(value, item.get("basePrice", 0))
			for item: Dictionary in list.get("filters", []):
				if grades.find(frame.value.grade) <= grades.find(item.filter.tierMax): value = max(value, item.get("basePrice", 0))
	return Result.success(value)

static func _seize(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var reserved: Array = []
	for u: Dictionary in s.get("pendingBattle", {}).get("units", []): reserved.append(u.mech)
	for e: Dictionary in s.get("pendingBattle", {}).get("injected", []):
		if e.target == "mech": reserved.append(e.id)
	for c: Dictionary in s.contracts.values(): reserved.append_array(c.get("loans", []))
	reserved.append_array(s.restraint.slots.filter(func(id: Variant) -> bool: return id != null))
	reserved.append_array(s.restraint.beasts.keys())
	for c: Dictionary in s.restraint.carcasses: reserved.append(c.id)
	var choices: Array = []
	for id: String in s.inventory.mechs:
		if not s.mechs.has(id) or reserved.has(id): continue
		var value: Dictionary = _market_value(s, ctx, id)
		if not Result.is_ok(value): return value
		choices.append({"id": id, "value": value.value})
	Collation.stable_sort(choices, _collation_8)
	if choices.is_empty(): return Result.success(null)
	var choice: Dictionary = choices[0]
	var mech: Dictionary = s.mechs[choice.id]
	for person: Variant in mech.seats.values():
		if person != null and person != "": Shared.detach(s, person)
	var cfg: Dictionary = Shared.rules(ctx)
	if not Result.is_ok(cfg): return cfg
	var credit: float = min(s.ledger.balances.debt, choice.value * cfg.value.seizeCreditRatio)
	var emitted: Dictionary = ctx.emit.call("MechSeized", {"mech": choice.id, "value": choice.value, "credit": credit})
	if not Result.is_ok(emitted): return emitted
	if credit != 0:
		var posted: Dictionary = Ledger.post(s, ctx, {"account": "debt", "delta": -credit, "reason": "debt-seizure", "ref": Events.event_ref(emitted.value)})
		if not Result.is_ok(posted): return posted
	s.inventory["mechs"] = s.inventory.mechs.filter(func(id: String) -> bool: return id != choice.id)
	s.hangar["bays"] = s.hangar.bays.map(func(id: Variant) -> Variant: return null if id == choice.id else id)
	s.hangar["dormant"] = s.hangar.dormant.filter(func(id: String) -> bool: return id != choice.id)
	for room: Dictionary in s.ship.rooms.values(): room["items"] = room.items.filter(func(id: String) -> bool: return id != choice.id)
	s["jobs"] = s.jobs.filter(func(job: Dictionary) -> bool: return job.target != choice.id)
	s.roster.names.erase(choice.id); s.mechs.erase(choice.id); _state(s).seized.append(choice.id)
	return _cleared(s, ctx)

static func debt_month(s: Dictionary, ctx: Dictionary) -> Dictionary:
	for e: Dictionary in s.log:
		if e.type == "CampaignEnd" and e.payload.get("reason") == "ship-seized": return Result.success(null)
	var debt: Dictionary = _state(s)
	var cfg: Dictionary = Shared.rules(ctx)
	if not Result.is_ok(cfg): return cfg
	if debt.due > 0 and debt.paid < debt.due:
		debt["arrears"] += 1
		var def: Dictionary = ctx.world.require_def("faction-ops", SELENE)
		if not Result.is_ok(def): return def
		var faction: Variant = s.factions.get(def.value.id)
		if faction != null: faction["rep"] = max(-100, faction.rep - cfg.value.arrearsRepPenalty)
		var emitted: Dictionary = ctx.emit.call("DebtArrears", {"arrears": debt.arrears, "due": debt.due, "paid": debt.paid})
		if not Result.is_ok(emitted): return emitted
		var event_ids: Dictionary = {1: ["DebtDemand", "event/debt-demand"], 2: ["DebtCollection", "event/debt-collection"], 4: ["DebtUltimatum", "event/debt-ultimatum"]}
		if event_ids.has(debt.arrears):
			var entry: Array = event_ids[debt.arrears]
			emitted = ctx.emit.call(entry[0], {"arrears": debt.arrears})
			if not Result.is_ok(emitted): return emitted
			def = ctx.world.require_def("event", entry[1])
			if not Result.is_ok(def): return def
			s.pendingEvents.append(def.value.id)
			if debt.arrears == 2:
				var seized: Dictionary = _seize(s, ctx)
				if not Result.is_ok(seized): return seized
		if debt.arrears == 3:
			emitted = ctx.emit.call("SeleneEmbargo", {"active": 1})
			if not Result.is_ok(emitted): return emitted
		if debt.arrears >= 5:
			var ended: bool = false
			for e: Dictionary in s.log:
				if e.type == "CampaignEnd": ended = true; break
			if not ended:
				emitted = ctx.emit.call("CampaignEnd", {"reason": "ship-seized"})
				if not Result.is_ok(emitted): return emitted
	elif debt.due > 0: debt["arrears"] = 0
	var principal: float = s.ledger.balances.debt
	if principal <= 0: debt["due"] = 0; debt["paid"] = 0; return _cleared(s, ctx)
	var interest: float = principal * (cfg.value.creditRate if debt.has("credit") else cfg.value.interestRate)
	var emitted: Dictionary = ctx.emit.call("InterestPosted", {"amount": interest})
	if not Result.is_ok(emitted): return emitted
	var posted: Dictionary = Ledger.post(s, ctx, {"account": "debt", "delta": interest, "reason": "interest", "ref": Events.event_ref(emitted.value)})
	if not Result.is_ok(posted): return posted
	debt["due"] = max(interest, principal / cfg.value.amortMonths); debt["paid"] = 0
	if s.ledger.balances.cash >= debt.due: return _payment(s, ctx, debt.due, "debt-installment")
	return Result.success(null)

static func cmd_pay_debt(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	if not Shared.is_finite_number(cmd.get("amount")) or cmd.amount <= 0 or cmd.amount > s.ledger.balances.debt: return Shared.fail("invalid-amount")
	if s.ledger.balances.cash < cmd.amount: return Shared.fail("insufficient-cash")
	var paid: Dictionary = _payment(s, ctx, cmd.amount, "debt-payment")
	return Shared.ok() if Result.is_ok(paid) else paid

static func cmd_borrow(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var credit: Variant = s.get("debtState", {}).get("credit")
	if credit == null: return Shared.fail("credit-locked")
	if not Shared.is_finite_number(cmd.get("amount")) or cmd.amount <= 0: return Shared.fail("invalid-amount")
	if cmd.amount > credit.limit - s.ledger.balances.debt: return Shared.fail("credit-limit")
	var posted: Dictionary = Ledger.post(s, ctx, {"account": "cash", "delta": cmd.amount, "counter": "debt", "reason": "credit-borrow"})
	if not Result.is_ok(posted): return posted
	posted = Ledger.post(s, ctx, {"account": "debt", "delta": cmd.amount, "counter": "cash", "reason": "credit-borrow"})
	if not Result.is_ok(posted): return posted
	var emitted: Dictionary = ctx.emit.call("DebtBorrowed", {"amount": cmd.amount})
	return Shared.ok() if Result.is_ok(emitted) else emitted


static func _collation_8(a: Dictionary, b: Dictionary) -> bool:
	if a.value > b.value: return true
	if a.value < b.value: return false
	return Collation.default_compare(a.id, b.id) < 0
