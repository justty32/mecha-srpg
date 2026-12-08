extends RefCounted
const Result=preload("res://game/core/result.gd")
const Canonical=preload("res://game/core/canonical_json.gd")
const Json=preload("res://game/core/js_json.gd")
const Files=preload("res://game/platform/content_files.gd")
const Verbs=preload("res://game/ops/text/verbs.gd")

static func campaign_hash(value: Variant) -> Dictionary:
	var encoded:=Canonical.canonical_json(value)
	return Result.success(Canonical.fnv1a64(encoded.value)) if Result.is_ok(encoded) else encoded

static func create_campaign_blob(start: String,seed: Variant,commands: Array,state: Dictionary) -> Dictionary:
	var encoded:=Json.stringify(commands)
	if not Result.is_ok(encoded): return encoded
	var normalized:=Files.parse_json(encoded.value)
	if not Result.is_ok(normalized): return normalized
	var hash:=campaign_hash(state)
	if not Result.is_ok(hash): return hash
	return Result.success({"start":start,"seed":seed,"commands":normalized.value,"snapshotHash":hash.value})

static func serialize_campaign(blob: Dictionary) -> Dictionary: return Json.stringify(blob)

static func _hex(value: Variant) -> bool:
	return value is String and RegEx.create_from_string("^[0-9a-f]{16}$").search(value)!=null

static func parse_campaign(source: String) -> Dictionary:
	var parsed:=Files.parse_json(source)
	if not Result.is_ok(parsed): return parsed
	var blob: Variant=parsed.value
	if not blob is Dictionary or not blob.get("start") is String or blob.start.is_empty() or not load("res://game/ops/time/tick.gd").safe_integer(blob.get("seed")) or blob.seed<0 or not blob.get("commands") is Array or not _hex(blob.get("snapshotHash")): return Result.failure("invalid-campaign-blob")
	for cmd: Variant in blob.commands:
		if not cmd is Dictionary or not Verbs.VERBS.any(func(v: Dictionary) -> bool: return v.v==cmd.get("v")): return Result.failure("invalid-campaign-blob")
		if not cmd.has("battle"): continue
		var b: Variant=cmd.battle
		if cmd.v!="sortie" or not b is Dictionary or not b.get("sortie") is Dictionary or not b.sortie.get("id") is String or not b.get("outcome") is Dictionary or not b.outcome.get("ok") is bool or not b.outcome.ok and not b.outcome.get("error") is String or not b.get("rng") is Dictionary or not _hex(b.rng.get("state")) or not _hex(b.rng.get("inc")) or not load("res://game/ops/time/tick.gd").safe_integer(b.get("effectCounter")) or b.effectCounter<0: return Result.failure("invalid-campaign-battle-record")
		if b.has("result"):
			var result: Variant=b.result
			if not result is Dictionary or not result.get("units") is Array or not result.get("persons") is Array or not result.get("loot") is Array or not result.get("log") is Dictionary or not result.log.get("hash") is String or result.has("events") and not result.events is Array: return Result.failure("invalid-campaign-battle-record")
	return Result.success(blob)

static func load_campaign(db: Variant,world: Variant,input: Variant,battle: Variant=null,cache_options: Dictionary={}) -> Dictionary:
	var source: Variant=input
	if not input is String:
		var encoded:=serialize_campaign(input)
		if not Result.is_ok(encoded): return encoded
		source=encoded.value
	var blob:=parse_campaign(source)
	if not Result.is_ok(blob): return blob
	var state: Dictionary=load("res://game/ops/sim/replay.gd").replay_campaign(db,world,blob.value.start,blob.value.seed,blob.value.commands,battle,cache_options)
	if not Result.is_ok(state): return state
	var owned: bool=cache_options.get("stateCacheOwnership","auto")!="retain"
	var rebuilt: Dictionary=load("res://game/ops/world/blight.gd").rebuild_blight_index(state.value)
	if not Result.is_ok(rebuilt):
		if owned: load("res://game/ops/world/actors.gd").forget_state_cache(state.value,world)
		return rebuilt
	var hash:=campaign_hash(state.value)
	if not Result.is_ok(hash):
		if owned: load("res://game/ops/world/actors.gd").forget_state_cache(state.value,world)
		return hash
	if hash.value!=blob.value.snapshotHash:
		if owned: load("res://game/ops/world/actors.gd").forget_state_cache(state.value,world)
		return Result.failure("snapshot-hash-mismatch")
	return state
