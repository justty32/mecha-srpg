extends RefCounted

const Shared = preload("res://game/ops/crew/shared.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")

static func check(t: RefCounted, record: Dictionary, args: Array, before: Array, actual: Variant) -> bool:
	var name: String = record.test
	var method: String = record.name
	var s: Dictionary = args[0]
	var old: Dictionary = before[0]
	if method not in ["debtMonth", "cmdPayDebt", "cmdBorrow", "ledgerDaily6"]: return true
	var cfg: Dictionary = Shared.rules(args[1])
	if not cfg.ok: t.ok(false, "source debt config"); return true
	if name.contains("最低額") and method == "debtMonth":
		var principal: float = old.ledger.balances.debt
		var due: float = max(principal * cfg.value.interestRate, principal / cfg.value.amortMonths)
		t.eq(s.debtState.due, due, "source installment max interest or amortization")
		t.eq(s.debtState.paid, due, "source sufficient cash auto pays installment")
		t.eq(s.ledger.balances.debt, principal + principal * cfg.value.interestRate - due, "source auto payment principal")
		t.eq(s.ledger.balances.cash, 5000 - due, "source auto payment cash")
		t.eq(s.ledger.entries.filter(func(e: Dictionary) -> bool: return e.reason == "debt-installment").size(), 2, "source two installment entries")
	if name.contains("現金不足"):
		if method == "debtMonth":
			var principal: float = old.ledger.balances.debt
			t.eq(s.debtState.due, max(principal * cfg.value.interestRate, principal / cfg.value.amortMonths), "source lower principal lowers next due")
			if old.get("debtState", {}).get("due", 0) > 0 and old.debtState.paid < old.debtState.due:
				t.eq(s.debtState.arrears, 1, "source first arrears tier")
				var faction: Dictionary = args[1].world.require_def("faction-ops", "faction-ops/selene-whitegloves")
				if faction.ok: t.eq(s.factions[faction.value.id].rep, old.factions[faction.value.id].rep - 10, "source arrears reputation minus10")
				t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "DebtDemand"), "source debt demand event")
		if method == "cmdPayDebt" and actual.get("ok", false):
			t.eq(s.debtState.arrears, 0, "source full current obligation cures arrears")
			t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "DebtCured"), "source cured event")
	if name.contains("二級扣押") and method == "debtMonth":
		var events: Array = s.log.filter(func(e: Dictionary) -> bool: return e.type == "MechSeized")
		t.ok(not events.is_empty(), "source seizure event exists")
		if not events.is_empty():
			var e: Dictionary = events[-1]
			var interest: Array = s.ledger.entries.filter(func(entry: Dictionary) -> bool: return entry.reason == "interest")
			t.eq(s.debtState.arrears, 2, "source second arrears tier seizes")
			t.eq(old.ledger.balances.debt + interest[-1].delta - s.ledger.balances.debt, e.payload.credit, "source seized value offsets principal")
			t.eq(e.payload.credit, e.payload.value * cfg.value.seizeCreditRatio, "source seizure credit sixty percent")
			t.eq(s.inventory.mechs.has(e.payload.mech), false, "source seized mech removed from inventory")
			t.eq(s.mechs.has(e.payload.mech), false, "source seized mech removed from state")
			t.ok(s.debtState.seized.has(e.payload.mech), "source seizure recorded")
	if name.contains("避開待出戰") and method == "debtMonth":
		t.eq(s.debtState.seized, [old.inventory.mechs[2]], "source seizure skips reserved mechs")
		t.ok(s.mechs.has(old.inventory.mechs[0]) and s.mechs.has(old.inventory.mechs[1]), "source loan and pending mechs remain")
		t.eq(s.contracts.fixture.loans, old.contracts.fixture.loans, "source reserved contract loans unchanged")
		t.eq(s.pendingBattle.units, old.pendingBattle.units, "source pending formation unchanged")
	if name.contains("三級拒售"):
		if method == "ledgerDaily6":
			var dock: Array = s.ledger.entries.filter(func(e: Dictionary) -> bool: return e.reason == "DockFee")
			t.eq(dock[-1].delta, -cfg.value.dockFee * 2, "source embargo doubles dock fee")
		if method == "cmdPayDebt": t.eq(s.debtState.arrears, 2, "source paying due removes embargo tier")
		if method == "debtMonth":
			if old.debtState.arrears == 3:
				t.eq(s.debtState.arrears, 4, "source fourth arrears tier")
				t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "DebtUltimatum"), "source debt ultimatum")
			else: t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "CampaignEnd" and e.payload.get("reason") == "ship-seized"), "source fifth arrears ends campaign")
	if name.contains("還清開信貸"):
		if method == "cmdPayDebt":
			t.eq(s.debtState.credit.limit, cfg.value.creditLimit, "source cleared debt unlocks credit")
			t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "DebtCleared"), "source cleared event")
		if method == "cmdBorrow":
			if args[2].amount == 6000:
				t.eq(actual, {"ok": true}, "source credit borrows full limit")
				t.eq(s.ledger.balances.debt, 6000, "source borrowed debt6000")
			else:
				t.eq(actual, {"ok": false, "error": "credit-limit"}, "source credit cap rejects excess1")
				t.eq(s, old, "source denied credit preserves state")
	t.eq(s.ledger.balances, Ledger.fold_balances(s.ledger.entries), "source debt balances fold exactly")
	t.eq(Ledger.check_ledger(s), [], "source debt ledger validates")
	return true
