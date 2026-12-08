extends RefCounted
## ICU UCol v5 的唯讀字元 trie、展開資料與字系重排表。

const CollationTree = preload("res://game/core/collation/context_tree.gd")
var data: PackedByteArray
var sections := PackedInt32Array()
var _index: int
var _values: int
var _count: int
var _high: int
var _trees := {}
var _tree_lock := Mutex.new()


func _init(resource: Resource) -> void:
	var packed: PackedByteArray = resource.get_meta("data")
	data = packed.decompress(resource.get_meta("length"), FileAccess.COMPRESSION_DEFLATE)
	for i in data.decode_u32(0):
		sections.append(data.decode_s32(4 * i))
	var trie := sections[7]
	assert(data.decode_u32(trie) == 0x54726932)
	_index = trie + 16
	_values = _index + 2 * data.decode_u16(trie + 6)
	_count = data.decode_u16(trie + 8) << 2
	_high = data.decode_u16(trie + 14) << 11


func ce32(cp: int) -> int:
	var block := cp >> 5
	if cp >= 0x10000:
		if cp >= _high:
			return data.decode_u32(_values + 4 * (_count - 4))
		var page := data.decode_u16(_index + 2 * (2080 + (cp >> 11)))
		block = page + (block & 63)
	var offset := (data.decode_u16(_index + 2 * block) << 2) + (cp & 31)
	return data.decode_u32(_values + 4 * offset)


func expansion32(i: int) -> int:
	return data.decode_u32(sections[11] + 4 * i)


func expansion64(i: int) -> int:
	return data.decode_s64(sections[9] + 8 * i)


func context(i: int) -> int:
	return data.decode_u16(sections[13] + 2 * i)


func context_tree(i: int) -> Dictionary:
	_tree_lock.lock()
	if not _trees.has(i):
		_trees[i] = CollationTree.new(data, sections[13]).node(i + 2)
	var tree: Dictionary = _trees[i]
	_tree_lock.unlock()
	return tree


func reorder(primary: int) -> int:
	if sections[6] == sections[7]:
		return primary
	var lead := data[sections[6] + (primary >> 24)]
	if lead != 0:
		return (lead << 24) | (primary & 0xffffff)
	for offset in range(sections[5], sections[6], 4):
		var split := data.decode_u32(offset)
		if (primary | 0xffff) < split:
			return (primary + (split << 24)) & 0xffffffff
	return primary


func offset_primary(cp: int, descriptor: int) -> int:
	var base := (descriptor >> 32) & 0xffffffff
	var delta := (cp - ((descriptor & 0xffffffff) >> 8)) * (descriptor & 127)
	delta += ((base >> 8) & 255) - 2
	var third := (delta % 254) + 2
	var floor_byte := 4 if (descriptor & 128) else 2
	var radix := 251 if floor_byte == 4 else 254
	@warning_ignore("integer_division")
	var rest := (delta / 254) + ((base >> 16) & 255) - floor_byte
	@warning_ignore("integer_division")
	return ((base & 0xff000000) + ((rest / radix) << 24)
		+ (((rest % radix) + floor_byte) << 16) + (third << 8))
