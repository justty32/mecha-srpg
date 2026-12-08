extends RefCounted
const Fixture = preload("res://tests/godot/ops/world/presence_fixture.gd")
const Rules = preload("res://game/rules/index.gd")
const Save = preload("res://game/sim/save.gd")
const Replay = preload("res://game/sim/replay.gd")
const EventLog = preload("res://game/core/eventlog.gd")
const Files = preload("res://game/platform/content_files.gd")
const Json = preload("res://game/core/js_json.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")

static func _wire(db: RefCounted, setup: Dictionary, state: Dictionary, commands: Array) -> Dictionary:
	var created := Save.create_save(db, {"scenario": null, "seed": 1, "commands": commands, "setup": setup, "snapshot": state})
	return Save.serialize_save(created.value) if created.ok else created

static func _restore(db: RefCounted, wire: String) -> Dictionary:
	var parsed := Save.parse_save(wire)
	return Save.load_save(db, parsed.value, {"verifySnapshot": true}) if parsed.ok else parsed

static func run(t: RefCounted, db: RefCounted) -> bool:
	var prepared := Fixture.create(db, true)
	if not Fixture.no_error(t, prepared, "presence save original fixture"): return false
	var ctx: Dictionary = prepared.value.ctx
	var commands: Array = [{"kind": "engagePresence", "actor": "p", "target": "lord"}]
	t.eq(Rules.try_command(ctx, commands[0]).ok, true, "save fixture engages")
	var wire := _wire(db, prepared.value.setup, ctx.s, commands)
	if not Fixture.no_error(t, wire, "presence save exact serialize"): return false
	var restored := _restore(db, wire.value)
	if not Fixture.no_error(t, restored, "presence verified snapshot restore"): return false
	t.eq(restored.value.warnings, [], "presence snapshot verifies without warnings")
	t.eq(Compare.first_difference(restored.value.state, ctx.s), "", "presence／迎戰指令：save snapshot 與 replay hash 相等")
	var replayed := Replay.replay(db, prepared.value.setup, 1, commands)
	if not Fixture.no_error(t, replayed, "presence original commands replay"): return false
	var actual := EventLog.hash_log(replayed.value.log)
	var expected := EventLog.hash_log(ctx.s.log)
	if not Fixture.no_error(t, actual, "presence replay hash") or not Fixture.no_error(t, expected, "presence original log hash"): return false
	t.eq(actual.value, expected.value, "presence replay event log hash")
	var pre := Fixture.create(db)
	if not Fixture.no_error(t, pre, "unengaged presence fixture"): return false
	wire = _wire(db, pre.value.setup, pre.value.ctx.s, [])
	if not Fixture.no_error(t, wire, "unengaged presence wire"): return false
	restored = _restore(db, wire.value)
	if not Fixture.no_error(t, restored, "unengaged presence verified restore"): return false
	t.eq(Compare.first_difference(restored.value.state.rt.presences, pre.value.ctx.s.rt.presences), "", "unengaged presence runtime save preserved")
	var malformed := Files.parse_json(wire.value)
	if not Fixture.no_error(t, malformed, "parse saved wire for source tamper"): return false
	malformed.value.snapshot.rt.presences.lord["captureLocked"] = "wrong"
	var encoded := Json.stringify(malformed.value)
	if not Fixture.no_error(t, encoded, "serialize bad presence snapshot"): return false
	var rejected := Save.parse_save(encoded.value)
	t.ok(not rejected.ok and "存檔形狀" in rejected.get("error", ""), "malformed presence capture lock rejected")
	malformed.value.erase("snapshot")
	for unit: Dictionary in malformed.value.setup.units:
		if unit.id == "lord": unit.presence["engageable"] = "wrong"
	encoded = Json.stringify(malformed.value)
	if not Fixture.no_error(t, encoded, "serialize bad presence setup"): return false
	rejected = Save.parse_save(encoded.value)
	t.ok(not rejected.ok and "存檔形狀" in rejected.get("error", ""), "malformed presence engageable rejected")
	return true
