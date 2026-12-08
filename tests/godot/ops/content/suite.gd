extends RefCounted
const Result = preload("res://game/core/result.gd")
const Files = preload("res://game/platform/content_files.gd")
const Loader = preload("res://game/ops/content/load.gd")
const Start = preload("res://game/ops/content/start.gd")
const Cond = preload("res://game/ops/content/cond.gd")
const Effects = preload("res://game/ops/content/opseffect.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Canonical = preload("res://game/core/canonical_json.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")
const Codec = preload("res://tests/godot/value_codec.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func run(t: RefCounted) -> bool:
	var group := "all"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ops-content-group="): group = arg.trim_prefix("--ops-content-group=")
	if group not in ["all", "initial", "checker", "worldgen"]: t.ok(false, "known content group"); return false
	var loaded_scripts: Array = []
	for folder in ["state", "content", "world"]:
		var dir := DirAccess.open("res://game/ops/" + folder)
		if dir == null: t.ok(false, "foundation source folder exists"); return false
		for name in dir.get_files():
			if name.ends_with(".gd"):
				var script: Variant = load("res://game/ops/%s/%s" % [folder, name])
				t.ok(script is GDScript and script.can_instantiate(), "foundation compiles " + name)
				loaded_scripts.append(script)
	if "--ops-compile-only" in OS.get_cmdline_user_args(): return true
	if group in ["initial", "all"]:
		t.eq(load("res://tests/godot/ops/content/codec_cases.gd").run(t), true, "shared codec source fixture complete")
	if group == "worldgen":
		print("OPS_FOUNDATION worldgen")
		return load("res://tests/godot/ops/content/worldgen_cases.gd").run(t)
	var started_at := Time.get_ticks_msec(); print("OPS_FOUNDATION load begin")
	var loaded := Loader.load_world_dirs(["res://content/base"])
	print("OPS_FOUNDATION load end ms=", Time.get_ticks_msec() - started_at)
	t.eq(loaded.errors, [], "complete base world load")
	if not loaded.errors.is_empty(): return false
	if group == "checker":
		print("OPS_FOUNDATION checker")
		return load("res://tests/godot/ops/content/check_cases.gd").run(t, loaded.db, loaded.world)
	print("OPS_FOUNDATION new_campaign")
	var campaign_at := Time.get_ticks_msec()
	var result := Start.new_campaign(loaded.db, loaded.world, "start/default", 7)
	print("OPS_FOUNDATION new_campaign end ms=", Time.get_ticks_msec() - campaign_at)
	t.ok(Result.is_ok(result), "real campaign starts")
	if not Result.is_ok(result):
		printerr(result); return false
	var s: Dictionary = result.value
	var encoded := Canonical.canonical_json(s)
	t.ok(encoded.ok, "complete new campaign canonical")
	if not encoded.ok: return false
	print("OPS_FOUNDATION_INITIAL ", Canonical.fnv1a64(encoded.value))
	var oracle_path := "res://tests/godot/oracles/ops/foundation/initial-7.json"
	t.ok(FileAccess.file_exists(oracle_path), "initial source oracle exists")
	if FileAccess.file_exists(oracle_path):
		var expected := Files.read_json(oracle_path)
		t.ok(expected.ok, "initial source oracle parsed")
		if expected.ok:
			t.eq(expected.value.codecVersion, Codec.VALUE_CODEC_VERSION, "initial source codec version")
			var decoded_state := Codec.decode(expected.value.state)
			t.ok(decoded_state.ok, "initial source codec decodes")
			if not decoded_state.ok: return false
			t.ok(Compare.check(t, s, decoded_state.value, "initial TS parity"), "initial state every field equals TS")
			t.eq(Canonical.fnv1a64(encoded.value), expected.value.canonicalHash, "original TS canonical hash")
	t.ok(is_same(s.rifts["rift-11"].at.cell, s.patches["patch-12"].cells[0]), "initial rift core cell actual alias identity")
	var cloned := Clone.clone_value(s)
	t.ok(cloned.ok, "initial native graph independent clone")
	if not cloned.ok: return false
	var original_x: Variant = s.rifts["rift-11"].at.cell.x
	t.ok(is_same(cloned.value.rifts["rift-11"].at.cell, cloned.value.patches["patch-12"].cells[0]), "initial cloned graph preserves core cell alias")
	t.eq(is_same(cloned.value.rifts["rift-11"].at.cell, s.rifts["rift-11"].at.cell), false, "initial clone cell isolated from input")
	cloned.value.rifts["rift-11"].at.cell["x"] += 1
	t.eq(cloned.value.patches["patch-12"].cells[0].x, original_x + 1, "initial cloned alias mutation synchronizes")
	t.eq(s.rifts["rift-11"].at.cell.x, original_x, "initial alias mutation cannot pollute input")
	var ctx := Start.create_ops_ctx(s, loaded.db, loaded.world)
	t.eq(Cond.eval_ops_num(s, ctx, {"product": [2, {"ref": "ledger.balances.cash"}]}).value, 2400, "ops numeric expression")
	t.eq(Cond.eval_ops_num(s, ctx, {"ref": "calendar.daysToNextSpring"}).value, 14, "next spring")
	t.eq(Cond.eval_ops_num(s, ctx, {"ref": "debt.ratio"}).value, 1, "debt principal ratio")
	t.eq(Cond.eval_ops_num(s, ctx, {"ref": "flags.absent"}).value, 0, "absent flag zero")
	t.eq(Cond.eval_ops_num(s, ctx, {"ref": "battle.round"}).ok, false, "unknown ops root rejected")
	t.eq(Cond.eval_ops_num(s, ctx, {"ref": "campaign.missing"}).ok, false, "missing path rejected")
	var before_copy := Clone.clone_value(s)
	if not before_copy.ok: t.ok(false, "effect before-state clone"); return false
	var before: Dictionary = before_copy.value
	t.eq(Effects.apply_ops_effect(s, ctx, {"ledger": {"account": "stock:flesh", "delta": -100, "reason": "devour"}}).value, false, "rejected stock effect")
	t.eq(s, before, "rejected effect state RNG unchanged")
	var applied := Effects.apply_ops_effects(s, ctx, [{"ledger": {"account": "cash", "delta": 50, "reason": "event"}}, {"rep": {"issuer": 200}}, {"flag": "paid"}, {"mood": {"all": -10}}, {"techHours": 4}], {"faction": "base:faction-ops/migrant-crew"})
	t.eq(applied.value, true, "effects applied")
	t.eq(s.ledger.balances.cash, 1250, "ledger effect cash")
	t.eq(s.factions["base:faction-ops/migrant-crew"].rep, 100, "rep capped")
	t.eq(s.flags.paid, 1, "effect flag")
	t.eq(s.techHours, 4, "effect tech")
	t.eq(Ledger.check_ledger(s), [], "opening and effect ledger invariant")
	var mech_ids: Array = s.mechs.keys(); mech_ids.sort(); var person_ids: Array = s.roster.persons.keys(); person_ids.sort()
	var mech: String = mech_ids[0]; var person: String = person_ids[0]
	var at_copy := Clone.clone_value(s.ship.pos)
	if not at_copy.ok: t.ok(false, "effect location clone"); return false
	s.rifts["rift-100"] = {"id": "rift-100", "site": "base:place/dhaka", "at": at_copy.value, "family": "insect", "width": "C", "phase": "opening", "openedDay": 0, "anchorAge": 0, "patches": [], "fedCount": 0, "nextCheck": 14}
	var patch := {"flags": ["visited"]}
	var more := Effects.apply_ops_effects(s, ctx, [{"setPlace": {"id": "place/dhaka", "patch": patch}}, {"setRift": {"id": "rift-100", "patch": {"phase": "anchored"}}}, {"nameMech": {"mech": mech, "name": "迦樓羅", "by": person}}, {"applyEffect": {"target": "person", "id": person, "effect": "effect/injury-concussion"}}, {"spawnContract": "contract/clear", "near": "territory"}, {"spawnEvent": "event/ruin-entry"}])
	t.ok(more.ok and more.value, "entity core and queued effects")
	if not more.ok: return false
	patch.flags.append("caller-change")
	t.eq(s.places["base:place/dhaka"].flags, ["visited"], "effect patch cloned")
	t.eq(s.rifts["rift-100"].phase, "anchored", "rift patched")
	t.eq(s.roster.names[mech][0].name, "迦樓羅", "mech named")
	t.eq(s.roster.persons[person].effects[0].remaining, 3, "core injury duration")
	t.eq(s.roster.persons[person].contribs.size(), 1, "core injury contribution")
	t.ok(Effects.apply_ops_effect(s, ctx, {"applyEffect": {"target": "person", "id": person, "effect": "effect/injury-concussion"}}).ok, "same core effect repeated")
	t.eq(s.roster.persons[person].effects.size(), 1, "effect stack policy preserved")
	t.eq(s.pendingContracts, [{"template": "base:contract/clear", "near": "territory"}], "contract queue normalized")
	t.eq(s.pendingEvents, ["base:event/ruin-entry"], "event queue normalized")
	var named: Array = person_ids.filter(func(id: String) -> bool: return s.roster.persons[id].def == loaded.db.get_def("person", "person/ren-kasai").id)
	t.eq(named.size(), 2, "two same-definition person instances")
	if named.size() != 2: return false
	for id in named: s.roster.employment[id]["mood"] = 0
	t.ok(Effects.apply_ops_effect(s, ctx, {"mood": {"person/ren-kasai": 1}}).ok, "mood by definition")
	t.eq(s.roster.employment[named[0]].mood, 1, "first instance mood changed"); t.eq(s.roster.employment[named[1]].mood, 0, "other same-def instance unchanged")
	t.ok(Effects.apply_ops_effect(s, ctx, {"mood": {named[1]: -1}}).ok, "mood by entity")
	t.eq(s.roster.employment[named[0]].mood, 1, "first mood stays"); t.eq(s.roster.employment[named[1]].mood, -1, "specified instance changed")
	if group == "all":
		print("OPS_FOUNDATION checker")
		t.eq(load("res://tests/godot/ops/content/check_cases.gd").run(t, loaded.db, loaded.world), true, "world check cases complete")
		print("OPS_FOUNDATION worldgen")
		t.eq(load("res://tests/godot/ops/content/worldgen_cases.gd").run(t), true, "worldgen cases complete")
	return true
