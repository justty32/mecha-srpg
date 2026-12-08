extends SceneTree
const Files = preload("res://game/platform/content_files.gd")
const Clock = preload("res://game/ops/state/clock.gd")
const Omens = preload("res://game/ops/state/omens.gd")
const Lords = preload("res://game/ops/world/lords.gd")
const Numbers = preload("res://game/core/number_text.gd")
const Support = preload("res://tests/godot/test_support.gd")
const JsValue = preload("res://game/core/js_value.gd")
const Result = preload("res://game/core/result.gd")
const Health = preload("res://game/ops/sim/health.gd")

class RawWorld extends RefCounted:
	var omens: Array = []
	var lane: Dictionary = {}
	func all(kind: String) -> Array: return omens if kind == "omen" else []
	func require_def(kind: String, _id: String) -> Dictionary:
		return Result.success(lane) if kind == "lane" else Result.failure("unexpected probe kind " + kind)

func _initialize() -> void:
	var t: RefCounted = Support.new()
	var verify: bool = "--verify-fix" in OS.get_cmdline_user_args()
	var zero_bits := PackedByteArray([0, 0, 0, 0, 0, 0, 0, 128])
	var negative_zero: float = zero_bits.decode_double(0)
	var separate_a := {"x": 1}; var separate_b := {"x": 1}
	for row: Array in [
		["int in float", 1, [1.0], true], ["float in int", 1.0, [1], true],
		["NaN", NAN, [NAN], true], ["signed zero", negative_zero, [0.0], true],
		["boolean distinct", true, [1], false], ["string distinct", "1", [1], false],
		["wide integer distinct", 9007199254740993, [float(9007199254740992)], false],
		["separate object identity", separate_a, [separate_b], false],
		["same object identity", separate_a, [separate_a], true]
	]:
		var actual: bool = row[1] in row[2]
		print("INCLUDES_PROBE ", row[0], " actual=", actual, " JS_expected=", row[3], " value_type=", typeof(row[1]), " member_type=", typeof(row[2][0]))
		# 此 probe 保留預期紅燈，診斷 Godot membership 與來源 JS includes 的差異。
		t.eq(JsValue.includes(row[2], row[1]) if verify else actual, row[3], "source SameValueZero " + row[0])
	print("INCLUDES_EQUAL int_float=", 1 == 1.0)
	var cal := Files.read_json("res://content/base/world/calendar.json")
	var action := Files.read_json("res://content/base/world/actions/wanchao-script.json")
	t.ok(cal.ok and action.ok, "read original calendar and lord script JSON")
	if not cal.ok or not action.ok: _finish(t); return
	var world := RawWorld.new()
	for name: String in DirAccess.get_files_at("res://content/base/world/omens"):
		if not name.ends_with(".json"): continue
		var parsed := Files.read_json("res://content/base/world/omens/" + name)
		t.ok(parsed.ok, "read original omen " + name)
		if not parsed.ok: _finish(t); return
		world.omens.append(parsed.value)
	print("CALENDAR_RAW spring=", cal.value.spring, " types=", cal.value.spring.map(func(value: Variant) -> int: return typeof(value)))
	for row: Array in [[0, "spring", "spring"], [6, "neap", "slack"], [14, "spring", "spring"], [20, "neap", "slack"]]:
		var sky := Clock.sky_at(row[0], cal.value, world.omens)
		t.ok(sky.ok, "raw source calendar sky")
		if not sky.ok: continue
		print("CALENDAR_SKY day=", row[0], " clock=", sky.value.clock)
		t.eq(sky.value.clock.phase, row[1], "raw JSON phase day " + str(row[0]))
		t.eq(sky.value.clock.stage, row[2], "raw JSON stage day " + str(row[0]))
	var candidates := Lords.northward_candidates({"world": world}, action.value.lordScript, cal.value)
	t.ok(candidates.ok, "raw source northward query")
	if candidates.ok:
		print("CALENDAR_CANDIDATES count=", candidates.value.size(), " values=", candidates.value)
		t.ok(not candidates.value.is_empty(), "real lord has northward candidates")
		t.ok(490 in candidates.value, "recorded source seed7 northward day490 is candidate")
	var number: float = Numbers.number("12")
	print("HEALTH_MEMBERSHIP value=", number, " type=", typeof(number), " actual=", number in [12, 24])
	if verify:
		for args: Array in [["--months", "12", "--seed", "2", "--policy", "bad"], ["--months", "24.0", "--seed", "0x3", "--policy", "bad"]]:
			t.eq(Health.main(args), {"ok": false, "error": "invalid option: --policy bad"}, "health accepts original Number inputs before later invalid policy")
		_lane_cases(t)
	else: t.eq(number in [12, 24], true, "health Number argument supported month")
	_finish(t)

func _lane_cases(t: RefCounted) -> void:
	var lane := Files.parse_json('{"id":"base:lane/test","departDays":[1,15],"days":3,"fuelPerDay":0}')
	t.ok(lane.ok, "original lane shape parsed through product JSON")
	if not lane.ok: return
	var world := RawWorld.new(); world.lane = lane.value
	var daily: GDScript = load("res://game/ops/world/move_daily.gd")
	for dom: int in [1, 2, 15]:
		var events: Array = []
		var ctx := {"world": world, "emit": func(type: String, payload: Dictionary) -> Dictionary:
			events.append({"type": type, "payload": payload}); return Result.success(null)}
		var state := {"clock": {"day": dom - 1, "dom": dom}, "flags": {}, "ship": {"fuel": {"cur": 0}, "mpCarry": 5}, "ledger": {"balances": {"stock:fuel": 0}}}
		var path: Dictionary = {}; var leg := {"lane": {"id": "base:lane/test"}}
		var moved: Dictionary = daily.call("_lane", state, ctx, path, leg)
		t.ok(moved.ok, "lane departure day query " + str(dom))
		t.eq(path.has("lane"), dom != 2, "JSON departure days match native integer dom " + str(dom))
		if dom != 2:
			t.eq(path.get("lane", {}).get("daysLeft"), 2, "departing lane advances one day")
			t.eq(events, [], "departure day does not wait")
		else:
			t.eq(events, [{"type": "Waiting", "payload": {"lane": "base:lane/test"}}], "nondeparture day waits unchanged")

func _finish(t: RefCounted) -> void:
	print("RESULT ", t.passed, " passed, ", t.failed, " failed")
	quit(1 if t.failed else 0)
