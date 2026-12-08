extends RefCounted

const Ids = preload("res://game/core/ids.gd")
const Result = preload("res://game/core/result.gd")
const Graph = preload("res://game/content/content_graph.gd")

var packs: Array:
	get:
		return _data.packs
var registries: Dictionary:
	get:
		return _data.registries
var rules: Dictionary:
	get:
		return _data.rules

var _data: Dictionary
var _cache: Dictionary = {}


static func create_content_db(pack_defs: Array, registry_tables: Dictionary, rule_tables: Dictionary, defs: Dictionary) -> Dictionary:
	# 一次複製合併資料，保留不同表之間對同一物件的引用。
	var copied := Graph.clone_and_freeze({"packs": pack_defs, "registries": registry_tables, "rules": rule_tables, "defs": defs})
	if not Result.is_ok(copied):
		return copied
	return Result.success(new(copied.value))


func _init(frozen_data: Dictionary) -> void:
	_data = frozen_data


func get_def(kind: String, id: String) -> Variant:
	if not _cache.has(kind):
		_cache[kind] = {}
	var cache: Dictionary = _cache[kind]
	if not cache.has(id):
		cache[id] = _lookup(kind, id)
	return cache[id]


func _lookup(kind: String, id: String) -> Variant:
	var parsed: Variant = Ids.parse_id(id)
	if parsed == null or parsed.kind != kind:
		return null
	var table: Dictionary = _data.defs.get(kind, {})
	if parsed.pack != null:
		return table.get(id)
	for index in range(packs.size() - 1, -1, -1):
		var qualified := "%s:%s" % [packs[index].id, id]
		if table.has(qualified):
			return table[qualified]
	return null


func require_def(kind: String, id: String, errors: Array = []) -> Dictionary:
	var found: Variant = get_def(kind, id)
	if found == null:
		return Result.failure("missing %s: %s" % [kind, id], errors)
	return Result.success(found)


func ids(kind: String) -> Array:
	var result: Array = _data.defs.get(kind, {}).keys()
	result.sort()
	return result


func all(kind: String) -> Array:
	var result: Array = []
	for id in ids(kind):
		result.append(get_def(kind, id))
	return result


func counts() -> Dictionary:
	var result: Dictionary = {}
	for kind in Ids.CONTENT_KINDS:
		result[kind] = _data.defs.get(kind, {}).size()
	return result
