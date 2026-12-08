extends RefCounted

const JsNumber = preload("res://game/core/js_number.gd")
const Result = preload("res://game/core/result.gd")

const FRACTION_MASK := (1 << 52) - 1
const POSITIVE_INFINITY := 0x7ff0000000000000
const MAX_SAFE_INTEGER := 9007199254740991
const LOCAL_ULP_STEPS := 4


static func number(source: String) -> float:
	var whitespace := r"[\x{0009}-\x{000D}\x{0020}\x{00A0}\x{1680}\x{2000}-\x{200A}\x{2028}\x{2029}\x{202F}\x{205F}\x{3000}\x{FEFF}]"
	var text := RegEx.create_from_string("^" + whitespace + "+|" + whitespace + "+$").sub(source, "", true)
	if text.is_empty():
		return 0.0
	if text in ["Infinity", "+Infinity", "-Infinity"]:
		return -INF if text.begins_with("-") else INF
	var prefix := text.left(2).to_lower()
	var radix: int = {"0x": 16, "0o": 8, "0b": 2}.get(prefix, 0)
	if radix > 0:
		return radix_integer(text.substr(2), radix)
	var pattern := RegEx.create_from_string(r"\A[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?\z")
	return decimal(text) if pattern.search(text) != null else NAN


static func is_safe_integer(value: Variant) -> bool:
	if value is int:
		return value >= -MAX_SAFE_INTEGER and value <= MAX_SAFE_INTEGER
	return value is float and absf(value) <= float(MAX_SAFE_INTEGER) and floorf(value) == value


# 呼叫端已驗證十進位文法。將 JS Number 可接受的寫法正規化為 JSON 數字字面。
static func decimal(text: String) -> float:
	var negative := text.begins_with("-")
	var unsigned := text.substr(1) if negative or text.begins_with("+") else text
	var exponent := unsigned.to_lower().split("e", true, 1)
	var mantissa := exponent[0].split(".", true, 1)
	var whole := mantissa[0].lstrip("0")
	var normalized := ("-" if negative else "") + ("0" if whole.is_empty() else whole)
	if mantissa.size() == 2 and not mantissa[1].is_empty():
		normalized += "." + mantissa[1]
	if exponent.size() == 2:
		normalized += "e" + exponent[1]
	var corrected := correct(normalized, normalized.to_float())
	return corrected.value if Result.is_ok(corrected) else NAN


static func radix_integer(digits: String, radix: int) -> float:
	if digits.is_empty():
		return NAN
	var width: int = {2: 1, 8: 3, 16: 4}[radix]
	var length := 0
	var prefix := 0
	var tail_nonzero := false
	for digit in digits.to_lower():
		var value := "0123456789abcdef".find(digit)
		if value < 0 or value >= radix:
			return NAN
		for offset in range(width - 1, -1, -1):
			var bit := (value >> offset) & 1
			if length == 0 and bit == 0:
				continue
			length += 1
			if length <= 54:
				prefix = (prefix << 1) | bit
			elif bit == 1:
				tail_nonzero = true
	if length <= 53:
		return float(prefix)
	if length > 1024:
		return INF
	# 保留前 53 位、下一位及餘下是否非零，最後只做一次 ties-to-even。
	var rounded := prefix >> 1
	if (prefix & 1) == 1 and (tail_nonzero or (rounded & 1) == 1):
		rounded += 1
	return float(rounded) * pow(2.0, length - 53)


# 呼叫端已驗證 JSON 數字文法。近似值只用作起點，決策用原始字面的精確十進位值。
static func correct(text: String, approximate: float) -> Dictionary:
	var negative := text.begins_with("-")
	var magnitude := text.substr(1) if negative else text
	var parts := magnitude.to_lower().split("e", true, 1)
	var significand := parts[0]
	var point := significand.find(".")
	var digits := significand.replace(".", "")
	var leading := 0
	while leading < digits.length() and digits.unicode_at(leading) == 0x30:
		leading += 1
	if leading == digits.length():
		return Result.success(_from_bits(0, negative))
	var power := 0 if point < 0 else point + 1 - significand.length()
	if parts.size() == 2:
		power += _bounded_exponent(parts[1], text.length() + 400)
	var end := digits.length()
	while end > leading and digits.unicode_at(end - 1) == 0x30:
		end -= 1
		power += 1
	digits = digits.substr(leading, end - leading)
	var decimal_point := digits.length() + power
	if decimal_point > 309:
		return Result.success(_from_bits(POSITIVE_INFINITY, negative))
	if decimal_point < -323:
		return Result.success(_from_bits(0, negative))
	if power >= 0 and decimal_point <= 16:
		var whole := (digits + "0".repeat(power)).to_int()
		if whole <= MAX_SAFE_INTEGER:
			return Result.success(float(-whole if negative else whole))
	return Result.success(_from_bits(_nearest(digits, power, _approx_bits(approximate)), negative))


@warning_ignore("integer_division")
static func _bounded_exponent(text: String, limit: int) -> int:
	var negative := text.begins_with("-")
	var start := 1 if negative or text.begins_with("+") else 0
	var magnitude := 0
	for offset in range(start, text.length()):
		var digit := text.unicode_at(offset) - 0x30
		if magnitude > (limit - digit) / 10:
			return -limit if negative else limit
		magnitude = magnitude * 10 + digit
	return -magnitude if negative else magnitude


static func _nearest(digits: String, decimal_power: int, approximate: int) -> int:
	var candidate := approximate
	for step in range(LOCAL_ULP_STEPS):
		if candidate < POSITIVE_INFINITY and _above_upper(digits, decimal_power, candidate):
			candidate += 1
		elif candidate > 0 and not _above_upper(digits, decimal_power, candidate - 1):
			candidate -= 1
		else:
			return candidate

	# 非負 binary64 的位元順序就是數值順序。上界測試為單調述詞，最多二分 63 次。
	var lower := 0
	var upper := POSITIVE_INFINITY
	while lower < upper:
		var mid := lower + ((upper - lower) >> 1)
		if _above_upper(digits, decimal_power, mid):
			lower = mid + 1
		else:
			upper = mid
	return lower


# 相鄰數值的中點可以精確表示為 (4*m + 2) * 2^p，不先做浮點算術。
# 只需測上界，下界等於前一個 binary64 的上界。遇中點讓偶數尾數勝出。
static func _above_upper(digits: String, decimal_power: int, bits: int) -> bool:
	var exponent := (bits >> 52) & 0x7ff
	var significand := bits & FRACTION_MASK
	if exponent != 0:
		significand |= 1 << 52
	var power := maxi(exponent, 1) - 1023 - 54
	var boundary := JsNumber._decimal_integer(4 * significand + 2, power)
	var order := _compare_decimal(digits, decimal_power, boundary, mini(power, 0))
	return order > 0 or (order == 0 and (significand & 1) != 0)


static func _compare_decimal(left: String, left_power: int, right: String, right_power: int) -> int:
	var left_point := left.length() + left_power
	var right_point := right.length() + right_power
	if left_point != right_point:
		return -1 if left_point < right_point else 1
	# 只比有效數字與隱含尾零，無須將指數展開成大量零。
	var width := maxi(left.length(), right.length())
	var lhs := left.rpad(width, "0")
	var rhs := right.rpad(width, "0")
	if lhs == rhs:
		return 0
	return -1 if lhs < rhs else 1


static func _approx_bits(value: float) -> int:
	if is_nan(value):
		return 0
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_double(0, value)
	return mini(bytes.decode_u64(0) & 0x7fffffffffffffff, POSITIVE_INFINITY)


static func _from_bits(bits: int, negative: bool) -> float:
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_u64(0, bits | (1 << 63) if negative else bits)
	return bytes.decode_double(0)
