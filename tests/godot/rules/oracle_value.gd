extends RefCounted

const Undefined = preload("res://game/core/undefined.gd")
const ContentDB = preload("res://game/content/content_db.gd")
const Result = preload("res://game/core/result.gd")
const Ids = preload("res://game/core/ids.gd")
const Files = preload("res://game/platform/content_files.gd")
const Loader = preload("res://game/content/loader.gd")
const Canonical = preload("res://game/core/canonical_json.gd")
const Codec = preload("res://tests/godot/value_codec.gd")
const ROOT = "res://tests/godot/oracles/rules/"

class LookupOverlay extends RefCounted:
	var base: Variant
	var by_method := {"get": {}, "require": {}}
	var packs: Array:
		get: return base.packs
	var registries: Dictionary:
		get: return base.registries
	var rules: Dictionary:
		get: return base.rules

	func _init(db: Variant, records: Array) -> void:
		base = db
		for record: Dictionary in records:
			var methods: Dictionary = by_method[record.method]
			if not methods.has(record.kind):
				methods[record.kind] = {}
			methods[record.kind][record.id] = record

	func get_def(kind: String, id: String) -> Variant:
		var record: Variant = by_method["get"].get(kind, {}).get(id)
		if record == null:
			return base.get_def(kind, id)
		if record.has("error"):
			return Result.failure(record.error)
		return null if Undefined.is_undefined(record.value) else record.value

	func require_def(kind: String, id: String, errors: Array = []) -> Dictionary:
		var record: Variant = by_method["require"].get(kind, {}).get(id)
		if record == null:
			return base.require_def(kind, id, errors)
		if record.has("error"):
			return Result.failure(record.error, errors)
		return Result.success(record.value)

	func ids(kind: String) -> Array:
		return base.ids(kind)

	func all(kind: String) -> Array:
		return base.all(kind)

	func counts() -> Dictionary:
		return base.counts()

static func load_shard(shard: String) -> Dictionary:
	var path := ROOT + shard
	if not FileAccess.file_exists(path):
		return Result.failure("找不到 rules oracle：" + path)
	var compressed := FileAccess.get_file_as_bytes(path)
	var contents := compressed.decompress_dynamic(64 * 1024 * 1024, FileAccess.COMPRESSION_GZIP)
	if contents.is_empty():
		return Result.failure("無法解壓 rules oracle：" + path)
	var parser := JSON.new()
	if parser.parse(contents.get_string_from_utf8()) != OK:
		return Result.failure("無法讀取 rules oracle %s:%d %s" % [path, parser.get_error_line(), parser.get_error_message()])
	# The recorder writes all other finite numbers as little-endian binary64 markers.
	if not parser.data is Dictionary or parser.data.get("format") != 4 or parser.data.get("valueCodec") != Codec.VALUE_CODEC_VERSION \
			or parser.data.get("finiteNumbers") != "binary64-le-or-safe-integer":
		return Result.failure("rules oracle 分片需要以目前 codec 重錄：" + path)
	return Result.success(parser.data)

static func load_reference() -> Dictionary:
	var started := Time.get_ticks_msec()
	print("RULES_ORACLE reference schema reading")
	var schema := Files.read_schema_defs()
	if not schema.errors.is_empty():
		return Result.failure("rules oracle reference schema: " + str(schema.errors[0]))
	print("RULES_ORACLE reference schema complete ms=", Time.get_ticks_msec() - started)
	var inputs := []
	for root: String in ["content/base", "tests/godot/fixtures/scenarios/pack"]:
		var item_started := Time.get_ticks_msec()
		print("RULES_ORACLE reference pack reading ", root)
		var pack := Files.read_pack_dir(root)
		print("RULES_ORACLE reference pack read ", root, " ms=", Time.get_ticks_msec() - item_started)
		if not pack.errors.is_empty():
			return Result.failure("rules oracle reference pack: " + str(pack.errors[0]))
		inputs.append(pack)
	var loaded_at := Time.get_ticks_msec()
	print("RULES_ORACLE reference packs validating")
	var loaded := Loader.load_packs(inputs, schema.defs)
	print("RULES_ORACLE reference packs validated ms=", Time.get_ticks_msec() - loaded_at)
	if not loaded.errors.is_empty():
		return Result.failure("rules oracle reference DB: " + str(loaded.errors[0]))
	var tables := {}
	for kind: String in Ids.CONTENT_KINDS:
		var table := {}
		for def: Dictionary in loaded.db.all(kind):
			table[def.id] = def
		tables[kind] = table
	var digest_started := Time.get_ticks_msec()
	print("RULES_ORACLE reference fingerprint computing")
	var serialized := Canonical.canonical_json(tables)
	print("RULES_ORACLE reference fingerprint computed ms=", Time.get_ticks_msec() - digest_started)
	if not Result.is_ok(serialized):
		return serialized
	return Result.success({"defs": tables, "sha256": serialized.value.sha256_text()})

static func databases(records: Array, reference: Dictionary) -> Dictionary:
	var dbs := []
	for record: Dictionary in records:
		var decoded := decode(record, [])
		if not Result.is_ok(decoded):
			return decoded
		var data: Dictionary = decoded.value
		var tables := {}
		for kind: String in Ids.CONTENT_KINDS:
			var table := {}
			if data.useBase:
				table = reference[kind].duplicate()
				for key: String in data.removed.get(kind, []):
					table.erase(key)
			else:
				for key: String in data.retained.get(kind, []):
					table[key] = reference[kind][key]
			table.merge(data.defs.get(kind, {}), true)
			tables[kind] = table
		var created := ContentDB.create_content_db(data.packs, data.registries, data.rules, tables)
		if not Result.is_ok(created):
			return created
		var db: Variant = created.value
		var order := []
		for kind: String in Ids.CONTENT_KINDS:
			order.append(db.ids(kind))
		var serialized := Canonical.canonical_json(order)
		if not Result.is_ok(serialized):
			return serialized
		if serialized.value.sha256_text() != data.get("idsSha256"):
			return Result.failure("rules oracle database %d original ID order mismatch" % dbs.size())
		dbs.append(db)
	return Result.success(dbs)

static func decode(value: Variant, dbs: Array) -> Dictionary:
	var decoded := Codec.decode(value)
	if not Result.is_ok(decoded):
		return decoded
	return _restore_domain(decoded.value, dbs)

static func _restore_domain(value: Variant, dbs: Array) -> Dictionary:
	if value is Array:
		for index: int in range(value.size()):
			var item := _restore_domain(value[index], dbs)
			if not Result.is_ok(item):
				return item
			value[index] = item.value
	elif value is Dictionary:
		match value.get("$rules"):
			"db":
				var index: int = value.index
				if index < 0 or index >= dbs.size():
					return Result.failure("invalid rules oracle DB index")
				return Result.success(dbs[index])
			"set":
				var items: Array = value.items
				value.clear()
				for child: Variant in items:
					var item := _restore_domain(child, dbs)
					if not Result.is_ok(item):
						return item
					value[item.value] = true
				return Result.success(value)
			null:
				for key: String in value:
					var item := _restore_domain(value[key], dbs)
					if not Result.is_ok(item):
						return item
					value[key] = item.value
			_:
				return Result.failure("invalid rules oracle domain marker")
	return Result.success(value)

static func first_diff(actual: Variant, expected: Variant, path: String = "$") -> String:
	return _first_diff(actual, expected, path, {})

static func _first_diff(actual: Variant, expected: Variant, path: String, seen: Dictionary) -> String:
	if actual is Dictionary and expected is Dictionary:
		var identity: Variant = _compare_identity(actual, expected, path, seen)
		if identity is String:
			return identity
		if identity:
			return ""
		for key: String in expected:
			if not actual.has(key):
				return path + "." + key + " missing"
			var diff := _first_diff(actual[key], expected[key], path + "." + key, seen)
			if not diff.is_empty():
				return diff
		for key: Variant in actual:
			if not key is String:
				return "%s.%s key is not String" % [path, key]
			if not expected.has(key):
				return path + "." + key + " extra"
		return ""
	if actual is Array and expected is Array:
		if actual.size() != expected.size():
			return "%s length %d != %d" % [path, actual.size(), expected.size()]
		var identity: Variant = _compare_identity(actual, expected, path, seen)
		if identity is String:
			return identity
		if identity:
			return ""
		for index: int in range(actual.size()):
			var diff := _first_diff(actual[index], expected[index], "%s[%d]" % [path, index], seen)
			if not diff.is_empty():
				return diff
		return ""
	if (actual is float or actual is int) and (expected is float or expected is int):
		if _same_number(actual, expected):
			return ""
	elif typeof(actual) == typeof(expected) and actual == expected:
		return ""
	return "%s actual %s expected %s" % [path, _print(actual), _print(expected)]

static func _compare_identity(actual: Variant, expected: Variant, path: String, seen: Dictionary) -> Variant:
	var bucket := Vector2i(typeof(actual), expected.size())
	if not seen.has(bucket):
		seen[bucket] = []
	var entries: Array = seen[bucket]
	for entry: Dictionary in entries:
		var same_actual := is_same(actual, entry.actual)
		var same_expected := is_same(expected, entry.expected)
		if same_actual and same_expected:
			return true
		if same_expected:
			return "%s missing expected alias to %s" % [path, entry.path]
		if same_actual:
			return "%s unexpected alias to %s" % [path, entry.path]
	entries.append({"actual": actual, "expected": expected, "path": path})
	return false

static func _same_number(actual: Variant, expected: Variant) -> bool:
	if actual is int and expected is int:
		return actual == expected
	if actual is float and expected is float:
		if is_nan(actual) and is_nan(expected):
			return true
		return actual == expected and (actual != 0.0 or _negative_zero(actual) == _negative_zero(expected))
	var floating: float = actual if actual is float else expected
	var integer: int = actual if actual is int else expected
	if not is_finite(floating) or floating < -9223372036854775808.0 or floating >= 9223372036854775808.0:
		return false
	return floating == float(integer) and int(floating) == integer and not (floating == 0.0 and _negative_zero(floating))

static func _negative_zero(value: Variant) -> bool:
	return value is float and (PackedFloat64Array([value]).to_byte_array()[7] & 0x80) != 0

static func _print(value: Variant) -> String:
	if value is float:
		var bytes := PackedFloat64Array([value]).to_byte_array()
		return "%s (0x%s)" % [str(value), bytes.hex_encode()]
	if Undefined.is_undefined(value):
		return "undefined"
	return str(value).left(160)
