extends RefCounted
static func _numbers_equal(a: Variant, b: Variant) -> bool:
	if a is int and b is int: return a == b
	if a is float and b is float:
		if a == 0 and b == 0: return _negative_zero(a) == _negative_zero(b)
		return a == b or (is_nan(a) and is_nan(b))
	var integer: int = a if a is int else b
	var fractional: float = b if a is int else a
	if integer == 0 and fractional == 0 and _negative_zero(fractional): return false
	if not is_finite(fractional) or fractional < -9223372036854775808.0 or fractional >= 9223372036854775808.0: return false
	return float(integer) == fractional and int(fractional) == integer

static func _negative_zero(value: float) -> bool:
	var bytes: PackedByteArray = PackedByteArray(); bytes.resize(8); bytes.encode_double(0, value)
	return value == 0 and bytes.decode_s64(0) < 0

static func _make_negative_zero() -> float:
	var bytes: PackedByteArray = PackedByteArray(); bytes.resize(8)
	bytes.encode_u32(0, 0); bytes.encode_u32(4, 0x80000000)
	return bytes.decode_double(0)

