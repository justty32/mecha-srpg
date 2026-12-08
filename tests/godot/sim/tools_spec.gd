extends RefCounted

const JsJson = preload("res://game/core/js_json.gd")
const Result = preload("res://game/core/result.gd")
const Files = preload("res://game/platform/content_files.gd")
const ContentDb = preload("res://game/content/content_db.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Rules = preload("res://game/rules/index.gd")
const Run = preload("res://game/sim/run.gd")
const Save = preload("res://game/sim/save.gd")
const Codec = preload("res://game/sim/save_codec.gd")
const Replay = preload("res://game/sim/replay.gd")
const Probe = preload("res://game/sim/probe.gd")
const Measure = preload("res://game/sim/measure.gd")
const Cli = preload("res://game/sim/cli.gd")
const Oracle = preload("res://tests/godot/sim/oracle.gd")

const SCENARIO := "scenario/skirmish-whitegloves"
const HOUND := "base:frame/hound-mk2"


static func save_edges(t: Variant, db: Variant) -> bool:
	for malformed in ['{"version":2}', '{"version":1,}', r'"\uD800"', '{"$sim":"number","value":"overflow"}',
			'{"$sim":"object","value":[[4,1]]}', '{"$sim":"unexpected"}']:
		t.ok(not Result.is_ok(Save.parse_save(malformed)), "reject malformed save")
	t.ok(not Result.is_ok(Save.serialize_save(Undefined.value())), "undefined save root rejected")
	var initial_hash := Save.pack_hash(db, "base")
	if not _good(t, initial_hash, "baseline pack hash"):
		return false
	var snapshot := Probe.snapshot_db(db).duplicate(true)
	var made_copy := _create_content(snapshot)
	if not _good(t, made_copy, "create copied content"):
		return false
	var copy: Variant = made_copy.value
	t.eq(Save.pack_hash(copy, "base"), initial_hash, "clone pack hash")
	snapshot[3].frame[HOUND]["name"] += " changed"
	var made_definitions := _create_content(snapshot)
	if not _good(t, made_definitions, "create altered definitions"):
		return false
	var definitions: Variant = made_definitions.value
	var changed := Save.pack_hash(definitions, "base")
	t.ok(Result.is_ok(changed) and changed.value != initial_hash.value, "changed definitions change pack hash")
	snapshot[2].constants["fatigueInitiativeK"] = snapshot[2].constants.get("fatigueInitiativeK", 0) + 1
	var made_tables := _create_content(snapshot)
	if not _good(t, made_tables, "create altered rule tables"):
		return false
	var tables: Variant = made_tables.value
	var rules_hash := Save.pack_hash(tables, "base")
	t.ok(Result.is_ok(rules_hash) and rules_hash.value != changed.value, "changed rule table changes pack hash")
	var setup := {"id": "save-fields", "map": {"width": 4, "height": 4, "fill": "terrain/plain", "exits": [],
		"exitsBySlot": {"player": [], "enemy": [{"x": 3, "y": 1}]},
		"deployZones": {"player": [{"x": 1, "y": 1}], "enemy": [{"x": 2, "y": 1}]},
		"objects": [{"id": "stone", "name": "碎石", "kind": "debris", "at": {"x": 1, "y": 1}, "debris": 2},
			{"id": "wreck", "name": "殘骸", "kind": "wreck", "at": {"x": 1, "y": 1}, "salvage": {"stock:scrap": 5}}]},
		"units": [{"id": "a", "owner": "player", "frame": HOUND, "pos": {"x": 1, "y": 1},
			"persons": [{"id": "pilot", "def": "person/ren-kasai", "seat": "pilot"}]},
			{"id": "b", "owner": "enemy", "frame": HOUND, "pos": {"x": 2, "y": 1}, "crew": "remote", "core": false}], "objectives": []}
	var commands: Array = [{"kind": "move", "actor": "a", "path": [{"x": 0, "y": 1}]},
		{"kind": "interact", "actor": "a", "object": "stone"}, {"kind": "interact", "actor": "a", "object": "wreck"},
		{"kind": "throwDebris", "actor": "a", "target": "b"}]
	snapshot = Probe.snapshot_db(db).duplicate(true)
	snapshot[3].frame[HOUND].pools[0]["max"] = null
	var made_unlimited := _create_content(snapshot)
	if not _good(t, made_unlimited, "create unlimited pool content"):
		return false
	var unlimited: Variant = made_unlimited.value
	var replayed := Replay.replay(unlimited, setup, 1, commands)
	if not _good(t, replayed, "save object commands replay"):
		return false
	var state: Dictionary = replayed.value
	t.ok(state.units.a.pools.values().any(func(pool: Dictionary) -> bool: return pool.max == INF), "rule produced Infinity pool")
	t.eq(state.map.objects[0].collected, true, "object collected")
	t.eq(state.map.debrisAmmo.a, 1, "projectile debit")
	t.eq(state.map.salvage[0].materials["stock:scrap"], 5, "salvage retained")
	var shared := {"mission": "fixture"}
	var saved := Save.create_save(unlimited, {"scenario": null, "seed": 1, "setup": setup,
		"commands": commands, "snapshot": state,
		"campaignBlob": {"$sim": Undefined.value(), "next": [NAN], "left": shared, "right": shared}})
	if not _good(t, saved, "save fixture"):
		return false
	t.ok(is_same(saved.value.campaignBlob.left, saved.value.campaignBlob.right), "save clone preserves aliases")
	t.ok(not is_same(saved.value.campaignBlob.left, shared), "save clone detaches from caller")
	var serialized := Save.serialize_save(saved.value)
	if not _good(t, serialized, "serialize special fixture"):
		return false
	var parsed := Save.parse_save(serialized.value)
	if not _good(t, parsed, "parse special fixture"):
		return false
	t.ok(not parsed.value.campaignBlob.has("$sim") and is_nan(parsed.value.campaignBlob.next[0]), "undefined collision and NaN")
	var cyclic: Dictionary = {}
	var blob: Dictionary = parsed.value.campaignBlob
	cyclic["self"] = cyclic
	parsed.value["campaignBlob"] = cyclic
	var in_cycle := Save.serialize_save(parsed.value)
	cyclic.erase("self")
	parsed.value["campaignBlob"] = blob
	t.ok(not Result.is_ok(in_cycle), "cyclic campaign value fails explicitly")
	var loaded := Save.load_save(unlimited, parsed.value, {"verifySnapshot": true})
	if not _good(t, loaded, "snapshot object replay"):
		return false
	Oracle.match_full(t, loaded.value.state, state, "verified complete object snapshot")
	t.ok(not is_same(loaded.value.state, parsed.value.snapshot), "load result owns state")
	parsed.value.snapshot["round"] += 1
	t.ok(not Result.is_ok(Save.load_save(unlimited, parsed.value, {"verifySnapshot": true})), "tampered snapshot fails verification")
	parsed.value.contentPacks[0]["hash"] = "0000000000000000"
	var tolerated := Save.load_save(unlimited, parsed.value, {"verifySnapshot": true})
	if not _good(t, tolerated, "content mismatch snapshot fallback"):
		return false
	t.eq(tolerated.value.warnings.size(), 1, "content mismatch warning")
	parsed.value.erase("snapshot")
	t.ok(not Result.is_ok(Save.load_save(unlimited, parsed.value)), "content mismatch absent snapshot")
	parsed.value["commands"] = [{"kind": "interact", "actor": "a", "object": 42}]
	t.ok(not Result.is_ok(Save.serialize_save(parsed.value)), "reject malformed command")
	for key in ["exitsBySlot", "deployZones"]:
		for invalid in [null, [], {"player": {}}, {"player": [null]}, {"player": [{"x": "0", "y": 1}]},
				{"player": [{"x": 0}]}, {"player": [{"x": 0.5, "y": 1}]}, {"player": [{"x": 0, "y": 1, "extra": 1}]}]:
			for container in ["setup", "snapshot"]:
				var mutated: Dictionary = saved.value.duplicate(true)
				var fields: Dictionary = mutated.setup.map if container == "setup" else mutated.snapshot.rt
				fields[key] = invalid
				t.ok(not Result.is_ok(Save.serialize_save(mutated)), "reject malformed %s %s" % [container, key])
				var encoded := Codec.encode(mutated)
				if not Result.is_ok(encoded):
					return false
				var as_json := JsJson.stringify(encoded.value)
				if not _good(t, as_json, "encode malformed fixture"):
					return false
				t.ok(not Result.is_ok(Save.parse_save(as_json.value)), "parse rejects malformed %s %s" % [container, key])
	return true


static func probe_and_cli(t: Variant, db: Variant) -> bool:
	var expected := Oracle.vector("tools")
	if not _good(t, expected, "tool output oracle"):
		return false
	var output := Probe.probe(db, ["frame/longspear-v4"], {"n": 1, "jobs": 1, "rounds": 2})
	if not _good(t, output, "probe oracle invocation"):
		return false
	Oracle.match_full(t, output.value, expected.value.probe, "complete probe oracle")
	var probe_json := JsJson.stringify(output.value, 2)
	if not _good(t, probe_json, "probe JSON formatting"):
		return false
	Oracle.match_text(t, probe_json.value, expected.value.probeJson, "probe oracle JSON bytes")
	t.eq(Probe.format_probe(output.value), expected.value.probeText, "probe oracle summary text")
	var measure := Measure.measure(db, "scenario/quarry-duel", [1])
	if not _good(t, measure, "measure oracle invocation"):
		return false
	t.eq(measure.value.map(func(row: Dictionary) -> Dictionary: return JsJson.stringify(row)),
		expected.value.measured.map(Result.success), "measure oracle lines")
	t.eq(Codec.to_fixed(0.0625, 3), "0.063", "toFixed exact tie away")
	t.eq(Codec.to_fixed(1.005, 2), "1.00", "toFixed uses binary value")
	var in_order := Probe._ordered({"base:ability/aa": 1, "base:ability/a-a": 1, "base:ability/a_a": 1, "base:ability/a.a": 1})
	t.eq(in_order.keys(), ["base:ability/a_a", "base:ability/a-a", "base:ability/a.a", "base:ability/aa"], "probe localeCompare ID punctuation")
	var planned := Probe.plan_probe(db, "ability/mx-head-vulcan")
	if not _good(t, planned, "probe innate ability"):
		return false
	var candidates: Array = []
	for frame in db.all("frame"):
		for id in frame.innateAbilities:
			if db.get_def("ability", id).id == planned.value.focusAbility:
				candidates.append(frame.id)
				break
	candidates.sort()
	t.eq(planned.value.carrier, candidates[0], "first carrier sorted")
	t.eq(planned.value.pairings.size(), 2, "frame opponent pairings")
	var original := Probe.plan_probe(db, "scenario/quarry-duel")
	if not _good(t, original, "probe scenario"):
		return false
	t.eq(original.value.pairings[0].scenario.rounds, db.get_def("scenario", "scenario/quarry-duel").rounds, "probe uses scenario rounds")
	var overridden := Probe.plan_probe(db, "scenario/quarry-duel", {"rounds": 3})
	if not _good(t, overridden, "probe override"):
		return false
	t.eq(overridden.value.pairings[0].scenario.rounds, 3, "probe round override")
	var snapshot := Probe.snapshot_db(db).duplicate(true)
	var frame: Dictionary = snapshot[3].frame["base:frame/longspear-v4"]
	var ability: Dictionary = db.get_def("ability", "ability/mx-head-vulcan").duplicate(true)
	ability["id"] = "base:ability/probe-component"
	snapshot[3].ability[ability.id] = ability
	var component: Dictionary = db.get_def("component", "component/autocannon-30").duplicate(true)
	component["id"] = "base:component/probe-component"
	component["abilities"] = [ability.id]
	snapshot[3].component[component.id] = component
	frame["defaultLoadout"] = {"left-weapon": component.id}
	var extra: Dictionary = ability.duplicate()
	extra["id"] = "base:ability/probe-extra"
	snapshot[3].ability[extra.id] = extra
	snapshot[3].monster["base:monster/tidewolf-c"]["extraAbilities"] = [extra.id]
	snapshot[3].bodyplan[frame.bodyPlan].parts[0].layers[0]["hp"] = 9999
	snapshot[3].scenario["base:scenario/quarry-duel"]["rounds"] = 2
	var made_custom := _create_content(snapshot)
	if not _good(t, made_custom, "create probe custom content"):
		return false
	var custom: Variant = made_custom.value
	var by_component := Probe.plan_probe(custom, ability.id)
	var by_monster := Probe.plan_probe(custom, extra.id)
	if not _good(t, by_component, "probe component carrier") or not _good(t, by_monster, "probe monster carrier"):
		return false
	t.eq(by_component.value.carrier, frame.id, "component chosen as carrier")
	t.eq(by_monster.value.carrier, "base:monster/tidewolf-c", "extra ability monster carrier")
	t.ok(by_component.value.bands.any(func(band: Dictionary) -> bool: return band.field == "衍型機總層 HP" and band.value > band.max), "over-band HP")
	var opts := {"n": 2, "jobs": 1, "rounds": 2}
	var ids := ["scenario/quarry-duel", "monster/tidewolf-c"]
	var serial := Probe.probe(custom, ids, opts)
	if not _good(t, serial, "serial probe"):
		return false
	opts["jobs"] = 2
	var parallel := Probe.probe(custom, ids, opts)
	if not _good(t, parallel, "parallel probe"):
		return false
	t.eq(JsJson.stringify(parallel.value), JsJson.stringify(serial.value), "probe jobs one and two preserve output bytes")
	for entry in serial.value.results:
		for pairing in entry.pairings:
			t.eq(pairing.exceptions, 0, "probe completed trials")
			t.eq(pairing.trials.size(), 2, "two probe trials")
			t.eq(pairing.winRate + pairing.lossRate + pairing.drawRate, 1.0, "probe rate conservation")
	var path := ProjectSettings.globalize_path("res://.godot-tools/sim-verification")
	if DirAccess.make_dir_recursive_absolute(path) != OK:
		return false
	var bands := Files.read_json("wf/workflows/content/numeric-bands.json")
	if not _good(t, bands, "source band table"):
		return false
	for row in bands.value.rows:
		if row["類別"] == "衍型機" and row["指標"] == "總層 HP":
			row["C"] = "1–20000"
			row["建議區間與硬上限"] = "C 硬上限 500"
	var custom_json := JsJson.stringify(bands.value)
	if not _good(t, custom_json, "test band JSON"):
		return false
	var bands_path := path.path_join("custom-bands.json")
	if not _good(t, Cli.write_file(bands_path, custom_json.value), "test band file"):
		return false
	var normal := Probe.plan_probe(db, "frame/longspear-v4")
	var loose := Probe.plan_probe(custom, "frame/longspear-v4", {"bands": bands_path})
	if not _good(t, normal, "normal numeric bands") or not _good(t, loose, "custom numeric bands"):
		return false
	t.ok(not normal.value.bands.any(func(band: Dictionary) -> bool: return band.field == "衍型機總層 HP"), "normal HP stays in range")
	t.ok(not loose.value.bands.any(func(band: Dictionary) -> bool: return band.field == "衍型機總層 HP"), "custom range accepted")
	t.ok(loose.value.bands.any(func(band: Dictionary) -> bool: return band.field == "衍型機總層 HP 硬上限" and band.max == 500), "custom hard maximum enforced")
	var save_path := path.path_join("cli-save.json")
	var log_path := path.path_join("cli-log.json")
	var before: Array = []
	var after: Array = []
	var log_before := func(line: String) -> void: before.append(line)
	var log_after := func(line: String) -> void: after.append(line)
	t.eq(Cli.main(["--scenario", SCENARIO, "--seed", "1", "--rounds", "3", "--save", save_path, "--out", log_path, "--ai-vs-ai"], log_before), 0, "CLI run and save")
	t.eq(Cli.main(["--load", save_path], log_after), 0, "CLI load")
	t.eq(before, expected.value.cli, "legacy CLI exact lines")
	t.eq(after, expected.value.cli, "loaded CLI exact lines")
	var output_log := Files.read_json(log_path)
	if not _good(t, output_log, "CLI event output"):
		return false
	t.ok(not output_log.value.events.is_empty(), "CLI wrote events")
	t.eq(Cli.number_argument(" 0x10 "), 16.0, "JS hexadecimal option")
	t.eq(Cli.number_argument(".5e+1"), 5.0, "JS decimal exponent option")
	t.ok(is_nan(Cli.number_argument("0b12")), "JS rejects invalid binary option")
	for prefix in ["勝負:", "輪數: 3", "存活 player:", "存活 enemy:", "事件:", "hash:"]:
		t.ok(before.any(func(line: String) -> bool: return line.begins_with(prefix)), "CLI output " + prefix)
	var prefix_hash := func(line: String) -> bool: return line.begins_with("hash:")
	t.eq(before.filter(prefix_hash), after.filter(prefix_hash), "CLI run and replay digest")
	t.eq(Cli.main(["--seed", "oops"], log_after), 1, "CLI rejects invalid seed")
	return true


static func _create_content(snapshot: Array) -> Dictionary:
	return ContentDb.create_content_db(snapshot[0], snapshot[1], snapshot[2], snapshot[3])


static func _good(t: Variant, reply: Variant, label: String) -> bool:
	var ok := Result.is_ok(reply)
	t.ok(ok, label if ok else "%s %s" % [label, str(reply).left(160)])
	return ok
