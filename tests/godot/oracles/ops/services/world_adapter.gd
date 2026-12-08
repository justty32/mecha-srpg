extends RefCounted

const Result = preload("res://game/core/result.gd")
const WorldDB = preload("res://game/ops/content/worlddb.gd")
const Values = preload("res://game/content/value.gd")
const Clone = preload("res://game/core/clone_state.gd")
var packs: Array
var _base: RefCounted
var _lookup_get: Dictionary
var _lookup_require: Dictionary

static func create_adapter(data: Dictionary) -> Dictionary:
	var base: Dictionary = WorldDB.create_world_db(data.packs, data.tables)
	if not Result.is_ok(base): return base
	var copied: Dictionary = Clone.clone_value({"packs": data.packs, "get": data.lookups, "require": data.requires})
	if not Result.is_ok(copied): return copied
	var adapter: RefCounted = load("res://tests/godot/oracles/ops/services/world_adapter.gd").new()
	adapter.packs = copied.value.packs
	adapter._base = base.value
	adapter._lookup_get = copied.value["get"]
	adapter._lookup_require = copied.value["require"]
	Values.freeze(adapter._lookup_get); Values.freeze(adapter._lookup_require); Values.freeze(adapter.packs)
	return Result.success(adapter)

func get_def(kind: String, id: String) -> Variant:
	if _lookup_get.get(kind, {}).has(id):
		var value: Variant = _lookup_get[kind][id]
		return null if value is Dictionary and value.has("$undefined") else value
	return _base.get_def(kind, id)

func require_def(kind: String, id: String) -> Dictionary:
	if _lookup_require.get(kind, {}).has(id):
		var found: Dictionary = _lookup_require[kind][id]
		return Result.failure(found.error) if found.has("error") else Result.success(found.value)
	return _base.require_def(kind, id)

func all(kind: String) -> Array: return _base.all(kind)
