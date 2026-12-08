extends RefCounted

const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const JsJson = preload("res://game/core/js_json.gd")
const Ids = preload("res://game/core/ids.gd")
const EventLog = preload("res://game/core/eventlog.gd")
const Clone = preload("res://game/core/clone_state.gd")
const ContentFiles = preload("res://game/platform/content_files.gd")
const Scenario = preload("res://game/sim/scenario.gd")
const Replay = preload("res://game/sim/replay.gd")
const Codec = preload("res://game/sim/save_codec.gd")
const Shape = preload("res://game/sim/save_shape.gd")


static func pack_hash(db: Variant, pack_id: String) -> Dictionary:
	var index: int = db.packs.find_custom(func(pack: Dictionary) -> bool: return pack.id == pack_id)
	if index < 0:
		return Result.failure("未知內容包：" + pack_id)
	var defs: Dictionary = {}
	for kind in Ids.CONTENT_KINDS:
		defs[kind] = db.all(kind).filter(func(def: Dictionary) -> bool: return def.id.begins_with(pack_id + ":"))
	var encoded := EventLog.canonical_json({"pack": db.packs[index], "defs": defs, "rules": db.rules, "registries": db.registries})
	if not Result.is_ok(encoded):
		return encoded
	return Result.success(EventLog.fnv1a64(encoded.value))


static func create_save(db: Variant, data: Dictionary) -> Dictionary:
	var packs: Array = []
	for pack in db.packs:
		var hashed := pack_hash(db, pack.id)
		if not Result.is_ok(hashed):
			return hashed
		packs.append({"id": pack.id, "version": pack.version, "hash": hashed.value})
	var copied := Clone.clone_value(data)
	if not Result.is_ok(copied):
		return copied
	var save: Dictionary = {"version": 1, "contentPacks": packs}
	save.merge(copied.value, true)
	return Result.success(save)


static func serialize_save(save: Variant) -> Dictionary:
	if not Shape.valid(save):
		return Result.failure("存檔形狀或 version 不合")
	var encoded := Codec.encode(save)
	if not Result.is_ok(encoded):
		return encoded
	return JsJson.stringify(encoded.value)


static func parse_save(source: String) -> Dictionary:
	var parsed := ContentFiles.parse_json(source)
	if not Result.is_ok(parsed):
		return parsed
	var decoded := Codec.decode(parsed.value)
	if not Result.is_ok(decoded):
		return decoded
	if not Shape.valid(decoded.value):
		return Result.failure("存檔形狀或 version 不合")
	return decoded


static func load_save(db: Variant, save: Variant, opts: Dictionary = {}) -> Dictionary:
	if not Shape.valid(save):
		return Result.failure("存檔形狀或 version 不合")
	var has_snapshot: bool = save.has("snapshot") and not Undefined.is_undefined(save.snapshot)
	var mismatch: bool = db.packs.size() != save.contentPacks.size()
	if not mismatch:
		for index in range(db.packs.size()):
			var actual: Dictionary = db.packs[index]
			var expected: Dictionary = save.contentPacks[index]
			if actual.id != expected.id or actual.version != expected.version:
				mismatch = true
				break
			var hashed := pack_hash(db, expected.id)
			if not Result.is_ok(hashed):
				return hashed
			if hashed.value != expected.hash:
				mismatch = true
				break
	if mismatch:
		if not has_snapshot:
			return Result.failure("內容包版本／hash 不符且無 snapshot")
		return _load_snapshot(save.snapshot, ["內容包版本／hash 不符；以 snapshot 載入，未驗證重播。"])
	if has_snapshot and not opts.get("verifySnapshot", false):
		return _load_snapshot(save.snapshot, [])
	var setup: Variant = save.get("setup", Undefined.value())
	if Undefined.is_undefined(setup):
		if not save.scenario:
			return Result.failure("重播需要 setup 或 scenario")
		var sim := Scenario.scenario_to_setup(db, save.scenario, save.seed)
		if not Result.is_ok(sim):
			return sim
		setup = sim.value.setup
	var replayed := Replay.replay(db, setup, save.seed, save.commands)
	if not Result.is_ok(replayed):
		return replayed
	if has_snapshot:
		var replayed_text := _canonical_snapshot(replayed.value)
		if not Result.is_ok(replayed_text):
			return replayed_text
		var saved_text := _canonical_snapshot(save.snapshot)
		if not Result.is_ok(saved_text):
			return saved_text
		if replayed_text.value != saved_text.value:
			return Result.failure("snapshot 與重播狀態不符")
	return Result.success({"state": replayed.value, "warnings": []})


static func _load_snapshot(snapshot: Dictionary, warnings: Array) -> Dictionary:
	var copied := Clone.clone_value(snapshot)
	if not Result.is_ok(copied):
		return copied
	return Result.success({"state": copied.value, "warnings": warnings})


static func _canonical_snapshot(snapshot: Dictionary) -> Dictionary:
	var encoded := Codec.encode(snapshot)
	if not Result.is_ok(encoded):
		return encoded
	return EventLog.canonical_json(encoded.value)
