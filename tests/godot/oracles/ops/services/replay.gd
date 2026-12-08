extends RefCounted

const Result = preload("res://game/core/result.gd")
const ContentDB = preload("res://game/content/content_db.gd")
const WorldDB = preload("res://game/ops/content/worlddb.gd")
const WorldAdapter = preload("res://tests/godot/oracles/ops/services/world_adapter.gd")
const Events = preload("res://game/ops/state/events.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Codec = preload("res://tests/godot/value_codec.gd")
const Numbers = preload("res://tests/godot/oracles/ops/services/replay_numbers.gd")
const GridAdapter = preload("res://tests/godot/oracles/ops/services/grid_adapter.gd")
const ContextAdapter = preload("res://tests/godot/oracles/ops/services/context_adapter.gd")
const Lifetime = preload("res://tests/godot/oracles/ops/services/replay_lifetime.gd")
const BASE: String = "res://tests/godot/oracles/ops/services/"
static var _databases: Dictionary = {}
static func _read(name: String, per_record: bool = false) -> Dictionary:
	var text: String
	if name.ends_with(".gz"):
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(BASE + name)
		text = bytes.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	else: text = FileAccess.get_file_as_string(BASE + name)
	var parsed: Dictionary = load("res://game/platform/content_files.gd").parse_json(text)
	if not parsed.ok: return Result.failure("oracle JSON invalid: " + name + " " + parsed.error)
	if not per_record: return Codec.decode(parsed.value)
	return _decode_records(parsed.value)

static func _decode_records(data: Variant) -> Dictionary:
	if not data is Array: return Result.failure("oracle records must be Array")
	var output: Array = []
	for raw: Variant in data:
		var record: Dictionary = Codec.decode(raw)
		if not Result.is_ok(record): return record
		if not record.value is Dictionary: return Result.failure("oracle record must be Dictionary")
		output.append(record.value)
	return Result.success(output)

static func _database(key: String, manifest: Dictionary) -> Dictionary:
	if not _databases.has(key):
		if not manifest.get("databases", {}).has(key): return Result.failure("oracle database metadata missing: " + key)
		var filename: String = manifest.databases[key]
		if not FileAccess.file_exists(BASE + filename): return Result.failure("oracle database shard missing: " + filename)
		var timing: int=Time.get_ticks_msec()
		var read: Dictionary = _read(filename)
		print("SERVICES_DATABASE read ",key," ms=",Time.get_ticks_msec()-timing)
		if not Result.is_ok(read): return read
		var data: Variant = read.value
		if not data is Dictionary: return Result.failure("oracle database shard invalid: " + filename)
		timing=Time.get_ticks_msec()
		var created: Dictionary
		if data.kind == "db": created = ContentDB.create_content_db(data.packs, data.registries, data.rules, data.tables)
		else: created = WorldAdapter.create_adapter(data) if data.has("lookups") else WorldDB.create_world_db(data.packs, data.tables)
		print("SERVICES_DATABASE factory ",key," kind=",data.kind," ms=",Time.get_ticks_msec()-timing)
		if not Result.is_ok(created): return created
		_databases[key] = created.value
	return Result.success(_databases[key])

static func _decode(value: Variant, manifest: Dictionary, references: Variant = null, pointer: String = "", state: Variant = null) -> Dictionary:
	var refs: Dictionary = {} if references == null else references
	if value is Array:
		var output: Array = []
		refs[pointer] = output
		for i: int in range(value.size()):
			var item: Dictionary = _decode(value[i], manifest, refs, pointer + "/" + str(i), output[0] if not output.is_empty() else state)
			if not Result.is_ok(item): return item
			output.append(item.value)
		return Result.success(output)
	if not value is Dictionary: return Result.success(value)
	if value.has("$undefined"): return Result.success(Undefined.value())
	if value.has("$number"):
		match value["$number"]:
			"Infinity": return Result.success(INF)
			"-Infinity": return Result.success(-INF)
			"-0": return Result.success(_make_negative_zero())
			_: return Result.success(NAN)
	if value.has("$reference"):
		if not refs.has(value["$reference"]): return Result.failure("oracle invalid reference " + value["$reference"])
		return Result.success(refs[value["$reference"]])
	if GridAdapter.matches(value): return GridAdapter.decode(value,manifest,refs,pointer,state,_decode)
	if value.has("$database"): return _database(value["$database"], manifest)
	if value.has("$context"):
		return ContextAdapter.decode(value["$context"],manifest,refs,pointer,state,_decode)
	var output: Dictionary = {}
	refs[pointer] = output
	for key: String in value:
		var item: Dictionary = _decode(value[key], manifest, refs, pointer + "/" + key.replace("~", "~0").replace("/", "~1"), state)
		if not Result.is_ok(item): return item
		output[key] = item.value
	return Result.success(output)

static func _snake(name: String) -> String:
	var result: String = ""
	for i: int in range(name.length()):
		var character: String = name[i]
		if character >= "A" and character <= "Z": result += "_" + character.to_lower()
		else: result += character
	return result

static func _difference(actual: Variant, expected: Variant, path: String = "$") -> String:
	if actual is Dictionary and expected is Dictionary:
		for key: Variant in actual:
			if not key is String: return path + " non-String dictionary key " + str(key)
		for key: Variant in expected:
			if not actual.has(key): return path + "." + str(key) + " missing"
			var difference: String = _difference(actual[key], expected[key], path + "." + str(key))
			if difference != "": return difference
		for key: Variant in actual:
			if not expected.has(key): return path + "." + str(key) + " unexpected"
		return ""
	if actual is Array and expected is Array:
		if actual.size() != expected.size(): return "%s length %s != %s" % [path, actual.size(), expected.size()]
		for i: int in range(actual.size()):
			var difference: String = _difference(actual[i], expected[i], "%s[%s]" % [path, i])
			if difference != "": return difference
		return ""
	if (actual is int or actual is float) and (expected is int or expected is float):
		return "" if _numbers_equal(actual, expected) else "%s number %s != %s" % [path, str(actual), str(expected)]
	if typeof(actual) != typeof(expected): return "%s type %s != %s" % [path, typeof(actual), typeof(expected)]
	if actual == expected: return ""
	return "%s %s != %s" % [path, str(actual).left(160), str(expected).left(160)]

static func _numbers_equal(a: Variant,b: Variant) -> bool: return Numbers._numbers_equal(a,b)
static func _negative_zero(value: float) -> bool: return Numbers._negative_zero(value)
static func _make_negative_zero() -> float: return Numbers._make_negative_zero()

static func _pointer(root: Variant, pointer: String) -> Dictionary:
	var current: Variant = root
	if pointer == "": return Result.success(current)
	for encoded: String in pointer.split("/").slice(1):
		var key: String = encoded.replace("~1", "/").replace("~0", "~")
		if current is Dictionary and current.has(key): current = current[key]
		elif current is Dictionary and key=="@emitState":
			var owned: Dictionary=ContextAdapter.owner(current)
			if not owned.ok: return owned
			current=owned.value
		elif current is Array and key.is_valid_int() and int(key) >= 0 and int(key) < current.size(): current = current[int(key)]
		else: return Result.failure("invalid reference " + pointer)
	return Result.success(current)

static func _difference_encoded(actual: Variant, expected: Variant, manifest: Dictionary = {}, root: Variant = null, path: String = "$", visited: Variant = null) -> String:
	var original: Variant = actual if root == null else root
	var nodes: Dictionary = {} if visited == null else visited
	if expected is Dictionary:
		if expected.has("$reference"):
			var target: Dictionary = _pointer(original, expected["$reference"])
			if not target.ok: return path + " " + target.error
			return "" if (actual is Dictionary or actual is Array) and is_same(actual, target.value) else path + " alias differs from " + expected["$reference"]
		if GridAdapter.matches(expected): return GridAdapter.difference(actual,expected,manifest,original,path,nodes,_difference_encoded,_claim_container)
		if expected.has("$undefined"): return "" if Undefined.is_undefined(actual) else path + " expected undefined"
		if expected.has("$number"):
			var decoded: Dictionary = _decode(expected, manifest)
			return _difference(actual, decoded.value, path) if Result.is_ok(decoded) else path + " " + decoded.error
		if expected.has("$database"):
			var database: Dictionary = _database(expected["$database"], manifest)
			if not Result.is_ok(database): return path + " " + database.error
			return "" if is_same(actual, database.value) else path + " database changed"
		if expected.has("$context"):
			if not actual is Dictionary: return path + " expected context"
			var context_alias: String=_claim_container(actual,nodes,path)
			if context_alias!="": return path+" unexpectedly merged context with "+context_alias
			for field: String in ["world", "db"]:
				if expected["$context"].has(field):
					var difference: String = _difference_encoded(actual.get(field), expected["$context"][field], manifest, original, path + "." + field, nodes)
					if difference != "": return difference
			if expected["$context"].has("emitState"):
				var owned: Dictionary=ContextAdapter.owner(actual)
				if not owned.ok: return path+" "+owned.error
				return _difference_encoded(owned.value,expected["$context"].emitState,manifest,original,path+".@emitState",nodes)
			return ""
		if not actual is Dictionary: return path + " expected Dictionary"
		var alias: String = _claim_container(actual, nodes, path)
		if alias != "": return path + " unexpectedly merged with " + alias
		for key: Variant in actual:
			if not key is String: return path + " non-String dictionary key " + str(key)
		for key: String in expected:
			if not actual.has(key): return path + "." + key + " missing"
			var difference: String = _difference_encoded(actual[key], expected[key], manifest, original, path + "." + key, nodes)
			if difference != "": return difference
		for key: String in actual:
			if not expected.has(key): return path + "." + key + " unexpected"
		return ""
	if expected is Array:
		if not actual is Array: return path + " expected Array"
		var alias: String = _claim_container(actual, nodes, path)
		if alias != "": return path + " unexpectedly merged with " + alias
		if actual.size() != expected.size(): return "%s length %s != %s" % [path, actual.size(), expected.size()]
		for i: int in range(expected.size()):
			var difference: String = _difference_encoded(actual[i], expected[i], manifest, original, "%s[%s]" % [path, i], nodes)
			if difference != "": return difference
		return ""
	return _difference(actual, expected, path)

static func _claim_container(value: Variant, nodes: Dictionary, path: String) -> String:
	# 沿用 core 的非遞迴純量 signature 分桶；身分仍以 is_same 判斷。
	var bucket: int = Clone._identity_bucket(value)
	if not nodes.has(bucket): nodes[bucket] = []
	for entry: Dictionary in nodes[bucket]:
		if is_same(value, entry.value): return entry.path
	nodes[bucket].append({"value": value, "path": path})
	return ""

static func run_area(t: RefCounted,area: String) -> bool:
	return load("res://tests/godot/oracles/ops/services/replay_area.gd").run_area(t,area,{"read":_read,"decode":_decode,"snake":_snake,"difference":_difference_encoded,"databases":_databases})
