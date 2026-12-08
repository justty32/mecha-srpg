extends RefCounted

const Result = preload("res://game/core/result.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Events = preload("res://game/ops/state/events.gd")

static func ok() -> Dictionary: return {"ok": true}
static func fail(error: String) -> Dictionary: return {"ok": false, "error": error}
static func compare_id(a: String, b: String) -> int: return -1 if a < b else (1 if a > b else 0)
static func is_finite_number(value: Variant) -> bool: return (value is int or value is float) and is_finite(float(value))
static func peek_crew(s: Dictionary) -> Variant: return s.get("crew")
static func crew(s: Dictionary) -> Dictionary:
	if not s.has("crew"):
		s["crew"] = {"candidates": {}, "recruitDays": {}, "cultures": {}, "companions": {}, "accompanied": {}, "bonds": {}, "molting": {}, "rentals": {}, "growth": {}, "perkPoints": {}}
	return s.crew

static func rules(ctx: Dictionary) -> Dictionary:
	var found: Dictionary = ctx.world.require_def("service", "service/crew")
	if not Result.is_ok(found): return found
	return Result.success(found.value.crew)

static func month_days(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var found: Dictionary = ctx.world.require_def("calendar", s.calendar)
	if not Result.is_ok(found): return found
	return Result.success(found.value.daysPerMonth)

static func mood(s: Dictionary, id: String, delta: float) -> void:
	var e: Variant = s.roster.employment.get(id)
	if e != null: e["mood"] = clamp(e.mood + delta, -3, 3)

static func expense(s: Dictionary, ctx: Dictionary, account: String, amount: float, reason: String, payload: Dictionary = {}) -> Dictionary:
	if amount == 0 or is_nan(amount): return Result.success(null)
	var emitted: Dictionary = ctx.emit.call(reason, payload)
	if not Result.is_ok(emitted): return emitted
	var posted: Dictionary = Ledger.post(s, ctx, {"account": account, "delta": -amount, "reason": reason, "ref": Events.event_ref(emitted.value)})
	if not Result.is_ok(posted): return posted
	return Result.success(null)

static func detach(s: Dictionary, id: String) -> void:
	var keys: Array = s.mechs.keys(); keys.sort()
	for key: String in keys:
		var seats: Array = s.mechs[key].seats.keys(); seats.sort()
		for seat: String in seats:
			if s.mechs[key].seats[seat] == id: s.mechs[key].seats[seat] = null
	if s.roster.persons.has(id): s.roster.persons[id].erase("seat")
	if s.roster.employment.has(id): s.roster.employment[id].erase("seat")

static func employment(s: Dictionary, wage: float, role: String = "pilot") -> Dictionary:
	return {"since": s.clock.day, "wage": wage, "role": role, "owed": 0, "mood": 0}
