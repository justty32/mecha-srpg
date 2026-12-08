extends RefCounted

const Undefined = preload("res://game/core/undefined.gd")

static func run(t) -> bool:
	if "--clone-cycle" in OS.get_cmdline_user_args():
		return _cycles(t)
	var shared := {"value": 1, "missing": Undefined.value()}
	var source := {"left": shared, "right": shared, "array": [shared, Undefined.value()]}
	var copied := source.duplicate_deep()
	var aliases: bool = is_same(copied.left, copied.right) and is_same(copied.left, copied.array[0])
	var detached: bool = not is_same(copied.left, source.left)
	copied.left["value"] = 2
	var preserved: bool = Undefined.is_undefined(copied.left.missing) and Undefined.is_undefined(copied.array[1])
	print("DUPLICATE_DEEP_PROBE ", {"aliases": aliases, "detached": detached,
		"sourceUnchanged": source.left.value == 1, "undefined": preserved, "secondReferenceValue": copied.right.value})
	t.ok(detached and source.left.value == 1, "duplicate_deep observed detached data")
	return true

static func _cycles(t) -> bool:
	var source := {}
	source["self"] = source
	var copied := source.duplicate_deep()
	var dictionary_cycle: bool = is_same(copied, copied.get("self"))
	source.erase("self")
	copied.erase("self")
	var array: Array = []
	array.append(array)
	var copy: Array = array.duplicate_deep()
	var array_cycle: bool = copy.size() == 1 and is_same(copy, copy[0])
	array.clear()
	copy.clear()
	print("DUPLICATE_DEEP_CYCLES ", {"dictionary": dictionary_cycle, "array": array_cycle})
	t.ok(true, "duplicate_deep cycle observation completed")
	return true
