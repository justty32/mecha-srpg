extends RefCounted

const Table = preload("res://game/core/collation/table.gd")
const Weights = preload("res://game/core/collation/weights.gd")
const CollationTree = preload("res://game/core/collation/context_tree.gd")
const Normalization = preload("res://game/core/collation/normalization.gd")
const Numeric = preload("res://game/core/collation/numeric.gd")
static var _root := Table.new(preload("res://game/core/collation/root.tres"))
static var _stroke := Table.new(preload("res://game/core/collation/stroke.tres"))


## 未指定 locale 的來源採已驗 Windows Node 24.16 zh-TW 基線。
## 三個比較函式回傳 -1、0 或 1。最終比較為 0 時由排序呼叫端保持原輸入序。
static func default_compare(a: String, b: String) -> int:
	return zh_hant_compare(a, b)


static func zh_hant_compare(a: String, b: String) -> int:
	return 0 if a == b else Weights.compare(_key(a, _stroke, false), _key(b, _stroke, false))


static func en_numeric_compare(a: String, b: String) -> int:
	return 0 if a == b else Weights.compare(_key(a, _root, true), _key(b, _root, true))


## 原地依照 less 排序。相等時保留左半原序，對應 JS Array.sort 的穩定性。
static func stable_sort(items: Array, less: Callable) -> void:
	if items.size() < 2:
		return
	var source := items.duplicate()
	var target := items
	var width := 1
	while width < items.size():
		for first in range(0, items.size(), width * 2):
			var middle := mini(first + width, items.size())
			var end := mini(middle + width, items.size())
			var left := first
			var right := middle
			for out in range(first, end):
				if left < middle and (right == end or not less.call(source[right], source[left])):
					target[out] = source[left]
					left += 1
				else:
					target[out] = source[right]
					right += 1
		var previous := source
		source = target
		target = previous
		width *= 2
	if not is_same(source, items):
		items.assign(source)


static func _key(value: String, table: Table, numeric: bool) -> Array[PackedInt64Array]:
	var weights := Weights.new()
	weights.tailoring = table
	var points := Normalization.scalars(value)
	var pos := 0
	while pos < points.size():
		var cp := points[pos]
		var source := table
		var ce := source.ce32(cp)
		if ce == 0xc0:
			source = _root
			ce = source.ce32(cp)
		var next := pos + 1
		if numeric and (ce & 255) == 0xca:
			var digits := PackedByteArray([(ce >> 8) & 15])
			while next < points.size():
				var digit := _root.ce32(points[next])
				if (digit & 255) != 0xca:
					break
				digits.append((digit >> 8) & 15)
				next += 1
			Numeric.append(weights, digits, table.sections[1] & 0xff000000)
		else:
			while (ce & 255) == 0xc8 or (ce & 255) == 0xc9:
				var matched := _context(source, ce, points, pos)
				ce = matched.x & 0xffffffff
				next = maxi(next, matched.y)
			weights.append_mapping(source, cp, ce)
		pos = next
	return weights.levels


static func _context(source: Table, mapping: int, points: PackedInt32Array, pos: int) -> Vector2i:
	var index := mapping >> 13
	var ce := (source.context(index) << 16) | source.context(index + 1)
	var direction := -1 if (mapping & 255) == 0xc8 else 1
	var at := pos + direction
	var next := pos + 1
	var branch := source.context_tree(index)
	var best := branch
	while at >= 0 and at < points.size():
		branch = CollationTree.step(branch, points[at])
		if branch.is_empty():
			break
		if branch.has(-1):
			ce = branch[-1]
			best = branch
			if direction == 1:
				next = at + 1
		at += direction
	if direction < 0 or not (mapping & 0x400) or ((mapping & 0x100) and next == pos + 1):
		return Vector2i(ce, next)
	# 跳過不同 combining class 的未匹配記號，僅消耗構成收縮項的字元。
	at = next
	var blocked := 0
	while at < points.size():
		var cc := Normalization.combining_class(points[at])
		if cc == 0:
			break
		var expanded := CollationTree.step(best, points[at])
		if blocked > 0 and blocked < cc and expanded.has(-1):
			ce = expanded[-1]
			best = expanded
			points.remove_at(at)
		else:
			blocked = cc
			at += 1
	return Vector2i(ce, next)
