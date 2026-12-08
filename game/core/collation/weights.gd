extends RefCounted
## 原表的 CE32 解碼。每個 CE 的非零權重按 primary、secondary、tertiary 分層比較。

const Table = preload("res://game/core/collation/table.gd")
const COMMON := 0x05000500

var levels: Array[PackedInt64Array] = [PackedInt64Array(), PackedInt64Array(), PackedInt64Array()]
var tailoring: Table


func append_ce(ce: int) -> void:
	var primary := (ce >> 32) & 0xffffffff
	var secondary := (ce >> 16) & 0xffff
	var tertiary := ce & 0x3f3f
	if primary:
		levels[0].append(tailoring.reorder(primary))
	if secondary:
		levels[1].append(secondary)
	if tertiary:
		levels[2].append(tertiary)


func append_mapping(source: Table, cp: int, mapping: int) -> void:
	var low := mapping & 255
	if low < 0xc0:
		append_ce(((mapping & 0xffff0000) << 32) | ((mapping & 0xff00) << 16) | (low << 8))
		return
	var i := mapping >> 13
	var n := (mapping >> 8) & 31
	match low & 15:
		1: append_ce(((mapping & 0xffffff00) << 32) | COMMON)
		2: append_ce(mapping & 0xffffff00)
		4:
			append_ce(((mapping & 0xff000000) << 32) | 0x05000000 | ((mapping >> 8) & 0xff00))
			append_ce(((mapping & 0xff00) << 16) | 0x0500)
		5:
			for j in n:
				append_mapping(source, cp, source.expansion32(i + j))
		6:
			for j in n:
				append_ce(source.expansion64(i + j))
		10: append_mapping(source, cp, source.expansion32(i))
		11: append_mapping(source, cp, source.expansion32(0))
		14: append_ce((source.offset_primary(cp, source.expansion64(i)) << 32) | COMMON)
		15:
			var u := cp + 1
			@warning_ignore("integer_division")
			var p := 0xfe000000 | ((4 + (u / (18 * 254)) % 251) << 16) | ((2 + (u / 18) % 254) << 8) | (2 + (u % 18) * 14)
			append_ce((p << 32) | COMMON)
		_: push_error("未解碼的 ICU CE32 tag %d，U+%04X" % [low & 15, cp])


static func compare(a: Array[PackedInt64Array], b: Array[PackedInt64Array]) -> int:
	for i in 3:
		var x := a[i]
		var y := b[i]
		for j in mini(x.size(), y.size()):
			if x[j] != y[j]:
				return signi(x[j] - y[j])
		if x.size() != y.size():
			return signi(x.size() - y.size())
	return 0
