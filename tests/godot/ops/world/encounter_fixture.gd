extends RefCounted
const Fixture = preload("res://tests/godot/ops/world/fixture.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")
const WorldDB = preload("res://game/ops/content/worlddb.gd")
const Start = preload("res://game/ops/content/start.gd")
const Loader = preload("res://game/ops/content/load.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")

static func create(loaded: Dictionary) -> Dictionary:
	var made := Fixture.create(loaded)
	if not made.ok: return made
	var s: Dictionary = made.value.s
	var tables: Dictionary = {}
	for kind: String in Loader.WORLD_KINDS:
		var table: Dictionary = {}
		for definition: Dictionary in loaded.world.all(kind):
			var copy := Clone.clone_value(definition)
			if not copy.ok: return copy
			table[definition.id] = copy.value
		tables[kind] = table
	var rows: Array = []; rows.resize(40); rows.fill(".40")
	tables.map["base:map/encounter-test"] = {"id": "base:map/encounter-test", "name": "遭遇測試", "width": 40, "height": 40, "cellKm": 40, "fog": "charted", "riftRate": 0, "legend": {".": "base:wterrain/plain"}, "base": {"rows": rows}}
	tables.action["base:action/ops-world"].rules.grid["mpMods"] = {"damaged": 1, "spring": 1, "neap": 1}
	var world := WorldDB.create_world_db(loaded.world.packs, tables)
	if not world.ok: return world
	var ctx := Start.create_ops_ctx(s, loaded.db, world.value)
	var at := Loc.loc_at(ctx, "base:map/encounter-test", {"x": 1, "y": 1})
	if not at.ok: return at
	s["actors"] = {}; s.ship["pos"] = at.value
	s.maps[at.value.map] = {"known": {}, "blight": {}}
	var actor_at := Loc.loc_at(ctx, at.value.map, {"x": 6, "y": 1})
	if not actor_at.ok: return actor_at
	var faction: Dictionary = world.value.require_def("faction-ops", "faction-ops/migrant-crew")
	if not faction.ok: return faction
	var actor := {"id": "actor-test", "kind": "patrol", "faction": faction.value.id, "pos": actor_at.value, "mp": 60, "str": 10, "goal": {"type": "idle"}, "stance": "hostile", "born": 0, "flags": [], "contact": 1, "layer": "ground"}
	s.actors[actor.id] = actor
	s.factions[actor.faction]["rep"] = -30
	return Result.success({"s": s, "ctx": ctx, "actor": actor})

static func same(t: RefCounted, actual: Variant, expected: Variant, label: String) -> void:
	t.eq(Compare.first_difference(actual, expected), "", label)

static func snapshot(value: Variant) -> Dictionary:
	return Clone.clone_value(value)
