extends RefCounted

const Result = preload("res://game/core/result.gd")

const U32_SIZE: int = 1 << 32
const MASK32: int = U32_SIZE - 1
const MASK16: int = (1 << 16) - 1
const MULTIPLIER_LO: int = 0x4c957f2d
const MULTIPLIER_HI: int = 0x5851f42d
const SEED_LIMIT: int = 1 << 53


static func create_rng(seed: Variant, stream: Variant = 54, errors: Array = []) -> Dictionary:
	if not _whole_in_range(seed, 0, SEED_LIMIT) or not _whole_in_range(stream, 0, SEED_LIMIT):
		return Result.failure("seed 與 stream 必須是 0..2^53 的整數", errors)
	var increment := (int(stream) << 1) | 1
	var rng := {"state": "0000000000000000", "inc": _hex64(increment >> 32, increment & MASK32)}
	next_u32(rng)
	var lo := _read_limb(rng.state, 8) + (int(seed) & MASK32)
	var hi := _read_limb(rng.state, 0) + (int(seed) >> 32) + (lo >> 32)
	rng.state = _hex64(hi, lo & MASK32)
	next_u32(rng)
	return Result.success(rng)


static func next_u32(rng: Dictionary) -> int:
	var lo := _read_limb(rng.state, 8)
	var hi := _read_limb(rng.state, 0)
	# 分段乘法的中間值皆在正 int64 範圍內，最後只取低 64 位。
	var product := _multiply_u32(lo, MULTIPLIER_LO)
	var new_lo := product[0] + _read_limb(rng.inc, 8)
	var new_hi := product[1] + (new_lo >> 32) + _read_limb(rng.inc, 0)
	new_hi += _multiply_u32(hi, MULTIPLIER_LO)[0] + _multiply_u32(lo, MULTIPLIER_HI)[0]
	rng.state = _hex64(new_hi, new_lo & MASK32)

	var xor_lo := lo ^ ((lo >> 18) | ((hi << 14) & MASK32))
	var xor_hi := hi ^ (hi >> 18)
	var shifted := ((xor_lo >> 27) | (xor_hi << 5)) & MASK32
	var rotation := hi >> 27
	return ((shifted >> rotation) | (shifted << ((-rotation) & 31))) & MASK32


static func next_float(rng: Dictionary) -> float:
	return float(next_u32(rng)) / U32_SIZE


static func next_int(rng: Dictionary, n: Variant, errors: Array = []) -> Dictionary:
	if not _whole_in_range(n, 1, U32_SIZE):
		return Result.failure("n 必須是 1..2^32 的整數", errors)
	return Result.success(_draw_int(rng, int(n)))


static func roll_int(rng: Dictionary, lo: Variant, hi: Variant, errors: Array = []) -> Dictionary:
	var limit := SEED_LIMIT - 1
	if not _whole_in_range(lo, -limit, limit) or not _whole_in_range(hi, -limit, limit):
		return Result.failure("區間端點必須是安全整數", errors)
	var draw := next_int(rng, int(hi) - int(lo) + 1, errors)
	if not Result.is_ok(draw):
		return draw
	return Result.success(int(lo) + int(draw.value))


static func d100(rng: Dictionary) -> int:
	return _draw_int(rng, 100)


static func chance(rng: Dictionary, p: float) -> bool:
	return next_float(rng) < p


static func pick_weighted(rng: Dictionary, items: Array, weight: Variant, errors: Array = []) -> Dictionary:
	if not weight is Callable or not weight.is_valid():
		return Result.failure("weight 必須是有效的 Callable", errors)
	var weights: Array[float] = []
	var total := 0.0
	var invalid := false
	for item: Variant in items:
		var value: Variant = weight.call(item)
		if not (value is int or value is float) or not is_finite(float(value)) or value < 0:
			invalid = true
		else:
			weights.append(float(value))
			total += float(value)
	if invalid:
		return Result.failure("權重必須是非負有限數字", errors)
	if not is_finite(total) or total <= 0.0:
		return Result.failure("總權重必須是正有限數字", errors)
	var draw := next_float(rng) * total
	var cumulative := 0.0
	var last_positive := 0
	for index: int in range(weights.size()):
		var value := weights[index]
		if value > 0.0:
			last_positive = index
		cumulative += value
		if draw < cumulative:
			return Result.success(items[index])
	return Result.success(items[last_positive])


static func clone_rng(rng: Dictionary) -> Dictionary:
	return {"state": rng.state, "inc": rng.inc}


static func _draw_int(rng: Dictionary, bound: int) -> int:
	var threshold := U32_SIZE % bound
	var draw := next_u32(rng)
	while draw < threshold:
		draw = next_u32(rng)
	return draw % bound


static func _whole_in_range(value: Variant, lo: int, hi: int) -> bool:
	if value is int:
		return value >= lo and value <= hi
	return value is float and is_finite(value) and value >= lo and value <= hi and floorf(value) == value


static func _multiply_u32(a: int, b: int) -> Array[int]:
	var low := (a & MASK16) * (b & MASK16)
	var middle := (a >> 16) * (b & MASK16) + (a & MASK16) * (b >> 16) + (low >> 16)
	var high := (a >> 16) * (b >> 16) + (middle >> 16)
	return [((middle & MASK16) << 16) | (low & MASK16), high]


static func _read_limb(hex: String, offset: int) -> int:
	return hex.substr(offset, 8).hex_to_int()


static func _hex64(hi: int, lo: int) -> String:
	return "%08x%08x" % [hi & MASK32, lo]
