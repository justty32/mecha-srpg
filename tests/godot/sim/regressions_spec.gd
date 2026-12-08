extends RefCounted

const Loader = preload("res://game/content/loader.gd")
const Result = preload("res://game/core/result.gd")
const Rules = preload("res://game/rules/index.gd")
const Run = preload("res://game/sim/run.gd")
const Replay = preload("res://game/sim/replay.gd")
const Save = preload("res://game/sim/save.gd")
const Oracle = preload("res://tests/godot/sim/oracle.gd")


static func loadout(t: Variant, db: Variant, base: Dictionary, schema_defs: Dictionary) -> bool:
	var pick := _pick_slot(db)
	if pick.is_empty():
		t.ok(false, "loadout compatible alternatives fixture")
		return false
	var frame: Dictionary = pick.frame.duplicate(true)
	frame["id"] = "frame/lt-frame"
	var map: Dictionary = db.all("map")[0]
	var faction: String = db.ids("faction")[0]
	var scenario: Dictionary = {"id": "scenario/lt-scen", "map": map.id, "objectives": [],
		"slots": {"player": {"faction": faction, "units": [
			{"mech": "ltest:frame/lt-frame", "at": {"x": 0, "y": 0}},
			{"mech": "ltest:frame/lt-frame", "at": {"x": 1, "y": 0}, "components": {}},
			{"mech": "ltest:frame/lt-frame", "at": {"x": 2, "y": 0}, "components": {pick.slot: pick.b.id}}]},
			"enemy": {"faction": faction, "units": [{"mech": "ltest:frame/lt-frame", "at": {"x": 0, "y": int(map.height) - 1}}]}}}
	var pack := {"root": "ltest", "files": {"pack.json": {"id": "ltest", "version": "0.0.1", "depends": ["base"]},
		"frames/lt-frame.json": frame, "scenarios/lt-scen.json": scenario}}
	frame["defaultLoadout"] = {pick.slot: pick.a.id}
	var loaded := Loader.load_packs([base, pack], schema_defs)
	t.eq(loaded.errors, [], "valid loadout pack")
	if not loaded.errors.is_empty():
		return false
	var built := Run.scenario_to_setup(loaded.db, "ltest:scenario/lt-scen", 1)
	if not _good(t, built, "loadout scenario"):
		return false
	var units: Array = built.value.setup.units
	t.eq(units[0].components, {pick.slot: pick.a.id}, "enemy default loadout")
	t.eq(units[1].components, {pick.slot: pick.a.id}, "missing components uses default loadout")
	t.eq(units[2].components, {}, "explicit empty components clears default")
	t.eq(units[3].components, {pick.slot: pick.b.id}, "explicit components replace default")
	var made: Dictionary = Rules.create_battle(loaded.db, built.value.setup, 1)
	if not _good(t, made, "loadout create battle"):
		return false
	var ctx: Dictionary = {"db": loaded.db, "s": made.value}
	if not _good(t, Rules.start_battle(ctx), "loadout start battle"):
		return false
	var abilities: Variant = Rules.abilities_of(ctx, "player-0")
	if Run.failed(abilities):
		return false
	for id in pick.a.abilities:
		t.ok(loaded.db.get_def("ability", id).id in abilities, "component ability equipped")
	var invalid_frame: Dictionary = frame.duplicate(true)
	invalid_frame["id"] = "frame/lt-unknown-slot"
	invalid_frame["defaultLoadout"] = {"no-such-slot": pick.a.id}
	pack.files["frames/lt-unknown-slot.json"] = invalid_frame
	for case in ["slot-type", "missing-component", "monster-components"]:
		var variant: Dictionary = scenario.duplicate(true)
		variant["id"] = "scenario/lt-" + case
		if case == "monster-components":
			variant.slots.player.units[0] = {"monster": db.ids("monster")[0], "at": {"x": 0, "y": 0}, "components": {pick.slot: pick.a.id}}
		else:
			var bad_id: String = pick.other.id if case == "slot-type" else "base:component/no-such-thing"
			variant.slots.player.units[0]["components"] = {pick.slot: bad_id}
		pack.files["scenarios/lt-" + case + ".json"] = variant
	var invalid := Loader.load_packs([base, pack], schema_defs)
	t.ok(invalid.errors.any(func(issue: Dictionary) -> bool:
		return issue.file.contains("lt-unknown-slot.json") and issue.path.contains("defaultLoadout") and issue.message.contains("unknown slot")),
		"reject absent default slot")
	t.ok(invalid.errors.any(func(issue: Dictionary) -> bool:
		return issue.file.contains("lt-slot-type.json") and issue.path.contains("components") and issue.message.contains("slot type")),
		"reject incompatible component type")
	t.ok(invalid.errors.any(func(issue: Dictionary) -> bool:
		return issue.file.contains("lt-missing-component.json") and issue.message.contains("no-such-thing")),
		"reject missing component")
	t.ok(invalid.errors.any(func(issue: Dictionary) -> bool:
		return issue.file.contains("lt-monster-components.json") and issue.path.contains("components")),
		"reject monster components")
	return true


static func _pick_slot(db: Variant) -> Dictionary:
	for frame in db.all("frame"):
		var body: Dictionary = db.get_def("bodyplan", frame.bodyPlan)
		for part in body.parts:
			for slot in part.slots:
				var fits: Array = db.all("component").filter(func(item: Dictionary) -> bool: return item.slot == slot.type and not item.abilities.is_empty())
				if fits.size() < 2:
					continue
				var other: Array = db.all("component").filter(func(item: Dictionary) -> bool: return item.slot != slot.type)
				return {"frame": frame, "slot": slot.id, "a": fits[0], "b": fits[1], "other": other[0]}
	return {}


static func scripted_control(t: Variant, db: Variant) -> bool:
	var scenario: Dictionary = db.get_def("scenario", "scenario/skirmish-whitegloves").duplicate(true)
	scenario.slots.player["units"] = [{"mech": "frame/moji-tern", "crew": "ai", "at": {"x": 4, "y": 4}}]
	scenario.slots.enemy["units"] = [{"mech": "frame/moji-tern", "crew": "remote", "core": false, "at": {"x": 5, "y": 4}}]
	scenario["objectives"] = []
	scenario["rounds"] = 2
	var sim := Run.scenario_to_setup(db, scenario, 1)
	if not _good(t, sim, "scripted control setup"):
		return false
	var run := Run.run_battle({"db": db, "sim": sim.value, "seed": 1})
	if not _good(t, run, "scripted control run"):
		return false
	for id in ["player-0", "enemy-0"]:
		t.ok(run.value.commands.any(func(cmd: Dictionary) -> bool: return cmd.kind == "useAbility" and cmd.actor == id), "low chance still uses weapons")
		t.ok(run.value.state.log.events.any(func(event: Dictionary) -> bool:
			return event.type == "PoolChanged" and event.payload.owner == id and event.payload.pool == "ap" and event.payload.reason == "ability"), "scripted ability spends AP")
		t.eq(run.value.state.units[id].controlMode, "scripted", "scripted control mode")
		t.ok(run.value.state.units[id].seats.values().all(func(seat: Variant) -> bool: return seat == null), "empty scripted seats")
	var replayed := Replay.replay(db, sim.value.setup, 1, run.value.commands)
	if not _good(t, replayed, "scripted control replay"):
		return false
	Oracle.match_full(t, run.value.state, replayed.value, "scripted control exact replay")
	t.eq(replayed.value.units["enemy-0"].core, false, "remote unit core")
	t.eq(replayed.value.units["enemy-0"].crew, "remote", "remote unit crew")
	return true


static func defense_save(t: Variant, db: Variant) -> bool:
	var setup: Dictionary = {"id": "save-defense", "map": {"width": 4, "height": 4, "fill": "terrain/plain", "exits": []},
		"units": [{"id": "a", "owner": "player", "frame": "frame/moji-tern", "pos": {"x": 1, "y": 1},
			"components": {"right-weapon": "component/mx-radiant-rifle", "left-weapon": "component/battlefield-shield"},
			"persons": [{"id": "pilot", "def": "person/ren-kasai", "seat": "pilot"}]},
			{"id": "b", "owner": "enemy", "frame": "frame/moji-tern", "pos": {"x": 3, "y": 1}, "core": false, "crew": "remote"}], "objectives": []}
	var commands: Array = [{"kind": "useAbility", "actor": "a", "ability": "ability/mx-guard-stance", "target": {"unit": "a"}},
		{"kind": "move", "actor": "a", "path": [{"x": 1, "y": 2}]}]
	var state := Replay.replay(db, setup, 1, commands)
	if not _good(t, state, "defense fixture replay"):
		return false
	var saved := Save.create_save(db, {"scenario": null, "seed": 1, "setup": setup, "commands": commands, "snapshot": state.value})
	if not _good(t, saved, "defense save"):
		return false
	var serialized := Save.serialize_save(saved.value)
	if not _good(t, serialized, "defense encoding"):
		return false
	var parsed := Save.parse_save(serialized.value)
	if not _good(t, parsed, "defense decoding"):
		return false
	var loaded := Save.load_save(db, parsed.value, {"verifySnapshot": true})
	if not _good(t, loaded, "defense verified snapshot"):
		return false
	var unit: Dictionary = loaded.value.state.units.a
	Oracle.match_full(t, unit.motion, {"dx": 0, "dy": 1}, "retained motion")
	t.eq(unit.moveSpent, 1, "retained mobility spending")
	t.eq(unit.defense.kind, "block", "retained defense")
	t.eq(unit.defense.charges, 2, "retained defense charges")
	return Oracle.match_full(t, loaded.value.state, state.value, "defense complete replay state")


static func _good(t: Variant, reply: Variant, label: String) -> bool:
	var ok := Result.is_ok(reply)
	t.ok(ok, label if ok else "%s %s" % [label, str(reply).left(160)])
	return ok
