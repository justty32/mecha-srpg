extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const Run = preload("res://game/sim/run.gd")
const Native = preload("res://game/sim/session.gd")
const Controller = preload("res://game/ui/battle/controller.gd")

static func content(t: Variant) -> Variant:
	var loaded: Dictionary = Files.load_content_dirs(["res://content/base"])
	t.eq(loaded.get("errors", []), [], "fixture formal content")
	return loaded.get("db")

static func controller(t: Variant, db: Variant, opts: Dictionary = {}) -> Variant:
	var miniature: bool = opts.has("ids") or opts.get("miniature", false)
	var prepared: Dictionary = Run.scenario_to_setup(db, "scenario/skirmish-whitegloves", 1, {"rounds": 2} if miniature else {})
	if not prepared.ok:
		t.ok(false, "fixture setup: " + str(prepared))
		return null
	var sim: Dictionary = prepared.value
	if not miniature and not opts.has("monster") and not opts.has("frame_class"):
		var untouched: Dictionary = Run.scenario_to_setup(db, "scenario/skirmish-whitegloves", 1)
		t.eq(sim, untouched.value, "fixture guard: exact full SimSetup including map, units, positions, runtime config, seed inputs")
	if miniature:
		var ids: Array = opts.get("ids", ["player-0", "player-2", "enemy-0"])
		sim.setup.units = sim.setup.units.filter(func(u: Dictionary) -> bool: return u.id in ids)
		sim.setup.map = {"width": 8, "height": 8, "fill": "terrain/plain", "exits": []}
		for u: Dictionary in sim.setup.units:
			u.pos = {"x": 2, "y": 2} if u.id == "player-2" else ({"x": 1, "y": 5} if u.id == "player-0" else {"x": 3, "y": 2})
	if opts.has("monster"):
		var monster: Dictionary = db.get_def("monster", opts.monster)
		sim.setup.units = sim.setup.units.filter(func(u: Dictionary) -> bool: return u.id != "enemy-0")
		sim.setup.units.append({"id": "named", "owner": "enemy", "pos": {"x": 3, "y": 2}, "monster": {"species": monster.species, "grade": monster.grade, "def": monster.id}})
	if opts.has("frame_class"):
		var frames: Array = db.all("frame").filter(func(frame: Dictionary) -> bool: return frame.cls == opts.frame_class)
		if frames.is_empty():
			t.ok(false, "missing official frame class " + opts.frame_class)
			return null
		sim.setup.units = [{"id": "subject", "owner": "player", "pos": {"x": 1, "y": 1}, "frame": frames[0].id, "persons": []}, {"id": "foe", "owner": "enemy", "pos": {"x": 6, "y": 6}, "monster": {"species": "species/hound", "grade": "D"}}]
	var native: Dictionary = Native.create_session({"db": db, "sim": sim, "seed": opts.get("seed", 1), "human": [] if opts.get("spectate", false) else [opts.get("slot", "player")]})
	if not native.ok:
		t.ok(false, "fixture session: " + str(native))
		return null
	var initially_human: Variant = native.value.is_human_turn()
	var initial_hash: Dictionary = native.value.hash()
	var initial_commands: int = native.value.commands.size()
	var context := {"session": native.value, "playerSlot": opts.get("slot", "player")}
	if opts.has("autoAdvance"): context["autoAdvance"] = opts.autoAdvance
	var made: Dictionary = Controller.create(context)
	if not made.ok:
		t.ok(false, "fixture controller: " + str(made))
		return null
	if opts.get("autoAdvance", false):
		t.eq(made.value.session.auto_advance, true, "fixture guard: source VM default autoAdvance true preserved")
		t.ok(made.value.session.human() or made.value.session.outcome() != null, "fixture guard: source VM opening reaches human or outcome")
		t.eq(native.value.commands.size(), 0, "fixture guard: original whitegloves seed1 has no opening AI commands")
		if initially_human is bool and initially_human:
			t.eq(native.value.commands.size(), initial_commands, "fixture guard: wrapping initial human sends no command")
			t.eq(native.value.hash(), initial_hash, "fixture guard: wrapping initial human preserves event hash; classify trackKnowledge changes separately if red")
	made.value.map_view.set_viewport(Rect2i(0, 0, mini(40, native.value.state.map.width), mini(25, native.value.state.map.height)))
	return made.value

static func option(c: Variant, id: String) -> Dictionary:
	for item: Dictionary in c.commands_view.build():
		if item.id == id: return item
	return {}
