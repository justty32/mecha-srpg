extends RefCounted
const Grid = preload("res://game/ops/world/grid.gd")
const Rng = preload("res://game/core/rng.gd")
const WorldDB = preload("res://game/ops/content/worlddb.gd")
const Result = preload("res://game/core/result.gd")

static func run(t: RefCounted) -> bool:
	if "--ops-world-presence" in OS.get_cmdline_user_args(): return load("res://tests/godot/ops/world/presence_battle.gd").run(t)
	var domains: Array = ["blight", "pressure", "economy", "rep_gate", "fog", "move", "actor", "actor_long", "encounter", "lord_shift", "lord_route", "lord_check", "presence", "oracle"]
	var selected: Array = []
	for argument: String in OS.get_cmdline_user_args():
		if not argument.begins_with("--ops-world-case="): continue
		var name := argument.trim_prefix("--ops-world-case=")
		if name not in domains: t.ok(false, "known world case " + name); return false
		if name not in selected: selected.append(name)
	if "--ops-world-finite-probe" in OS.get_cmdline_user_args(): return load("res://tests/godot/ops/world/finite_cases.gd").run(t)
	if not _world_db_cases(t): return false
	if not load("res://tests/godot/ops/world/failure_cases.gd").run(t): return false
	if "--ops-world-db-probe" in OS.get_cmdline_user_args() and "--ops-world-cache-probe" not in OS.get_cmdline_user_args(): return true
	if not load("res://tests/godot/ops/world/cache_cases.gd").run(t): return false
	if "--ops-world-cache-probe" in OS.get_cmdline_user_args(): return true
	if not load("res://tests/godot/ops/world/finite_cases.gd").run(t): return false
	t.eq(_path_cases(t), true, "all legacy grid path vectors")
	var terrain := {"id": "base:wterrain/plain", "airCost": 10, "groundCost": 10}
	var def := {"id": "base:map/test", "width": 4, "height": 4, "legend": {"p": terrain.id}, "base": {"rows": ["p4", "p4", "p4", "p4"]}, "road": [[1, 0]]}
	var built := Grid.build_grid_map(def, [terrain]); t.ok(built.ok, "build grid")
	var map: Dictionary = built.value
	t.eq(Grid.decode_row("a2 b", 4).value, ["a", "a", " ", "b"], "RLE spaces")
	for row in ["2a", "a0", "a5", "a"]:
		t.eq(Grid.decode_row(row, 4).ok, false, "RLE rejects %s" % row)
	t.eq(Grid.cell_key({"x": 1.0, "y": -0.0}), "1,0", "cell number string")
	t.eq(Grid.parse_cell_key("-2,3").value, {"x": -2, "y": 3}, "parse cell")
	t.eq(Grid.parse_cell_key("2.5,3").ok, false, "bad key")
	t.eq(Grid.neighbors(map, {"x": 0, "y": 0}).size(), 3, "corner neighbors")
	t.eq(Grid.step_cost(map, {"layer": "ground", "mp": 10}, {"x": 0, "y": 0}, {"x": 1, "y": 0}).value, 5, "road half cost")
	var route := Grid.find_path(map, {"x": 0, "y": 0}, {"x": 3, "y": 3}, {"layer": "air", "mp": 20})
	t.eq(route.value.cost, 42, "octile route cost")
	t.eq(route.value.days, 3, "travel ceil")
	t.eq(Grid.find_path(map, {"x": 1, "y": 1}, {"x": 1, "y": 1}, {"layer": "air", "mp": 20}).value, {"cells": [], "cost": 0, "days": 0}, "same cell")
	t.eq(Grid.find_path(map, {"x": 0, "y": 0}, {"x": 3, "y": 3}, {"layer": "air", "mp": 0}).ok, false, "invalid mp")
	t.eq(Grid.footprint_of({"at": {"x": 0, "y": 0}, "size": 3}).value.size(), 9, "footprint includes negative cells")
	t.eq(Grid.footprint_of({"at": {"x": 0, "y": 0}, "size": 2}).ok, false, "even footprint rejected")
	var a := Grid.flood_fill(map, {"x": 1, "y": 1}, 8, func(_c: Dictionary) -> bool: return true, Rng.create_rng(7).value)
	var b := Grid.flood_fill(map, {"x": 1, "y": 1}, 8, func(_c: Dictionary) -> bool: return true, Rng.create_rng(7).value)
	t.eq(a.value, b.value, "flood deterministic")
	t.eq(a.value.size(), 8, "flood requested size")
	var created := WorldDB.create_world_db([{"id": "base"}], {"map": {def.id: def}, "wterrain": {terrain.id: terrain}})
	t.ok(created.ok, "WorldDB factory")
	if not created.ok: return false
	var world: RefCounted = created.value
	t.eq(Grid.grid_of(world, "map/test").value, Grid.grid_of(world, def.id).value, "per db alias cache")
	t.ok(is_same(Grid.grid_of(world, "map/test").value, Grid.grid_of(world, def.id).value), "per db aliases share cached map")
	t.eq(world.require_def("place", "place/missing").ok, false, "WorldDB missing Result")
	if "--ops-compile-only" in OS.get_cmdline_user_args(): return true
	print("OPS_WORLD fixture")
	var loaded: Dictionary = load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	t.eq(loaded.errors, [], "world cases real content")
	if not loaded.errors.is_empty(): return false
	var base: Dictionary = load("res://tests/godot/ops/world/fixture.gd").create(loaded)
	t.ok(base.ok, "world fixture starts")
	if not base.ok: printerr(base); return false
	for domain: String in domains:
		if not selected.is_empty() and domain not in selected: continue
		print("OPS_WORLD ", domain)
		if domain == "presence":
			t.eq(load("res://tests/godot/ops/world/presence_battle.gd").run(t, loaded.db), true, "original presence battle/save cases complete")
			continue
		t.eq(load("res://tests/godot/ops/world/" + domain + "_cases.gd").run(t, base.value, loaded), true, "world cases complete " + domain)
	return true

static func _world_db_cases(t: RefCounted) -> bool:
	var shared := {"value": 1}
	var def := {"id": "base:place/alias", "a": shared, "b": shared}
	var created := WorldDB.create_world_db([{"id": "base"}], {"place": {def.id: def}})
	t.ok(created.ok, "WorldDB pure graph accepted")
	if not created.ok: return false
	var value: Dictionary = created.value.get_def("place", "place/alias")
	t.ok(is_same(value.a, value.b), "WorldDB clone preserves definition alias")
	t.eq(is_same(value.a, shared), false, "WorldDB clone isolates definition")
	t.ok(value.a.is_read_only(), "WorldDB alias recursively frozen")
	shared["value"] = 2
	t.eq(value.a.value, 1, "WorldDB caller mutation isolated")
	t.eq(WorldDB.create_world_db([], {"bad": {"callable": func() -> void: pass}}).ok, false, "WorldDB unsupported graph fails Result")
	var cycle: Dictionary = {}; cycle["self"] = cycle
	t.eq(WorldDB.create_world_db([], cycle).ok, false, "WorldDB cycle fails Result before freeze")
	cycle.erase("self")
	var pack := {"root": "graph-probe", "files": {"pack.json": {"id": "probe", "version": "1", "depends": []}, "world/unknown/first.json": {}, "world/maps/bad.json": {"unsupported": func() -> void: pass}}}
	var loaded: Dictionary = load("res://game/ops/content/load.gd").load_world_packs([pack])
	t.eq(loaded.world, null, "loader clone failure has no fallback WorldDB")
	t.ok(loaded.db is RefCounted, "loader clone failure retains loaded core DB")
	t.ok(loaded.errors.any(func(e: Dictionary) -> bool: return "clone_value" in e.message), "loader clone failure explicit error issue")
	t.ok(loaded.errors.any(func(e: Dictionary) -> bool: return e.message == "unknown world path"), "loader clone failure preserves other errors")
	var loader: GDScript = load("res://game/ops/content/load.gd")
	var schemas := {"pack": {"type": "object"}, "rules-constants": {"type": "object"}}
	var invalid_core := {"root": "core-graph-probe", "files": {"pack.json": {"id": "probe", "version": "1", "depends": []}, "rules/constants.json": {"constants": {"unsupported": func() -> void: pass}}}}
	var core_failed: Dictionary = loader.load_world_packs([invalid_core], schemas)
	t.eq(core_failed.db, null, "ops loader core factory failure retains null DB")
	t.eq(core_failed.world, null, "ops loader core factory failure has no WorldDB")
	t.ok(core_failed.errors.any(func(e: Dictionary) -> bool: return e.file == "<content-db>"), "ops loader core factory error preserved")
	var partial := {"root": "partial-core-probe", "files": {"pack.json": {"id": "probe", "version": "1", "depends": []}, "unknown.json": {}, "world/maps/partial.json": {"id": "map/partial"}}}
	var partial_loaded: Dictionary = loader.load_world_packs([partial], schemas)
	t.ok(not partial_loaded.errors.is_empty(), "partial core reports original errors")
	t.ok(partial_loaded.db is RefCounted and partial_loaded.world is RefCounted, "ops loader preserves partial core DB and world on ordinary errors")
	if not partial_loaded.world is RefCounted: return false
	t.eq(partial_loaded.world.get_def("map", "map/partial").id, "probe:map/partial", "ordinary core errors do not skip world definitions")
	var cyclic: Dictionary = {}; cyclic["self"] = cyclic
	pack.files["world/maps/bad.json"] = cyclic
	var cycle_loaded: Dictionary = loader.load_world_packs([pack], schemas)
	t.eq(cycle_loaded.world, null, "loader cyclic definition rejected before clone")
	t.ok(cycle_loaded.errors.any(func(e: Dictionary) -> bool: return "循環" in e.message), "loader cyclic definition explicit issue")
	cyclic.erase("self")
	return true

static func _small(rows: Array, roads: Array = []) -> Dictionary:
	var legend: Dictionary = {}; var terrains: Array = []
	for item in [["plain", ".", 10, 10], ["ridge", "^", 14, 20], ["cloudwall", "A", 25, null], ["shoal", ",", 10, 14], ["tidesea", "~", 10, null], ["blocked", "#", null, null], ["cheap", "c", 1, 1], ["odd", "o", 3, 7]]:
		var id: String = "wterrain/" + item[0]; legend[item[1]] = id; terrains.append({"id": id, "airCost": item[2], "groundCost": item[3]})
	return Grid.build_grid_map({"id": "map/test", "width": rows[0].length(), "height": rows.size(), "legend": legend, "base": {"rows": rows}, "road": roads}, terrains)

static func _dijkstra(map: Dictionary, from: Dictionary, to: Dictionary, mover: Dictionary, callback: Callable) -> Variant:
	var costs: Array = []
	for i in map.base.size():
		var terrain: Dictionary = map.terrains[map.base[i]]; var cost: Variant = terrain.airCost if mover.layer == "air" else terrain.groundCost
		if cost == null: costs.append(INF); continue
		if mover.layer == "ground" and map.road.has(i): cost = float(cost) / 2.0
		if callback.is_valid():
			cost = callback.call({"x": i % int(map.width), "y": int(floor(float(i) / map.width))}, cost)
			if cost is Dictionary and cost.has("ok"):
				if not cost.ok: return cost
				cost = cost.value
		costs.append(INF if cost == null else cost)
	var start: int = int(from.y * map.width + from.x); var goal: int = int(to.y * map.width + to.x)
	if not is_finite(float(costs[start])) or not is_finite(float(costs[goal])): return null
	var distances: Array = []; distances.resize(costs.size()); distances.fill(INF); distances[start] = 0
	var done: Dictionary = {}
	while done.size() < costs.size():
		var best := -1
		for i in costs.size():
			if not done.has(i) and is_finite(float(distances[i])) and (best < 0 or distances[i] < distances[best]): best = i
		if best < 0: return null
		if best == goal: return distances[best]
		done[best] = true
		var x: int = best % int(map.width); var y: int = int(floor(float(best) / map.width))
		for j in costs.size():
			var dx: int = absi(j % int(map.width) - x); var dy: int = absi(int(floor(float(j) / map.width)) - y)
			if done.has(j) or dx > 1 or dy > 1 or dx == 0 and dy == 0: continue
			var step: float = floor(float(costs[j]) * 1.4 + 0.5) if dx != 0 and dy != 0 else costs[j]
			distances[j] = minf(distances[j], distances[best] + step)
	return null

static func _path_cases(t: RefCounted) -> bool:
	var air := {"layer": "air", "mp": 100}; var ground := {"layer": "ground", "mp": 60}
	var known := [[["....."], 4, 0, 40, false], [[[".", ".", ".", "."]][0], 0, 3, 30, false], [["...", "...", "..."], 2, 2, 28, false], [["....", "....", "...."], 3, 2, 38, false], [[".^^^.", "....."], 4, 0, 48, true], [[".A.", "..."], 2, 0, 28, false], [[".,,."], 3, 0, 38, true], [[".~~."], 3, 0, 30, false], [[".~.", ".~.", "..."], 2, 0, 48, true]]
	for entry in known:
		var map := _small(entry[0]); t.ok(map.ok, "known path grid")
		if not map.ok: return false
		var path := Grid.find_path(map.value, {"x": 0, "y": 0}, {"x": entry[1], "y": entry[2]}, ground if entry[4] else air)
		t.ok(path.ok and path.value != null, "known path exists")
		if not path.ok or path.value == null: return false
		t.eq(path.value.cost, entry[3], "known shortest cost")
	var road_map := _small(["....."], [[1, 0], [2, 0], [3, 0], [4, 0]])
	t.eq(Grid.find_path(road_map.value, {"x": 0, "y": 0}, {"x": 4, "y": 0}, ground).value.cost, 20, "roads halve ground path cost")
	t.eq(Grid.find_path(road_map.value, {"x": 0, "y": 0}, {"x": 4, "y": 0}, air).value.cost, 40, "roads do not affect air")
	var blocked := _small(["...", "...", "..."])
	t.eq(Grid.find_path(blocked.value, {"x": 0, "y": 0}, {"x": 2, "y": 0}, air, func(c: Dictionary, base: float) -> Dictionary: return Result.success(null if c.x == 1 and c.y < 2 else base)).value.cost, 48, "callback blocks cells")
	t.eq(Grid.frontier(blocked.value, {"0,0": true}).value, Grid.neighbors(blocked.value, {"x": 0, "y": 0}), "frontier sorted neighbors")
	t.eq(Grid.cells_within(blocked.value, {"x": 0, "y": 0}, 1), [{"x": 0, "y": 0}] + Grid.neighbors(blocked.value, {"x": 0, "y": 0}), "cells within clipped square")
	var disconnected := _small(["...#.", "...#.", "...#."])
	var allow := func(c: Dictionary) -> bool: return disconnected.value.terrains[disconnected.value.base[Grid.idx(disconnected.value, c)]].groundCost != null
	var seven := Grid.flood_fill(disconnected.value, {"x": 0, "y": 0}, 7, allow, Rng.create_rng(42).value)
	t.eq(seven.value.size(), 7, "flood exact seven")
	t.eq(Grid.flood_fill(disconnected.value, {"x": 0, "y": 0}, 100, allow, Rng.create_rng(42).value).value.size(), 9, "flood stops at reachable component")
	t.eq(seven.value, Grid.flood_fill(disconnected.value, {"x": 0, "y": 0}, 7, allow, Rng.create_rng(42).value).value, "flood seed path identical")
	for i in seven.value.size():
		t.ok(i == 0 or seven.value.slice(0, i).any(func(c: Dictionary) -> bool: return Grid.chebyshev(c, seven.value[i]) == 1), "flood growing connectivity")
	t.eq(Grid.footprint_of({"at": {"x": 2, "y": 2}}).value, [{"x": 2, "y": 2}], "default footprint")
	t.eq(Grid.footprint_of({"at": {"x": 2, "y": 2}, "size": 3, "footprint": [{"x": 3, "y": 2}]}).value, [{"x": 3, "y": 2}], "explicit footprint wins")
	var no_route := _small([".#.", ".#.", ".#."])
	t.eq(Grid.find_path(no_route.value, {"x": 0, "y": 0}, {"x": 2, "y": 0}, air).value, null, "blocked column no route")
	no_route = _small([".~."])
	t.eq(Grid.find_path(no_route.value, {"x": 0, "y": 0}, {"x": 2, "y": 0}, ground).value, null, "ground cannot cross tide sea")
	var fixture: Dictionary = load("res://game/ops/content/load.gd").load_world_dirs(["res://tests/godot/ops/fixtures/grid40"])
	t.eq(fixture.errors, [], "grid40 content load")
	if not fixture.errors.is_empty(): return false
	t.eq(fixture.world.all("map").size(), 2, "fixture two maps"); t.eq(fixture.world.all("place").size(), 6, "fixture six places")
	var lanes: Array = fixture.world.all("lane").map(func(l: Dictionary) -> String: return l.kind); lanes.sort(); t.eq(lanes, ["air-lane", "orbital"], "fixture two lane kinds")
	var mainland := Grid.grid_of(fixture.world, "map/test40"); var moon := Grid.grid_of(fixture.world, "map/test-moon")
	t.ok(mainland.ok and moon.ok, "fixture grids build")
	if not mainland.ok or not moon.ok: return false
	t.eq(mainland.value.width, 40, "mainland width"); t.eq(mainland.value.height, 40, "mainland height"); t.eq(moon.value.width, 12, "moon width")
	t.eq(mainland.value.land, 26 * 40 + 6 * 6, "land excludes tide sea")
	t.eq(mainland.value.regionKeys[mainland.value.region[Grid.idx(mainland.value, {"x": 34, "y": 12})]], "island", "region raster index")
	t.eq(mainland.value.road.has(Grid.idx(mainland.value, {"x": 4, "y": 3})), true, "road raster index")
	t.eq(moon.value.dark[Grid.idx(moon.value, {"x": 2, "y": 2})], 0, "charted rectangle"); t.eq(moon.value.dark[Grid.idx(moon.value, {"x": 8, "y": 2})], 1, "dark rectangle")
	t.ok(is_same(mainland.value, Grid.grid_of(fixture.world, "grid40:map/test40").value), "qualified alias same grid")
	var separate: Dictionary = load("res://game/ops/content/load.gd").load_world_dirs(["res://tests/godot/ops/fixtures/grid40"])
	t.ok(not is_same(mainland.value, Grid.grid_of(separate.world, "map/test40").value), "separate world has separate map cache")
	var rng := Rng.create_rng(40200)
	t.ok(rng.ok, "random path seed")
	if not rng.ok: return false
	var glyphs := [".", ".", "^", "A", ",", "~", "#", "c", "o"]
	for trial in 200:
		var w := Rng.next_int(rng.value, 7); var h := Rng.next_int(rng.value, 7)
		if not w.ok or not h.ok: return false
		var width: int = 4 + w.value; var height: int = 4 + h.value; var rows: Array = []; var roads: Array = []
		for y in height:
			var row := ""
			for x in width:
				var pick := Rng.next_int(rng.value, glyphs.size())
				if not pick.ok: return false
				row += glyphs[pick.value]
			rows.append(row)
		for y in height:
			for x in width:
				var pick := Rng.next_int(rng.value, 8)
				if not pick.ok: return false
				if pick.value == 0: roads.append([x, y])
		var map := _small(rows, roads)
		if not map.ok: return false
		var coords: Array = []
		for n in [width, height, width, height]:
			var pick := Rng.next_int(rng.value, n)
			if not pick.ok: return false
			coords.append(pick.value)
		var from := {"x": coords[0], "y": coords[1]}; var to := {"x": coords[2], "y": coords[3]}; var mover: Dictionary = air if trial % 2 != 0 else ground
		var cost: Callable = Callable() if trial % 3 != 0 else func(c: Dictionary, base: float) -> Dictionary: return Result.success(null if int(c.x + c.y) % 7 == 0 else maxf(0, base - 1))
		var path := Grid.find_path(map.value, from, to, mover, cost)
		t.ok(path.ok, "random path validates %s" % trial)
		if not path.ok: return false
		t.eq(path.value.cost if path.value != null else null, _dijkstra(map.value, from, to, mover, cost), "A* equals independent Dijkstra %s" % trial)
		if path.value != null:
			var previous: Dictionary = from; var total := 0.0
			for cell in path.value.cells:
				t.eq(Grid.chebyshev(previous, cell), 1, "path contiguous"); var step := Grid.step_cost(map.value, mover, previous, cell, cost)
				if not step.ok or step.value == null: return false
				total += float(step.value); previous = cell
			t.eq(previous, to, "path ends at target"); t.eq(total, path.value.cost, "path cost sums steps"); t.eq(path.value.days, ceil(total / mover.mp), "path travel ceil")
	return true
