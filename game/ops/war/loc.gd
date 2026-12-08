extends RefCounted

const Result = preload("res://game/core/result.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")
const Undefined = preload("res://game/core/undefined.gd")
static var _paths: Dictionary = {}

static func loc_at(ctx: Dictionary, map_id: String, cell: Dictionary) -> Dictionary:
	var map: Dictionary = Grid.grid_of(ctx.world, map_id)
	if not Result.is_ok(map): return map
	var region: int = map.value.region[Grid.idx(map.value, cell)]
	return Result.success({"map": map.value.id, "region": map.value.regionKeys[region] if region < map.value.regionKeys.size() else "", "cell": cell.duplicate()})

static func place_loc(s: Dictionary, ctx: Dictionary, place: String) -> Dictionary:
	var def: Dictionary = Places.require_place(s, ctx, place)
	if not Result.is_ok(def): return def
	return loc_at(ctx, def.value.map, def.value.at)

static func place_at(s: Dictionary, ctx: Dictionary, loc: Dictionary) -> Dictionary:
	for p: Dictionary in Places.all_places(s, ctx):
		if p.map != loc.map: continue
		var cells: Dictionary = Grid.footprint_of(p)
		if not Result.is_ok(cells): return cells
		for c: Dictionary in cells.value:
			if c.x == loc.cell.x and c.y == loc.cell.y: return Result.success(p.id)
	return Result.success(null)

static func same_region(a: Dictionary, b: Dictionary) -> bool: return a.map == b.map and a.region == b.region

static func march_path(_s: Dictionary, ctx: Dictionary, from: Dictionary, to: Dictionary) -> Dictionary:
	if from.map != to.map: return Result.success(null)
	var identity: int = ctx.world.get_instance_id()
	if not _paths.has(identity) or _paths[identity].world.get_ref() != ctx.world: _paths[identity] = {"world": weakref(ctx.world), "paths": {}}
	var cache: Dictionary = _paths[identity].paths
	var key: String = "%s|%s|%s" % [from.map, Grid.cell_key(from.cell), Grid.cell_key(to.cell)]
	if cache.has(key): return Result.success(_copy_path(cache[key]) if cache[key] != null else null)
	var map: Dictionary = Grid.grid_of(ctx.world, from.map)
	if not Result.is_ok(map): return map
	var cfg: Dictionary = Places.world_rules(ctx)
	if not Result.is_ok(cfg): return cfg
	var path: Dictionary = Grid.find_path(map.value, from.cell, to.cell, {"layer": "ground", "mp": cfg.value.grid.groundMp})
	if not Result.is_ok(path): return path
	cache[key] = path.value.cells if path.value != null else null
	return Result.success(_copy_path(cache[key]) if cache[key] != null else null)

static func _copy_path(path: Array) -> Array:
	var copy: Array = []
	for cell: Dictionary in path: copy.append(cell.duplicate())
	return copy

static func march_step(_s: Dictionary, ctx: Dictionary, force: Dictionary) -> Dictionary:
	var route: Variant = force.get("path")
	if route == null or Undefined.is_undefined(route) or route.is_empty(): force["mpCarry"] = 0; return Result.success(true)
	var cfg: Dictionary = Places.world_rules(ctx)
	if not Result.is_ok(cfg): return cfg
	var mover: Dictionary = {"layer": "ground", "mp": cfg.value.grid.groundMp * force.speed}
	var map: Dictionary = Grid.grid_of(ctx.world, force.pos.map)
	if not Result.is_ok(map): return map
	var mp: float = mover.mp + force.get("mpCarry", 0)
	while not force.path.is_empty():
		var next: Dictionary = force.path[0]
		var cost: Dictionary = Grid.step_cost(map.value, mover, force.pos.cell, next)
		if not Result.is_ok(cost): return cost
		if cost.value == null or cost.value > mp: break
		mp -= cost.value
		var loc: Dictionary = loc_at(ctx, force.pos.map, next)
		if not Result.is_ok(loc): return loc
		force["pos"] = loc.value; force.path.pop_front()
	force["mpCarry"] = mp if not force.path.is_empty() else 0
	return Result.success(force.path.is_empty())
