extends RefCounted
const F = preload("res://tests/godot/ops/world/lord_fixture.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Check = preload("res://game/ops/content/check.gd")
const WorldDB = preload("res://game/ops/content/worlddb.gd")
const KINDS := ["actor", "wterrain", "map", "regions", "place", "lane", "operation", "treaty", "lineage", "model", "forces", "affinity", "calendar", "omen", "ship", "rift", "encounter", "faction-ops", "contract", "action", "market", "service", "recruit", "background", "research", "job", "names", "event", "dialogue", "room", "templates", "start", "beasts", "keymap"]

static func run(t: RefCounted, _base: Dictionary, loaded: Dictionary) -> bool:
	t.eq(Check.check_world(loaded.db, loaded.world).errors, [], "lord checker accepts real content")
	var action: Dictionary = loaded.world.require_def("action", "action/wanchao-script")
	if not F.ok(t, action, "lord checker action"): return false
	for mutation: int in range(6):
		var tables: Dictionary = {}
		for kind: String in KINDS:
			var table: Dictionary = {}
			for definition: Dictionary in loaded.world.all(kind):
				var copy := Clone.clone_value(definition)
				if not F.ok(t, copy, "lord checker definition clone"): return false
				table[definition.id] = copy.value
			tables[kind] = table
		var script: Dictionary = tables.action[action.value.id].lordScript
		match mutation:
			0: script["windowMonths"] = [0, 0]
			1: script.blight.cells[0] = {"x": 9999, "y": 99}
			2: script.blight["cells"] = [{"x": 129, "y": 97}, {"x": 131, "y": 99}]
			3: script.blight["map"] = "base:map/absent"
			4: script["lord"] = "base:monster/absent"
			5: script["aura"] = "base:effect/absent"
		var world := WorldDB.create_world_db(loaded.world.packs, tables)
		if not F.ok(t, world, "lord checker mutated real WorldDB"): return false
		t.ok(not Check.check_world(loaded.db, world.value).errors.is_empty(), "lord checker rejects original mutation %s" % mutation)
	return true
