extends RefCounted
const Ids = preload("res://game/ops/state/ids.gd")
const Events = preload("res://game/ops/state/events.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Clock = preload("res://game/ops/state/clock.gd")
const Omens = preload("res://game/ops/state/omens.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")

static func run(t: RefCounted) -> bool:
	var cal := {"daysPerMonth": 28, "spring": [1, 15], "neap": [8, 22], "epochMonth": 39, "monthsPerYear": 13}
	for day in 56:
		var c := Clock.clock(day, cal)
		t.ok(c.ok, "clock accepts day %s" % day)
		t.eq(c.value.dom, day % 28 + 1, "clock dom")
		t.eq(c.value.phase, "spring" if day % 28 + 1 in [1, 15] else "neap" if day % 28 + 1 in [8, 22] else "ordinary", "clock phase")
	t.eq(Clock.clock(0, cal).value.year, 4, "epoch year")
	t.eq(Compare.first_difference(Clock.clock(11, {"daysPerMonth": 10, "spring": [2], "neap": [5]}).value, {"day": 11, "month": 1, "dom": 2, "phase": "spring", "stage": "spring", "tide": 2, "year": 1}), "", "changed calendar period")
	t.eq(Clock.clock(0, {"daysPerMonth": 28, "spring": [1, 15], "neap": [7, 21], "epochMonth": 247, "monthsPerYear": 13}).value.year, 20, "eclipse epoch year20")
	t.eq(Clock.clock(13 * 28, {"daysPerMonth": 28, "spring": [1, 15], "neap": [7, 21], "epochMonth": 247, "monthsPerYear": 13}).value.year, 21, "eclipse next year")
	t.eq(Clock.clock(-1, cal).ok, false, "invalid day")
	t.eq(Clock.clock(1.5, cal).ok, false, "fraction day")
	t.eq(Clock.clock(1, {"daysPerMonth": 0}).ok, false, "invalid cycle")
	t.eq(Omens.stage(12, cal), "rising", "rising three days")
	t.eq(Omens.stage(18, cal), "ebb", "ebb three days")
	t.eq(Omens.stage(19, cal), "neap", "neap")
	t.eq(Omens.stage(22, cal), "slack", "slack")
	var defs := [{"id": "base:omen/a", "layer": "moon", "at": [{"month": 0, "dom": 1}], "tideDelta": 4}, {"id": "base:omen/b", "layer": "moon", "cycle": {"periodMonths": 7.5, "offsetDays": 1092, "durationDays": 1}, "setTide": 1}, {"id": "base:omen/c", "layer": "sky", "emerge": {"requires": ["base:omen/a", "base:omen/b"], "layer": "moon", "min": 2}, "setTide": 4}]
	t.eq(Omens.omens(0, cal, defs), ["base:omen/a", "base:omen/b", "base:omen/c"], "scheduled cycle emergence sorted")
	t.eq(Omens.tide(0, cal, defs), 4, "max set wins")
	t.eq(Omens.tide(0, cal, [defs[0]]), 3, "delta cap")
	t.eq(Omens.cycle_period_days(defs[1], cal), 210, "half month period")
	var flags := {"omen:old": 1, "other": 2}; Omens.sync_omen_flags(flags, ["base:omen/a"])
	t.eq(flags, {"omen:a": 1, "other": 2}, "flags synchronization")
	var s := {"clock": {"day": 0}, "log": [], "ledger": {"entries": [], "balances": {"cash": 0, "debt": 0}}, "idCounter": 0}
	var ctx := {"emit": func(type: String, payload: Dictionary = {}) -> Dictionary: return Events.emit(s, type, payload)}
	t.eq(Ids.next_id(s, "person").value, "person-1", "person id")
	t.eq(Ids.next_id(s, "mech").value, "mech-2", "shared counter")
	t.eq(Ids.next_id(s, "Bad").ok, false, "invalid id prefix")
	t.eq(s.idCounter, 2, "rejected id unchanged")
	var restored := {"idCounter": s.idCounter}
	t.eq(Ids.next_id(s, "person").value, Ids.next_id(restored, "person").value, "restored counter resumes deterministically")
	var source := Events.emit(s, "Source")
	var ref := Events.event_ref(source.value)
	t.eq(Ledger.post(s, ctx, {"account": "cash", "delta": 100, "reason": "opening", "ref": ref}).value, true, "source post")
	t.eq(Ledger.post(s, ctx, {"account": "stock:fuel", "delta": -1, "reason": "bad", "ref": ref}).value, false, "negative stock rejected")
	t.eq(s.ledger.entries.size(), 1, "rejected stock no entry")
	t.eq(s.log.size(), 2, "rejected stock no event")
	t.eq(Ledger.post(s, ctx, {"account": "cash", "delta": 1, "reason": "bad", "ref": "event-999"}).ok, false, "source ref required")
	t.eq(Ledger.post(s, ctx, {"account": "cash", "delta": -2, "reason": "buy", "counter": "stock:part"}).value, true, "counter debit")
	t.eq(Ledger.post(s, ctx, {"account": "stock:part", "delta": 1, "reason": "buy", "counter": "cash"}).value, true, "counter credit")
	t.eq(Ledger.check_ledger(s), [], "ledger invariant")
	s.ledger.balances.cash += 1
	t.ok(not Ledger.check_ledger(s).is_empty(), "tampered balance detected")
	t.eq(Events.emit(s, "Bad", {"x": true}).ok, false, "payload bool rejected")
	t.eq(Events.emit(s, "Cell", {"cell": {"x": 1.0, "y": 2.0}}).ok, true, "cell event")
	t.eq(Events.event_ref({"seq": 1.0}), "event-1", "JS integer string")
	var cell := {"x": 1, "y": 2}
	var aliased := Events.emit(s, "Alias", {"cell": cell, "loc": {"map": "m", "region": "r", "cell": cell}})
	t.ok(aliased.ok, "event structured clone alias accepted")
	if not aliased.ok: return false
	t.ok(is_same(aliased.value.payload.cell, aliased.value.payload.loc.cell), "event cloned payload preserves alias")
	t.eq(is_same(aliased.value.payload.cell, cell), false, "event payload clone isolated")
	aliased.value.payload.cell["x"] = 9
	t.eq(aliased.value.payload.loc.cell.x, 9, "event alias mutation synchronizes")
	t.eq(cell.x, 1, "event clone mutation isolates input")
	var count: int = s.log.size()
	t.eq(Events.emit(s, "BadClone", {"loc": {"map": "m", "region": "r", "cell": cell, "unsupported": func() -> void: pass}}).ok, false, "event unsupported nested clone fails")
	t.eq(s.log.size(), count, "failed event clone appends nothing")
	var observed: Array = []
	var failing_ctx := {"emit": func(_type: String, _payload: Dictionary) -> Dictionary:
		observed.append(s.ledger.entries.size()); observed.append(s.ledger.balances.cash)
		return {"ok": false, "error": "emit-probe"}}
	var entries: int = s.ledger.entries.size(); var balance: float = s.ledger.balances.cash
	t.eq(Ledger.post(s, failing_ctx, {"account": "cash", "delta": 3, "reason": "order", "counter": "debt"}).error, "emit-probe", "post propagates emit error")
	t.eq(observed, [entries + 1, balance + 3], "post mutates ledger before source emit")
	return true
