extends RefCounted

const Oracle = preload("res://tests/godot/sim/oracle.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Files = preload("res://game/platform/content_files.gd")
const Loader = preload("res://game/content/loader.gd")
const ScenarioSpec = preload("res://tests/godot/sim/scenario_spec.gd")
const TraceSpec = preload("res://tests/godot/sim/trace_spec.gd")
const Regressions = preload("res://tests/godot/sim/regressions_spec.gd")
const Tools = preload("res://tests/godot/sim/tools_spec.gd")
const Invariants = preload("res://tests/godot/sim/invariants_spec.gd")
const SessionSpec = preload("res://tests/godot/sim/session_spec.gd")

const GROUPS := ["golden", "traces", "scenario", "session", "tools", "invariants"]
const TRACES := ["trace-ai", "trace-mixed", "trace-formal", "trace-ai-run", "trace-formal-run", "trace-ai-save"]
const SESSIONS := ["session-edges", "session-queries", "session-tail", "session-seeds", "session-knowledge", "session-scripted"]
const TOOL_CASES := ["tools-save", "tools-probe", "tools-defense"]
const SCENARIOS := ["scenario-dynamic", "scenario-allies", "scenario-loadout", "scenario-terrain"]


static func run(t: Variant, selected: Array = []) -> bool:
	var groups := selected
	if groups.is_empty():
		groups = Array(OS.get_cmdline_user_args()).filter(func(arg: String) -> bool:
			return arg == "trace-ai-profile" or arg in GROUPS or arg in SCENARIOS or arg in TRACES \
				or arg in SESSIONS or arg in TOOL_CASES or arg in TraceSpec.GOLDENS)
	var wants_goldens := groups.is_empty() or groups.any(func(option: String) -> bool:
		return option == "golden" or option in TraceSpec.GOLDENS)
	var wants_base := groups.is_empty() or groups.any(func(option: String) -> bool:
		return option != "golden" and option not in TraceSpec.GOLDENS)
	print("SIM_CONTENT begin schema and base files")
	var schema := Files.read_schema_defs()
	var raw_base := Files.read_pack_dir("content/base")
	var reading_errors: Array = schema.errors + raw_base.errors
	t.eq(reading_errors, [], "sim content source files")
	print("SIM_CONTENT end schema and base files errors=", reading_errors.size())
	if not reading_errors.is_empty():
		return false
	var base: Dictionary = {}
	if wants_base:
		base = _content(t, [raw_base], schema.defs, "base")
		if not base.errors.is_empty():
			return false
	var golden: Dictionary = {}
	if wants_goldens or _selected(groups, "scenario", "scenario-terrain"):
		var raw_golden := Files.read_pack_dir("tests/godot/fixtures/scenarios/pack")
		t.eq(raw_golden.errors, [], "sim golden pack files")
		if not raw_golden.errors.is_empty():
			return false
		golden = _content(t, [raw_base, raw_golden], schema.defs, "golden")
		if not golden.errors.is_empty():
			return false
	t.eq(Oracle.first_diff([Undefined.value()], [Undefined.value()]), "", "oracle matches undefined array entries")
	t.ok(Oracle.first_diff([Undefined.value()], [null]).begins_with("$[0]"), "oracle distinguishes undefined array entry and null")
	t.eq(Oracle.first_diff({"x": Undefined.value()}, {"x": Undefined.value()}), "", "oracle matches own undefined keys")
	t.ok(Oracle.first_diff({"x": Undefined.value()}, {"x": null}).begins_with("$.x"), "oracle distinguishes own undefined and null")
	t.eq(Oracle.first_diff({"x": Undefined.value()}, {}), "$.x 多出", "oracle detects extra undefined key")
	t.eq(Oracle.first_diff({}, {"x": Undefined.value()}), "$.x 遺漏", "oracle detects missing undefined key")
	t.eq(Oracle.first_diff(0, 0.0), "", "oracle accepts int and float zero")
	var zero_bits := PackedByteArray()
	zero_bits.resize(8)
	zero_bits.encode_u32(4, 0x80000000)
	var minus_zero := zero_bits.decode_double(0)
	t.ok(not Oracle.first_diff(minus_zero, 0.0).is_empty(), "oracle distinguishes negative zero")
	t.eq(Oracle.first_diff(minus_zero, minus_zero), "", "oracle matches negative zero values")
	t.eq(Oracle.first_diff(NAN, NAN), "", "oracle matches NaN values")
	t.ok(not Oracle.first_diff(9007199254740993, 9007199254740992.0).is_empty(), "oracle does not round int up to binary64")
	t.ok(not Oracle.first_diff(9007199254740993, 9007199254740992).is_empty(), "oracle exact integer comparison")
	t.ok(not Oracle.first_diff(9223372036854775807, 9223372036854775808.0).is_empty(), "oracle positive int64 bound")
	var good := true
	for id in TraceSpec.GOLDENS:
		if _selected(groups, "golden", id) and not _case(t, id, TraceSpec.golden, [t, golden.db, id]):
			good = false
	for mode: String in ["ai", "mixed", "formal"]:
		var label: String = "trace-" + mode
		if _selected(groups, "traces", label) and not _case(t, label, TraceSpec.session_trace, [t, base.db, mode]):
			good = false
	for mode: String in ["ai", "formal"]:
		var label: String = "trace-" + mode + "-run"
		if _selected(groups, "traces", label) and not _case(t, label, TraceSpec.run_trace, [t, base.db, mode]):
			good = false
	if _selected(groups, "traces", "trace-ai-save"):
		good = _case(t, "trace-ai-save", TraceSpec.save_trace, [t, base.db]) and good
	if "trace-ai-profile" in groups:
		var profile_steps := _profile_step_count()
		print("SIM_DIAGNOSTIC begin trace-ai profile_steps=", profile_steps)
		var profiled := TraceSpec.session_trace(t, base.db, "ai", profile_steps)
		print("SIM_DIAGNOSTIC end trace-ai matched_prefix=", profiled)
		good = profiled and good
	if _selected(groups, "scenario", "scenario-dynamic"):
		good = _case(t, "scenario-dynamic", ScenarioSpec.dynamic_setup, [t, base.db]) and good
	if _selected(groups, "scenario", "scenario-allies"):
		good = _case(t, "scenario-allies", ScenarioSpec.allied_objectives, [t, base.db]) and good
	if _selected(groups, "scenario", "scenario-loadout"):
		good = _case(t, "scenario-loadout", Regressions.loadout, [t, base.db, raw_base, schema.defs]) and good
	if _selected(groups, "scenario", "scenario-terrain"):
		good = _case(t, "scenario-terrain", ScenarioSpec.terrain_and_weapons, [t, base.db, golden.db]) and good
	var session_cases: Array[Callable] = [SessionSpec.session_edges, SessionSpec.queries, SessionSpec.script_and_tail,
		SessionSpec.seed_difference, SessionSpec.knowledge_lifecycle, Regressions.scripted_control]
	for index in range(SESSIONS.size()):
		if _selected(groups, "session", SESSIONS[index]):
			good = _case(t, SESSIONS[index], session_cases[index], [t, base.db]) and good
	var tool_cases: Array[Callable] = [Tools.save_edges, Tools.probe_and_cli, Regressions.defense_save]
	for index in range(TOOL_CASES.size()):
		if _selected(groups, "tools", TOOL_CASES[index]):
			good = _case(t, TOOL_CASES[index], tool_cases[index], [t, base.db]) and good
	if groups.is_empty() or "invariants" in groups:
		good = _case(t, "invariants", Invariants.run, [t, base.db]) and good
	return good


static func _profile_step_count() -> int:
	var flag := "--sim-profile-steps="
	var options := Array(OS.get_cmdline_user_args()).filter(func(arg: String) -> bool: return arg.begins_with(flag))
	if options.is_empty():
		return 31
	var text: String = options[0].trim_prefix(flag)
	return text.to_int() if options.size() == 1 and text.is_valid_int() and text.to_int() > 0 else -1


static func _selected(groups: Array, group: String, label: String) -> bool:
	return groups.is_empty() or group in groups or label in groups


static func _content(t: Variant, packs: Array, schema_defs: Dictionary, label: String) -> Dictionary:
	print("SIM_CONTENT begin ", label)
	var loaded := Loader.load_packs(packs, schema_defs)
	t.eq(loaded.errors, [], "sim content " + label)
	print("SIM_CONTENT end ", label, " errors=", loaded.errors.size())
	return loaded


static func _case(t: Variant, label: String, callback: Callable, args: Array) -> bool:
	print("SIM_CASE begin ", label)
	var passed: int = t.passed
	var failed: int = t.failed
	var ok: Variant = callback.callv(args)
	print("SIM_CASE end ", label, " assertions=", t.passed - passed, " failed=", t.failed - failed, " completed=", ok == true)
	return ok == true and t.failed == failed
