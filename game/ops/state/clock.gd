extends RefCounted
const Result = preload("res://game/core/result.gd")
const Omens = preload("res://game/ops/state/omens.gd")
const NumberText = preload("res://game/core/number_text.gd")
const JsValue = preload("res://game/core/js_value.gd")

static func clock(day: Variant, cal: Dictionary, defs: Array = []) -> Dictionary:
	var result := sky_at(day, cal, defs)
	return Result.success(result.value.clock) if Result.is_ok(result) else result

static func sky_at(day: Variant, cal: Dictionary, defs: Array = []) -> Dictionary:
	if not _safe(day) or day < 0 or not _safe(cal.get("daysPerMonth")) or cal.daysPerMonth <= 0:
		return Result.failure("無效曆日或週期")
	var dom: int = int(day) % int(cal.daysPerMonth) + 1
	var active := Omens.omens(int(day), cal, defs)
	var phase := "spring" if JsValue.includes(cal.spring, dom) else "neap" if JsValue.includes(cal.neap, dom) else "ordinary"
	return Result.success({"omens": active, "clock": {"day": day, "month": floor(float(day) / cal.daysPerMonth), "dom": dom, "phase": phase, "stage": Omens.stage(dom, cal), "tide": Omens.tide(int(day), cal, defs, active), "year": Omens.eclipse_year(int(day), cal)}})

static func _safe(v: Variant) -> bool:
	return NumberText.is_safe_integer(v)
