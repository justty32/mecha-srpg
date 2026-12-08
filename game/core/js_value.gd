extends RefCounted

const Undefined = preload("res://game/core/undefined.gd")


# 純資料值的 JS SameValueZero；容器比較身份，不比較內容。
static func same_value_zero(a: Variant, b: Variant) -> bool:
	if Undefined.is_undefined(a) or Undefined.is_undefined(b):
		return Undefined.is_undefined(a) and Undefined.is_undefined(b)
	if (a is int or a is float) and (b is int or b is float):
		return _number_equal(a, b)
	if typeof(a) != typeof(b):
		return false
	if a == null or a is bool or a is String:
		return a == b
	if a is Array or a is Dictionary or a is Object:
		return is_same(a, b)
	return false


static func includes(values: Array, value: Variant) -> bool:
	for candidate: Variant in values:
		if same_value_zero(candidate, value):
			return true
	return false


static func _number_equal(a: Variant, b: Variant) -> bool:
	if a is int and b is int:
		return a == b
	if a is float and b is float:
		return (is_nan(a) and is_nan(b)) or a == b
	var integer: int = a if a is int else b
	var floating: float = b if a is int else a
	# float(INT64_MAX) 是 2^63，不能在轉 int 前只比較 <= INT64_MAX。
	if not is_finite(floating) or floating < -9223372036854775808.0 or floating >= 9223372036854775808.0:
		return false
	return float(integer) == floating and int(floating) == integer
