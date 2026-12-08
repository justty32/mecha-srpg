extends RefCounted
const Result = preload("res://game/core/result.gd")
const NumberText = preload("res://game/core/number_text.gd")

static func next_id(s: Dictionary, prefix: String) -> Dictionary:
	var regex := RegEx.new()
	regex.compile("^[a-z][a-z0-9-]*$")
	if regex.search(prefix) == null:
		return Result.failure("無效實體前綴：%s" % prefix)
	var n: Variant = s.get("idCounter")
	if not NumberText.is_safe_integer(n) or n < 0 or n == NumberText.MAX_SAFE_INTEGER:
		return Result.failure("idCounter 超界")
	s["idCounter"] = int(n) + 1
	return Result.success("%s-%s" % [prefix, s.idCounter])
