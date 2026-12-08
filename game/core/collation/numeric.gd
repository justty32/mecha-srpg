extends RefCounted
## ICU 數值排序以 254 位十進位為一段，含超過 int64 的數字。

const Weights = preload("res://game/core/collation/weights.gd")


static func append(weights: Weights, digits: PackedByteArray, lead: int) -> void:
	var start := 0
	while start < digits.size():
		while start < digits.size() - 1 and digits[start] == 0:
			start += 1
		var end := mini(start + 254, digits.size())
		_segment(weights, digits, start, end, lead)
		start = end


static func _segment(weights: Weights, digits: PackedByteArray, start: int, end: int, lead: int) -> void:
	var size := end - start
	var p := lead
	if size <= 7:
		var value := 0
		for i in range(start, end):
			value = 10 * value + digits[i]
		if value < 74:
			p |= (2 + value) << 16
		elif value < 10234:
			value -= 74
			@warning_ignore("integer_division")
			p |= ((76 + value / 254) << 16) | ((2 + value % 254) << 8)
		elif value < 1042490:
			value -= 10234
			@warning_ignore("integer_division")
			p |= ((116 + value / 64516) << 16) | ((2 + (value / 254) % 254) << 8) | (2 + value % 254)
		if p != lead:
			weights.append_ce((p << 32) | Weights.COMMON)
			return
	@warning_ignore("integer_division")
	p |= (128 + (size + 1) / 2) << 16
	while end >= start + 2 and digits[end - 1] == 0 and digits[end - 2] == 0:
		end -= 2
	var at := start
	var shift := 8
	while at < end:
		var pair := int(digits[at])
		at += 1
		if at != start + 1 or size % 2 == 0:
			pair = pair * 10 + digits[at]
			at += 1
		var code := 11 + 2 * pair
		if at == end:
			code -= 1
		p |= code << shift
		if shift == 0 or at == end:
			weights.append_ce((p << 32) | Weights.COMMON)
			p = lead
			shift = 16
		else:
			shift -= 8
