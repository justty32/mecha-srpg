extends RefCounted

const Undefined = preload("res://game/core/undefined.gd")


static func apparent_age(definition: Dictionary, state: Dictionary, day: float, growth: Dictionary) -> Variant:
	var age: Variant = definition.get("age", Undefined.value())
	if Undefined.is_undefined(age) or definition.get("kind") == "soul":
		return null
	var real_age := float(age) + floorf(day / float(growth.daysPerYear))
	var active_years := _number_or_zero(definition.get("activeYears"))
	var drive_years := _number_or_zero(state.get("driveHours")) / float(growth.driveHoursPerYear)
	var apparent := real_age - (active_years + drive_years) * (1.0 - float(growth.agingRate))
	# JavaScript 的半數朝正無限大，負的近零值保留負零。
	var whole := floorf(apparent)
	if apparent < 0.0 and apparent >= -0.5:
		return -absf(ceilf(apparent))
	return whole + 1.0 if apparent - whole >= 0.5 else whole


static func _number_or_zero(value: Variant) -> float:
	return 0.0 if value == null or Undefined.is_undefined(value) else float(value)
