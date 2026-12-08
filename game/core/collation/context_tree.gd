extends RefCounted
## 讀取 ICU UCharsTrie。子鍵是 UTF-16 單元，-1 是在本節點結束的 CE32。

var bytes: PackedByteArray
var base: int


func _init(data: PackedByteArray, start: int) -> void:
	bytes = data
	base = start


func word(i: int) -> int:
	return bytes.decode_u16(base + 2 * i)


func read_value(i: int, lead: int, two: int, three: int) -> Vector2i:
	# Vector2i 的值是 signed int32；取 CE32 時轉回 unsigned。
	if lead < two:
		return Vector2i(lead, i)
	if lead < three:
		return Vector2i(((lead - two) << 16) | word(i), i + 1)
	return Vector2i((word(i) << 16) | word(i + 1), i + 2)


func node(start: int) -> Dictionary:
	var i := start
	var lead := word(i)
	i += 1
	var result := {}
	if lead & 0x8000:
		result[-1] = read_value(i, lead & 0x7fff, 0x4000, 0x7fff).x & 0xffffffff
		return result
	if lead >= 0x40:
		if lead < 0x4040:
			result[-1] = (lead >> 6) - 1
		elif lead < 0x7fc0:
			result[-1] = (((lead & 0x7fc0) - 0x4040) << 10) | word(i)
			i += 1
		else:
			result[-1] = (word(i) << 16) | word(i + 1)
			i += 2
		lead &= 63
	if lead >= 0x30:
		var length := lead - 0x2f
		var tail := node(i + length)
		for j in range(length - 1, -1, -1):
			var parent := {}
			parent[word(i + j)] = tail
			tail = parent
		result.merge(tail)
	else:
		if lead == 0:
			lead = word(i)
			i += 1
		_branch(i, lead + 1, result)
	return result


func _branch(start: int, length: int, result: Dictionary) -> void:
	var i := start
	if length > 5:
		var jump := read_value(i + 2, word(i + 1), 0xfc00, 0xffff)
		_branch(jump.y + jump.x, length >> 1, result)
		_branch(jump.y, length - (length >> 1), result)
		return
	for j in length - 1:
		var unit := word(i)
		var lead := word(i + 1)
		var field := read_value(i + 2, lead & 0x7fff, 0x4000, 0x7fff)
		i = field.y
		result[unit] = {-1: field.x & 0xffffffff} if lead & 0x8000 else node(i + field.x)
	result[word(i)] = node(i + 1)


static func step(tree: Dictionary, cp: int) -> Dictionary:
	if cp <= 0xffff:
		return tree.get(cp, {})
	var u := cp - 0x10000
	var lead: Dictionary = tree.get(0xd800 + (u >> 10), {})
	return lead.get(0xdc00 + (u & 1023), {})
