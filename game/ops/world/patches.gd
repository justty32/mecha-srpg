extends RefCounted
const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Rng = preload("res://game/core/rng.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")

static func blight_passable(map: Dictionary, cell: Dictionary) -> Dictionary:
	if not Grid.in_bounds(map, cell):
		return Result.success(false)
	var t := Grid.terrain_at(map, cell)
	if not Result.is_ok(t):
		return t
	return Result.success(t.value.airCost != null and t.value.id.get_slice("/", t.value.id.get_slice_count("/") - 1) not in ["tidesea", "cloudwall"])

static func add_patch(s: Dictionary, ctx: Dictionary, rift: Dictionary, cells: Array, map_id: String = "") -> Dictionary:
	if map_id == "":
		map_id = rift.at.map
	var grid := Grid.grid_of(ctx.world, map_id)
	if not Result.is_ok(grid):
		return grid
	var index: Dictionary = s.maps[map_id].blight; var free: Array = []; var seen: Dictionary = {}
	for c in cells:
		var passable := blight_passable(grid.value, c)
		if not Result.is_ok(passable):
			return passable
		var key := Grid.cell_key(c)
		if passable.value and not index.has(key) and not seen.has(key):
			seen[key] = true; free.append(c)
	if free.is_empty():
		return Result.success(null)
	var id := Ids.next_id(s, "patch")
	if not Result.is_ok(id):
		return id
	var patch := {"id": id.value, "rift": rift.id, "map": map_id, "cells": free, "sinceDay": s.clock.day}
	s.patches[id.value] = patch; rift.patches.append(id.value)
	for cell in free:
		index[Grid.cell_key(cell)] = {"rift": rift.id, "patch": id.value}
	var event: Dictionary = ctx.emit.call("PlaceBlighted", {"place": rift.site, "node": rift.site, "rift": rift.id, "patch": id.value, "cells": free.size()})
	if not Result.is_ok(event):
		return event
	var updated := Places.places_daily2(s, ctx)
	return Result.success(patch) if Result.is_ok(updated) else updated

static func ensure_core(s: Dictionary, ctx: Dictionary, rift: Dictionary, radius: int = 0) -> Dictionary:
	var core: Variant = s.patches.get(rift.patches[0] if not rift.patches.is_empty() else "")
	if core == null:
		var added := add_patch(s, ctx, rift, [rift.at.cell])
		if not Result.is_ok(added):
			return added
		core = added.value
	if core == null:
		return Result.failure("rift core blocked: %s" % rift.id)
	var map := Grid.grid_of(ctx.world, rift.at.map)
	if not Result.is_ok(map):
		return map
	var index: Dictionary = s.maps[map.value.id].blight
	for cell in Grid.cells_within(map.value, rift.at.cell, radius):
		var passable := blight_passable(map.value, cell)
		if not Result.is_ok(passable):
			return passable
		var key := Grid.cell_key(cell)
		if not passable.value or index.has(key):
			continue
		core.cells.append(cell); index[key] = {"rift": rift.id, "patch": core.id}
	return Places.places_daily2(s, ctx)

static func grow_patch(s: Dictionary, ctx: Dictionary, rift: Dictionary) -> Dictionary:
	var def: Variant = ctx.world.get_def("rift", rift.family)
	if def == null:
		for d in ctx.world.all("rift"):
			if d.family == rift.family:
				def = d; break
	if def == null or def.family == "alien":
		return Result.success(null)
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	var cfg: Dictionary = rules.value.blight
	var map := Grid.grid_of(ctx.world, rift.at.map)
	if not Result.is_ok(map):
		return map
	var index: Dictionary = s.maps[map.value.id].blight; var owned: Dictionary = {}
	for id in rift.patches:
		for c in s.patches.get(id, {}).get("cells", []):
			owned[Grid.cell_key(c)] = true
	var error: Array = []
	var allow := func(c: Dictionary) -> bool:
		var p := blight_passable(map.value, c)
		if not Result.is_ok(p):
			error.append(p); return false
		return p.value and not index.has(Grid.cell_key(c))
	var weight := func(c: Dictionary) -> float:
		var t := Grid.terrain_at(map.value, c)
		if not Result.is_ok(t):
			error.append(t); return 0.0
		return float(t.value.riftAffinity) * float(cfg.familyAffinity.get(def.family, {}).get(t.value.id.get_slice("/", t.value.id.get_slice_count("/") - 1), 1))
	var edge := Grid.frontier(map.value, owned)
	if not Result.is_ok(edge):
		return edge
	var candidates: Array = edge.value.filter(func(c: Dictionary) -> bool: return allow.call(c) and weight.call(c) > 0)
	if not error.is_empty():
		return error[0]
	if candidates.is_empty():
		return Result.success(null)
	var seed := Rng.pick_weighted(s.rng, candidates, weight)
	if not Result.is_ok(seed):
		return seed
	var count := Rng.next_int(s.rng, cfg.patchSize[1] - cfg.patchSize[0] + 1)
	if not Result.is_ok(count):
		return count
	var cells := Grid.flood_fill(map.value, seed.value, cfg.patchSize[0] + count.value, allow, s.rng)
	if not error.is_empty():
		return error[0]
	if not Result.is_ok(cells):
		return cells
	return add_patch(s, ctx, rift, cells.value)

static func remove_patch(s: Dictionary, ctx: Dictionary, id: String) -> Dictionary:
	var patch: Variant = s.patches.get(id)
	if patch == null or patch.get("origin") == "event":
		return Result.success(false)
	for cell in patch.cells:
		s.maps[patch.map].blight.erase(Grid.cell_key(cell))
	var rift: Variant = s.rifts.get(patch.rift)
	if rift != null:
		rift["patches"] = rift.patches.filter(func(p: String) -> bool: return p != id)
	s.patches.erase(id)
	var site: Variant = rift.site if rift != null else Undefined.value()
	var payload := {"node": site, "place": site, "rift": patch.rift, "patch": id, "patches": 1}
	var event: Dictionary = ctx.emit.call("PlaceReclaimed", payload)
	if not Result.is_ok(event):
		return event
	var updated := Places.places_daily2(s, ctx)
	return Result.success(true) if Result.is_ok(updated) else updated

static func clear_place_blight(s: Dictionary, ctx: Dictionary, place: String, rift_id: String = "") -> Dictionary:
	var def := Places.require_place(s, ctx, place)
	if not Result.is_ok(def):
		return def
	var cells := Grid.footprint_of(def.value)
	if not Result.is_ok(cells):
		return cells
	var targets: Array = []
	for p in s.patches.values():
		var ps: Array = s.rifts.get(p.rift, {}).get("patches", [])
		if p.get("origin") == "event" or p.map != def.value.map or rift_id != "" and p.rift != rift_id or not ps.is_empty() and ps[0] == p.id:
			continue
		var near := false
		for c in p.cells:
			for f in cells.value:
				if Grid.chebyshev(c, f) <= 1:
					near = true
		if near:
			targets.append(p)
	for p in targets:
		var r := remove_patch(s, ctx, p.id)
		if not Result.is_ok(r):
			return r
	return Result.success(targets.size())
