extends RefCounted

const LIMB_BASE := 1000000000
const SIGNIFICAND_BITS := 52
const PREFIX := "\u0001binary64:"
const TOKEN := r"""("(?:[^"\\]++|\\.)*+")|(-?(?:0|[1-9][0-9]*+)(?:\.[0-9]++)?(?:[eE][+-]?[0-9]++)?)"""


# Godot 的原生剖析器在十的負次方溢位時會把次正規數讀成零。
# 只重新編解碼極小數。字串 token 完整略過，以免改寫文字欄位與物件鍵。
static func restore(source: String, parser: JSON) -> Dictionary:
	if not (source.contains("e-") or source.contains("E-") or source.contains("-0") or source.contains("." + "0".repeat(307))):
		return {"ok": true, "value": parser.data}
	var tokens := RegEx.create_from_string(TOKEN).search_all(source)
	var replacements: Array = []
	var pieces := PackedStringArray()
	var prefix := PREFIX
	while _contains_prefix(parser.data, prefix):
		prefix += ":"
	var offset := 0
	for token in tokens:
		var number := token.get_string(2)
		if number.is_empty() or not (number.contains("e-") or number.contains("E-") or number.begins_with("-0") or number.length() > 307):
			continue
		var corrected: Variant = _tiny(number)
		if corrected == null:
			continue
		var start := token.get_start(2)
		pieces.append(source.substr(offset, start - offset))
		pieces.append(JSON.stringify(prefix + str(replacements.size())))
		replacements.append(corrected)
		offset = token.get_end(2)
	if replacements.is_empty():
		return {"ok": true, "value": parser.data}
	pieces.append(source.substr(offset))
	if parser.parse("".join(pieces)) != OK:
		return {"ok": false, "error": "SyntaxError: %s (line %d)" % [parser.get_error_message(), parser.get_error_line()]}
	return {"ok": true, "value": _restore(parser.data, prefix, replacements)}


static func _contains_prefix(value: Variant, prefix: String) -> bool:
	if value is String:
		return value.begins_with(prefix)
	if value is Array or value is Dictionary:
		var children: Array = value if value is Array else value.values()
		for child in children:
			if _contains_prefix(child, prefix):
				return true
	return false


static func _restore(value: Variant, prefix: String, replacements: Array) -> Variant:
	if value is String and value.begins_with(prefix):
		return replacements[value.substr(prefix.length()).to_int()]
	if value is Array:
		for i in value.size():
			value[i] = _restore(value[i], prefix, replacements)
	elif value is Dictionary:
		for key in value:
			value[key] = _restore(value[key], prefix, replacements)
	return value


static func _tiny(number: String) -> Variant:
	var negative := number.begins_with("-")
	var parts := number.to_lower().trim_prefix("-").split("e")
	var decimal := parts[0].split(".")
	var fraction := decimal[1] if decimal.size() > 1 else ""
	var digits := decimal[0] + fraction
	var leading := 0
	while leading < digits.length() and digits[leading] == "0":
		leading += 1
	if leading == digits.length():
		return _from_bits(0, true) if negative else null
	digits = digits.substr(leading)
	var scale := fraction.length()
	if parts.size() > 1:
		scale -= _decimal_exponent(parts[1])
	var order := digits.length() - 1 - scale
	if order < -324:
		return _from_bits(0, negative)
	if order >= -307:
		return null

	# 以 2^-1074 為單位做整數與小數比較，再依浮點間距作 ties-to-even。
	var coefficient := _scale_to_subnormal_units(digits)
	var point := coefficient.length() - scale
	var integer := coefficient.left(point).to_int() if point > 0 else 0
	var tail := coefficient.substr(maxi(point, 0))
	var has_fraction := tail != "0".repeat(tail.length())
	var shift := 2 if integer >= (1 << 54) else (1 if integer >= (1 << 53) else 0)
	var significand := integer >> shift
	if shift == 0:
		if point >= 0 and not tail.is_empty():
			var first := tail.unicode_at(0)
			var rest := tail.substr(1)
			if first > 0x35 or (first == 0x35 and (rest != "0".repeat(rest.length()) or (significand & 1) != 0)):
				significand += 1
	else:
		var remainder := integer - (significand << shift)
		var half := 1 << (shift - 1)
		if remainder > half or (remainder == half and (has_fraction or (significand & 1) != 0)):
			significand += 1
	return _from_bits(significand + (shift << SIGNIFICAND_BITS), negative)


static func _decimal_exponent(text: String) -> int:
	var negative := text.begins_with("-")
	var digits := text.trim_prefix("-").trim_prefix("+")
	var start := 0
	while start < digits.length() and digits[start] == "0":
		start += 1
	digits = digits.substr(start)
	var exponent := digits.to_int() if digits.length() <= 8 else 100000000
	return -exponent if negative else exponent


@warning_ignore("integer_division")
static func _scale_to_subnormal_units(digits: String) -> String:
	var limbs: Array[int] = []
	for end in range(digits.length(), 0, -9):
		var start := maxi(0, end - 9)
		limbs.append(digits.substr(start, end - start).to_int())
	var power := 1074
	while power > 0:
		var step := mini(power, 29)
		var carry := 0
		for i in limbs.size():
			var product := (limbs[i] << step) + carry
			limbs[i] = product % LIMB_BASE
			carry = product / LIMB_BASE
		if carry > 0:
			limbs.append(carry)
		power -= step
	var scaled := str(limbs[-1])
	for i in range(limbs.size() - 2, -1, -1):
		scaled += "%09d" % limbs[i]
	return scaled


static func _from_bits(bits: int, negative: bool) -> float:
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_u64(0, bits | (1 << 63) if negative else bits)
	return bytes.decode_double(0)
