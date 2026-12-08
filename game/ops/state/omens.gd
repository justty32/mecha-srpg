extends RefCounted
const JsValue = preload("res://game/core/js_value.gd")
const GREAT_TIDE := 3

static func epoch_day(day: int, cal: Dictionary) -> int:
	return day + int(cal.get("epochMonth", 0)) * int(cal.daysPerMonth)

static func eclipse_year(day: int, cal: Dictionary) -> int:
	return int(floor(floor(float(epoch_day(day, cal)) / cal.daysPerMonth) / cal.get("monthsPerYear", 13))) + 1

static func stage(dom: int, cal: Dictionary) -> String:
	if JsValue.includes(cal.spring, dom):
		return "spring"
	if JsValue.includes(cal.neap, dom):
		return "slack"
	var window: int = cal.get("stageWindow", 3)
	var n: int = cal.daysPerMonth
	if cal.spring.is_empty():
		return "neap"
	var to_next: int = n
	var since: int = n
	for v in cal.spring:
		var a: int = posmod(int(v) - dom, n)
		var b: int = posmod(dom - int(v), n)
		to_next = mini(to_next, a if a != 0 else n)
		since = mini(since, b if b != 0 else n)
	if to_next <= window:
		return "rising"
	if since <= window:
		return "ebb"
	return "neap"

static func cycle_period_days(def: Dictionary, cal: Dictionary) -> int:
	return int(floor(float(def.cycle.periodMonths) * cal.daysPerMonth + 0.5))

static func _window_active(def: Dictionary, day: int, cal: Dictionary) -> bool:
	if def.get("cycle"):
		var period := cycle_period_days(def, cal)
		if period > 0 and posmod(epoch_day(day, cal) - int(def.cycle.offsetDays), period) < def.cycle.durationDays:
			return true
	var month: int = int(floor(float(day) / cal.daysPerMonth))
	var dom: int = posmod(day, int(cal.daysPerMonth)) + 1
	for a in def.get("at", []):
		if a.month == month and a.dom == dom:
			return true
	return false

static func omens(day: int, cal: Dictionary, defs: Array) -> Array:
	var active: Array = []
	for d in defs:
		if _window_active(d, day, cal) and d.id not in active:
			active.append(d.id)
	if stage(posmod(day, int(cal.daysPerMonth)) + 1, cal) == "spring":
		for d in defs:
			if not d.get("emerge") or d.id in active:
				continue
			var e: Dictionary = d.emerge
			var count := 0
			for other in defs:
				if other.get("layer") == e.layer and other.id in active:
					count += 1
			if e.requires.all(func(id: String) -> bool: return id in active) and count >= e.min:
				active.append(d.id)
	active.sort()
	return active

static func tide(day: int, cal: Dictionary, defs: Array, active: Variant = null) -> int:
	if active == null:
		active = omens(day, cal, defs)
	var st := stage(posmod(day, int(cal.daysPerMonth)) + 1, cal)
	if st != "spring":
		return 0 if st == "slack" else 1
	var sets: Array = []
	var delta: int = 0
	for d in defs:
		if d.id in active:
			if d.has("setTide"):
				sets.append(d.setTide)
			delta += int(d.get("tideDelta", 0))
	var value: int = int(sets.max()) if not sets.is_empty() else mini(3, 2 + delta)
	return clampi(value, 0, 4)

static func omen_flag(id: String) -> String:
	var name := id.get_slice(":", 1) if ":" in id else id
	return "omen:" + name.trim_prefix("omen/")

static func sync_omen_flags(flags: Dictionary, active: Array) -> void:
	var on: Array = active.map(func(id: String) -> String: return omen_flag(id))
	for key in flags.keys():
		if key.begins_with("omen:") and key not in on:
			flags.erase(key)
	on.sort()
	for key in on:
		flags[key] = 1
