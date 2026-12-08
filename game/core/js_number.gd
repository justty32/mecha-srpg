extends RefCounted

const LIMB_BASE := 1000000000
const FRACTION_MASK := (1 << 52) - 1
const POWERS_OF_FIVE := [
	1, 5, 25, 125, 625, 3125, 15625, 78125, 390625, 1953125,
	9765625, 48828125, 244140625,
]


# 傳入有限的 binary64。JS Number 的最短十進位必須落在相鄰 binary64 的中點內。
static func format_number(number: float) -> Variant:
	if absf(number) <= float(9007199254740991) and number == floorf(number):
		return str(int(number))

	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_double(0, absf(number))
	var bits := bytes.decode_u64(0)
	var exponent := (bits >> 52) & 0x7ff
	var significand := bits & FRACTION_MASK
	if exponent != 0:
		significand |= 1 << 52
	# 用同一個二進位尺度表示數字及兩個中點。正常二次冪前一格的間距減半，
	# 最小正常數的左側仍等距，因為它與次正常數共用最小間距。
	var power := maxi(exponent, 1) - 1023 - 52 - 2
	var lower_delta := 1 if exponent > 1 and significand == (1 << 52) else 2
	var center := _decimal_integer(significand * 4, power)
	var lower := _decimal_integer(significand * 4 - lower_delta, power)
	var upper := _decimal_integer(significand * 4 + 2, power)
	var inclusive := (significand & 1) == 0

	# 每種位數只需檢查中心兩側最近的格點。兩者皆可回轉時選最近者，
	# 恰好等距就選末位為偶數的格點。binary64 保證至多需要 17 位。
	for width: int in range(1, mini(17, center.length()) + 1):
		var digits := center.left(width)
		var remaining := center.length() - width
		var lower_candidate := digits + "0".repeat(remaining)
		var raised := str(digits.to_int() + 1)
		var upper_candidate := raised + "0".repeat(remaining)
		var lower_fits := _less(lower, lower_candidate) or (inclusive and lower == lower_candidate)
		var upper_fits := _less(upper_candidate, upper) or (inclusive and upper == upper_candidate)
		if not lower_fits and not upper_fits:
			continue
		var choose_raised := upper_fits and (not lower_fits or _round_up(center, width))
		var decimal_power := mini(power, 0) + remaining
		var result := _render(raised if choose_raised else digits, decimal_power)
		return "-" + result if number < 0.0 else result
	return null


# m * 2^p 可改寫為 m * 5^(-p) * 10^p（p < 0）。
# 此處回傳整數係數，用十進位肢避免中間計算丟失精度。
@warning_ignore("integer_division")
static func _decimal_integer(mantissa: int, power: int) -> String:
	var limbs: Array[int] = [mantissa % LIMB_BASE, mantissa / LIMB_BASE]
	var remaining := absi(power)
	var chunk := 12 if power < 0 else 29
	while remaining > 0:
		var step := mini(chunk, remaining)
		var factor: int = POWERS_OF_FIVE[step] if power < 0 else 1 << step
		var carry := 0
		for i: int in limbs.size():
			var product := limbs[i] * factor + carry
			limbs[i] = product % LIMB_BASE
			carry = product / LIMB_BASE
		if carry > 0:
			limbs.append(carry)
		remaining -= step
	if limbs.size() > 1 and limbs[-1] == 0:
		limbs.pop_back()
	var result := str(limbs[-1])
	for i: int in range(limbs.size() - 2, -1, -1):
		result += "%09d" % limbs[i]
	return result


static func _less(left: String, right: String) -> bool:
	if left.length() != right.length():
		return left.length() < right.length()
	return left < right


static func _round_up(center: String, width: int) -> bool:
	if width == center.length():
		return false
	var tail := center.substr(width)
	var half := "5" + "0".repeat(tail.length() - 1)
	return tail > half or (tail == half and (center.unicode_at(width - 1) & 1) == 1)


static func _render(digits: String, decimal_power: int) -> String:
	var point := digits.length() + decimal_power
	while digits.length() > 1 and digits.ends_with("0"):
		digits = digits.left(-1)
	if point > 0 and point <= 21:
		if point >= digits.length():
			return digits + "0".repeat(point - digits.length())
		return digits.insert(point, ".")
	if point <= 0 and point > -6:
		return "0." + "0".repeat(-point) + digits
	var exponent := point - 1
	var coefficient := digits.insert(1, ".") if digits.length() > 1 else digits
	return coefficient + "e" + ("+" if exponent >= 0 else "") + str(exponent)
