extends RefCounted

const Value = preload("res://tests/godot/rules/oracle_value.gd")
const State = preload("res://game/rules/state.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Native = preload("res://tests/godot/rules/native_edges.gd")
const Perf = preload("res://tests/godot/rules/perf_supplement.gd")
const Files = preload("res://game/platform/content_files.gd")
const AURA_ORDER_SHARD := "aura-order"

const SHARDS = [
	"aim", "attack", "battlefield", "command", "conduct", "contribs", "control", "defense", "effects",
	"flow", "hooks", "injury", "layers", "monster-def", "morale", "movement", "objectives",
	"part-hits", "perf", "pools", "regress", "repel", "resistance", "state", "tether", "turn", "will",
]

static func run(t: Variant) -> bool:
	print("RULES_REGISTRY starting")
	Hooks.ensure_registered()
	print("RULES_REGISTRY ready")
	var selected := _selected()
	for name: String in selected:
		if name not in ["native", AURA_ORDER_SHARD] and name not in SHARDS:
			t.ok(false, "unknown rules oracle shard " + name)
	var include_native := selected.is_empty() or "native" in selected
	var include_perf := selected.is_empty() or "perf" in selected
	if include_native and not include_perf:
		var pack := Files.load_content_dirs(["content/base"])
		t.eq(pack.errors, [], "native base content")
		if pack.errors.is_empty():
			_native(t, pack.db)
	var cases := 0
	var reference: Dictionary = {}
	for name: String in SHARDS + [AURA_ORDER_SHARD]:
		if not selected.is_empty() and name not in selected:
			continue
		if reference.is_empty():
			var loaded := Value.load_reference()
			t.ok(Result.is_ok(loaded), "rules oracle load reference content")
			if not Result.is_ok(loaded):
				printerr(loaded.error)
				Hooks._activate_modules(Hooks.REGISTRATION_ORDER)
				return true
			reference = loaded.value
		var failed_before: int = t.failed
		var replayed := _shard(t, name + ".json.gz", reference)
		if name == AURA_ORDER_SHARD:
			t.eq(replayed.cases, 1, "aura order supplementary source case replayed")
		else:
			cases += replayed.cases
		print("RULES_ORACLE shard END %s.json.gz cases=%d calls=%d failed=%d" % [
			name, replayed.cases, replayed.calls, t.failed - failed_before])
		if name == "perf" and replayed.has("baseDb"):
			Hooks._activate_modules(Hooks.REGISTRATION_ORDER)
			var failed_perf: int = t.failed
			Perf.run_cases(t, replayed.baseDb)
			print("RULES_PERF_SUPPLEMENT END failed=", t.failed - failed_perf)
			if include_native:
				_native(t, replayed.baseDb)
	if selected.is_empty():
		t.eq(cases, 173, "source rules cases replayed")
	Hooks._activate_modules(Hooks.REGISTRATION_ORDER)
	return true

static func _native(t: Variant, base_db: Variant) -> void:
	Hooks._activate_modules(Hooks.REGISTRATION_ORDER)
	var failed: int = t.failed
	Native.run(t, base_db)
	print("RULES_SOURCE_CALLBACKS END failed=", t.failed - failed)

static func _selected() -> Array:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--rules-oracle="):
			return Array(arg.trim_prefix("--rules-oracle=").split(",", false))
	return []

static func _method(name: String) -> String:
	if name == "signal":
		return "dispatch_signal"
	var snake := ""
	for character: String in name:
		snake += "_" + character.to_lower() if character != character.to_lower() else character
	return snake

static func _module(name: String) -> Variant:
	if name == "core:clone_state":
		return Clone
	return load("res://game/rules/" + name + ".gd")

static func _call(call: Dictionary, args: Array, modules: Dictionary) -> Variant:
	var adapted := args.duplicate()
	for index: int in range(adapted.size()):
		if Undefined.is_undefined(adapted[index]):
			adapted[index] = null
	var original_db: Variant = null
	if call.has("lookups"):
		var overrides: Array = call.lookups
		if adapted[0] is Dictionary and adapted[0].has("db"):
			original_db = adapted[0].db
			adapted[0]["db"] = Value.LookupOverlay.new(original_db, overrides)
		else:
			adapted[0] = Value.LookupOverlay.new(adapted[0], overrides)
	var actual: Variant = _invoke(call, adapted, modules)
	if original_db != null:
		adapted[0]["db"] = original_db
	return actual

static func _invoke(call: Dictionary, args: Array, modules: Dictionary) -> Variant:
	var operation: String = call.operation
	if operation == "evalCtxRef" or operation == "evalCtxHasTag":
		var evaluation := State.eval_ctx_for(args[0], args[1], args[2])
		return evaluation["ref" if operation == "evalCtxRef" else "hasTag"].call(args[3])
	if not modules.has(call.module):
		modules[call.module] = _module(call.module)
	var script: Variant = modules[call.module]
	var method := _method(operation)
	if operation == "emit" and args.size() > 2 and args[2] == null:
		args[2] = {}
	return script.callv(method, args)

static func _rng_in(value: Variant) -> Variant:
	if not value is Dictionary:
		return null
	for key: String in ["s", "state", "value"]:
		if value.get(key) is Dictionary:
			var rng: Variant = value[key].get("rng")
			if rng != null:
				return rng
	return value.get("rng")

static func _rng_detail(call: Dictionary, args: Array, actual: Variant, before: Variant) -> String:
	var output: Dictionary = call.output
	var expected: Variant = output.get("state", output.get("result"))
	var actual_live: Variant = _rng_in(args[0]) if not args.is_empty() and output.has("state") else _rng_in(actual)
	var message := " | RNG before=%s after=%s expected=%s" % [str(before), str(actual_live), str(_rng_in(expected))]
	if call.operation == "previewCommand":
		message += " projection=%s expectedProjection=%s" % [str(_rng_in(actual)), str(_rng_in(output.result))]
	return message

static func _assert_call(t: Variant, encoded: Dictionary, dbs: Array, modules: Dictionary, prefix: String) -> bool:
	var call := encoded.duplicate()
	var context: String = prefix + " " + str(call.operation)
	for key: String in ["args", "output", "lookups"]:
		if not call.has(key):
			continue
		var converted := Value.decode(call[key], dbs)
		if not Result.is_ok(converted):
			t.ok(false, context + " " + key + " codec error " + converted.error)
			return false
		call[key] = converted.value
	var args: Array = call.args
	var registered: Array = call.registered
	if modules.get("__registry") != registered:
		Hooks._activate_modules(registered)
		modules["__registry"] = registered
	var before: Variant = _rng_in(args[0]) if not args.is_empty() else null
	if before is Dictionary:
		before = before.duplicate()
	var actual: Variant = _call(call, args, modules)
	var expected: Dictionary = call.output
	var after := {"args": args}
	if expected.has("state"):
		after["state"] = args[0].s if args[0].has("s") else args[0]
	if call.has("error"):
		var message: String = actual.get("error", "") if State.failed(actual) else ""
		var difference := Value.first_diff(after, expected)
		if message != call.error or not difference.is_empty():
			context += _rng_detail(call, args, actual, before)
		t.eq(message, call.error, context + " error")
		t.eq(difference, "", context + " state at error")
		return message == call.error and difference.is_empty()
	if State.failed(actual):
		t.ok(false, context + " unexpected error " + actual.error + _rng_detail(call, args, actual, before))
		return false
	if call.operation in ["createBattle", "startBattle"]:
		if not Result.is_ok(actual):
			t.ok(false, context + " success Result" + _rng_detail(call, args, actual, before))
			return false
		actual = actual.value
	elif call.operation == "evalCtxRef" and Result.is_ok(actual):
		actual = actual.value
	if Undefined.is_undefined(expected.result):
		expected["result"] = null
	after["result"] = actual
	var mismatch := Value.first_diff(after, expected)
	if mismatch.is_empty() and call.has("keys"):
		mismatch = Value.first_diff(actual.keys(), call.keys, "$keys")
	t.eq(mismatch, "", context if mismatch.is_empty() else context + _rng_detail(call, args, actual, before))
	return mismatch.is_empty()

static func _shard(t: Variant, name: String, reference: Dictionary) -> Dictionary:
	var progress := {"cases": 0, "calls": 0}
	print("RULES_ORACLE shard ", name)
	var loaded := Value.load_shard(name)
	if not Result.is_ok(loaded):
		t.ok(false, loaded.error)
		return progress
	var shard: Dictionary = loaded.value
	t.eq(reference.sha256, shard.referenceSha256, shard.source + " reference content fingerprint")
	if reference.sha256 != shard.referenceSha256:
		return progress
	var reconstructed := Value.databases(shard.databases, reference.defs)
	t.ok(Result.is_ok(reconstructed), shard.source + " reconstruct fixture DB with original ID order")
	if not Result.is_ok(reconstructed):
		printerr(reconstructed.error)
		return progress
	var dbs: Array = reconstructed.value
	if name == "perf.json.gz":
		t.eq(dbs.size(), 1, "perf source provides one shared base DB")
		if dbs.size() == 1:
			progress["baseDb"] = dbs[0]
	var modules := {}
	_run_chunk(t, shard, dbs, modules, progress)
	for continuation: String in shard.get("continuations", []):
		var next := Value.load_shard(continuation)
		t.ok(Result.is_ok(next), "read rules oracle " + continuation)
		if Result.is_ok(next):
			t.eq(next.value.referenceSha256, reference.sha256, continuation + " reference content fingerprint")
			if next.value.referenceSha256 == reference.sha256:
				_run_chunk(t, next.value, dbs, modules, progress)
	return progress

static func _run_chunk(t: Variant, shard: Dictionary, dbs: Array, modules: Dictionary, progress: Dictionary) -> void:
	for row: Dictionary in shard.cases:
		if row.name != "(setup)" and not row.get("continuation", false):
			progress["cases"] += 1
		t.ok(not row.calls.is_empty(), "%s %s records calls" % [shard.source, row.name])
		var prefix := "%s %s" % [shard.source, row.name]
		print("RULES_ORACLE case ", prefix, " calls=", row.calls.size())
		for index: int in range(row.calls.size()):
			progress["calls"] += 1
			var location := "%s call #%d" % [prefix, int(row.get("callOffset", 0)) + index + 1]
			if not _assert_call(t, row.calls[index], dbs, modules, location):
				break
