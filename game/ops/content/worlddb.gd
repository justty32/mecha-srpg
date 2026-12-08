extends RefCounted
const Ids = preload("res://game/core/ids.gd")
const Result = preload("res://game/core/result.gd")
const Values = preload("res://game/content/value.gd")
const Clone = preload("res://game/core/clone_state.gd")

var _data: Dictionary
var _lookup_cache: Dictionary = {}
var _list_cache: Dictionary = {}
var packs: Array:
	get:
		return _data.packs

func _init() -> void:
	_data = {"packs": [], "tables": {}}
	Values.freeze(_data)

static func create_world_db(pack_defs: Array, tables: Dictionary) -> Dictionary:
	if _has_cycle(pack_defs, []) or _has_cycle(tables, []): return Result.failure("WorldDB 定義不可包含循環")
	var cloned := Clone.clone_value({"packs": pack_defs, "tables": tables})
	if not Result.is_ok(cloned): return cloned
	var db: RefCounted = load("res://game/ops/content/worlddb.gd").new()
	db._data = cloned.value
	Values.freeze(db._data)
	return Result.success(db)

static func _has_cycle(value: Variant, ancestors: Array) -> bool:
	if not (value is Array or value is Dictionary): return false
	for ancestor: Variant in ancestors:
		if is_same(value, ancestor): return true
	ancestors.append(value)
	var children: Array = value if value is Array else value.values()
	for child: Variant in children:
		if _has_cycle(child, ancestors): return true
	ancestors.pop_back()
	return false

func get_def(kind: String, id: String) -> Variant:
	var key := kind + "|" + id
	if not _lookup_cache.has(key):
		_lookup_cache[key] = _lookup(kind, id)
	return _lookup_cache[key]

func _lookup(kind: String, id: String) -> Variant:
	var parsed: Variant = Ids.parse_id(id)
	if parsed == null or parsed.kind != kind:
		return null
	var table: Dictionary = _data.tables.get(kind, {})
	if parsed.pack != null:
		return table.get(id)
	for i in range(packs.size() - 1, -1, -1):
		var full := "%s:%s" % [packs[i].id, id]
		if table.has(full):
			return table[full]
	return null

func require_def(kind: String, id: String) -> Dictionary:
	var value: Variant = get_def(kind, id)
	return Result.failure("missing %s: %s" % [kind, id]) if value == null else Result.success(value)

func all(kind: String) -> Array:
	if not _list_cache.has(kind):
		var keys: Array = _data.tables.get(kind, {}).keys()
		keys.sort()
		_list_cache[kind] = keys.map(func(id: String) -> Variant: return get_def(kind, id))
	return _list_cache[kind].duplicate()

static func keymap_errors(def: Dictionary) -> Array:
	var errors: Array = []
	var used: Dictionary = {}
	if not def.get("bindings") is Array:
		return ["%s: missing bindings" % def.id]
	for binding in def.bindings:
		if not binding.get("action") or not binding.get("label") or not binding.get("keys") is Array or binding.keys.is_empty():
			errors.append("%s: invalid binding" % def.id)
			continue
		for key in binding.keys:
			var context: String = binding.get("context", "prompt" if binding.action.begins_with("choose:") else "room")
			var id := "%s:%s" % [context, key.to_lower()]
			if key.is_empty() or used.has(id):
				errors.append("%s: duplicate or empty key %s" % [def.id, id])
			used[id] = true
	return errors
