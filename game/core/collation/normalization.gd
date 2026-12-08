extends RefCounted
## ICU 78 的 canonical NFD。四個陣列的長度及 SHA-256 由離線抽取器鎖定。

const INDEX := 88
const VALUES := INDEX + 3776
const EXTRA := VALUES + 16324
static var _bytes: PackedByteArray = _unpack(preload("res://game/core/collation/nfc.tres"))


static func _unpack(resource: Resource) -> PackedByteArray:
	var packed: PackedByteArray = resource.get_meta("data")
	return packed.decompress(resource.get_meta("length"), FileAccess.COMPRESSION_DEFLATE)


static func _index(i: int) -> int:
	return _bytes.decode_u16(INDEX + 2 * i)


static func _norm(cp: int) -> int:
	var i: int
	if cp < 0x10000:
		i = _index(cp >> 6) + (cp & 63)
	elif cp < 0x2fc00:
		var second := _index(1020 + (cp >> 14))
		var block := _index(second + ((cp >> 9) & 31))
		var slot := (cp >> 4) & 31
		# 固定的 16-bit UCPTrie 不需要 18-bit data offset。
		assert(block < 0x8000)
		i = _index(block + slot) + (cp & 15)
	else:
		return 1
	return _bytes.decode_u16(VALUES + 2 * i)


static func combining_class(cp: int) -> int:
	var n := _norm(cp)
	if n >= 0xfc00:
		return (n >> 1) & 255
	if n < _bytes.decode_u32(44) or n >= _bytes.decode_u32(48):
		return 0
	var at := EXTRA + (n & ~1)
	return _bytes[at - 2] if _bytes[at] & 0x80 else 0


static func _decompose(cp: int, output: PackedInt32Array) -> void:
	if cp >= 0xac00 and cp <= 0xd7a3:
		var s := cp - 0xac00
		@warning_ignore("integer_division")
		output.append(0x1100 + s / 588)
		@warning_ignore("integer_division")
		output.append(0x1161 + (s / 28) % 21)
		if s % 28:
			output.append(0x11a7 + s % 28)
		return
	var n := _norm(cp)
	var maybe_no := _bytes.decode_u32(80)
	var limit_no := _bytes.decode_u32(48)
	if n >= limit_no and n < maybe_no:
		cp += (n >> 3) - ((maybe_no >> 3) - 65)
		n = _norm(cp)
	if n < _bytes.decode_u32(40) or n >= _bytes.decode_u32(52):
		output.append(cp)
		return
	if n >= maybe_no:
		n += limit_no - maybe_no
	var at := EXTRA + (n & ~1)
	var end := at + 2 + 2 * (_bytes[at] & 31)
	at += 2
	while at < end:
		var u := _bytes.decode_u16(at)
		at += 2
		if u >= 0xd800 and u <= 0xdbff:
			u = 0x10000 + ((u - 0xd800) << 10) + (_bytes.decode_u16(at) - 0xdc00)
			at += 2
		output.append(u)


static func scalars(s: String) -> PackedInt32Array:
	var output := PackedInt32Array()
	for i in s.length():
		var cp := s.unicode_at(i)
		if cp < 0xc0:
			output.append(cp)
		else:
			_decompose(cp, output)
	var previous := 0
	for i in output.size():
		var cp := output[i]
		var cc := combining_class(cp) if cp >= 0x300 else 0
		if cc > 0 and cc < previous:
			var at := i
			while at > 0 and combining_class(output[at - 1]) > cc:
				output[at] = output[at - 1]
				at -= 1
			output[at] = cp
		else:
			previous = cc
	return output
