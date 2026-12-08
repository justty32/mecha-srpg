extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Rng = preload("res://game/core/rng.gd")
const Actors = preload("res://game/ops/world/actors.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")
const Move = preload("res://game/ops/world/move.gd")

static func distance(a: Dictionary, b: Dictionary) -> float:
	return Grid.chebyshev(a.cell, b.cell) if a.map == b.map else INF

static func hostile_between(s: Dictionary, ctx: Dictionary, a: Dictionary, b: Dictionary) -> bool:
	if a.faction == b.faction:
		return false
	if a.kind == "swarm" or b.kind == "swarm":
		return true
	var rel: GDScript = load("res://game/ops/war/relations.gd")
	var x: Variant = rel.faction_id(s, ctx, a.faction); var y: Variant = rel.faction_id(s, ctx, b.faction)
	var r: Variant = rel.relation(s, x, y) if x and y else null
	return r != null and r.state in ["war", "hostile"]

static func nearest(a: Dictionary, locs: Array) -> Variant:
	var same: Array = locs.filter(func(l: Dictionary) -> bool: return l.map == a.pos.map)
	Collation.stable_sort(same, _collation_34.bind(a.pos))
	return same[0] if not same.is_empty() else null

static func passable_cells(a: Dictionary, s: Dictionary, ctx: Dictionary, cells: Array) -> Dictionary:
	var result: Array = []
	for c in cells:
		var p := Actors.actor_passable(s, ctx, a, c)
		if not Result.is_ok(p):
			return p
		if p.value:
			result.append(c)
	return Result.success(result)

static func local_goal(a: Dictionary, s: Dictionary, ctx: Dictionary, rng: Dictionary, radius: float) -> Dictionary:
	var map := Grid.grid_of(ctx.world, a.pos.map)
	if not Result.is_ok(map):
		return map
	var cells := passable_cells(a, s, ctx, Grid.cells_within(map.value, a.pos.cell, radius).filter(func(c: Dictionary) -> bool: return Grid.cell_key(c) != Grid.cell_key(a.pos.cell)))
	if not Result.is_ok(cells):
		return cells
	if cells.value.is_empty():
		return Result.success(a.pos)
	var choice := Rng.next_int(rng, cells.value.size())
	if not Result.is_ok(choice):
		return choice
	return load("res://game/ops/war/loc.gd").loc_at(ctx, a.pos.map, cells.value[choice.value])

static func plan_actor(actor: Dictionary, s: Dictionary, ctx: Dictionary, rng: Dictionary) -> Dictionary:
	var cloned := Clone.clone_value(actor)
	if not Result.is_ok(cloned): return cloned
	var a: Dictionary = cloned.value; var def := Actors.actor_definition(ctx, a)
	if not Result.is_ok(def):
		return def
	var day: int = s.clock.day
	if a.get("lastPlanDay") == day:
		return Result.success(a)
	var docked := Move.is_safely_docked(s, ctx)
	if not Result.is_ok(docked):
		return docked
	var active: bool = not s.log.any(func(e: Dictionary) -> bool: return e.type == "CampaignEnd") and not docked.value
	var encounters: GDScript = load("res://game/ops/world/encounter.gd")
	var hostile: bool = encounters.actor_hostile(s, ctx, a)
	if (not active or not hostile) and "hunting-player" in a.flags:
		a["goal"] = {"type": "return", "target": a.home}; a["path"] = []; a["flags"] = a.flags.filter(func(f: String) -> bool: return f != "hunting-player")
	var places := Places.all_places(s, ctx); var cities: Array = []
	for p in places:
		if p.kind in ["city", "port", "lunar-base"]:
			var loc: Dictionary = load("res://game/ops/war/loc.gd").place_loc(s, ctx, p.id)
			if not Result.is_ok(loc):
				return loc
			cities.append(loc.value)
	var target: Variant = s.actors.get(a.goal.target, {}).get("pos") if a.goal.get("target") is String else a.goal.get("target")
	if Undefined.is_undefined(target): target = null
	var arrived: bool = target != null and distance(a.pos, target) == 0
	var stale: bool = day - a.get("lastMoveDay", a.born) >= def.value.behavior.maxIdleDays
	var avoid: bool = active and a.stance == "wary" and not hostile and a.pos.map == s.ship.pos.map
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	var contact: float = maxf(encounters.actor_contact(ctx, a), rules.value.grid.contact.air)
	if avoid and distance(a.pos, s.ship.pos) <= contact:
		var map := Grid.grid_of(ctx.world, a.pos.map)
		if not Result.is_ok(map):
			return map
		var away := passable_cells(a, s, ctx, Grid.cells_within(map.value, a.pos.cell, def.value.behavior.wanderRadius))
		if not Result.is_ok(away):
			return away
		away.value.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
			var dx := Grid.chebyshev(x, s.ship.pos.cell); var dy := Grid.chebyshev(y, s.ship.pos.cell)
			return dx > dy or dx == dy and (x.y < y.y or x.y == y.y and x.x < y.x))
		var at: Dictionary = load("res://game/ops/war/loc.gd").loc_at(ctx, a.pos.map, away.value[0]) if not away.value.is_empty() else Result.success(a.pos)
		if not Result.is_ok(at):
			return at
		target = at.value; a["goal"] = {"type": "flee", "target": target}
	else:
		var branch: Dictionary = load("res://game/ops/world/actor_goals.gd").choose(a, s, ctx, rng, {"def": def.value, "active": active, "hostile": hostile, "cities": cities, "places": places, "target": target, "arrived": arrived, "stale": stale})
		if not Result.is_ok(branch):
			return branch
		if branch.value.get("stop", false):
			return Result.success(a)
		target = branch.value.target
	if Undefined.is_undefined(target): target = null
	if a.goal.type != "hunt" or a.goal.get("target") is String:
		a["flags"] = a.flags.filter(func(f: String) -> bool: return f != "hunting-player")
	a["lastPlanDay"] = day
	if target == null or target.map != a.pos.map:
		a["path"] = []; return Result.success(a)
	var map := Grid.grid_of(ctx.world, a.pos.map)
	if not Result.is_ok(map):
		return map
	var passable := Actors.actor_passable(s, ctx, a, target.cell)
	if not Result.is_ok(passable):
		return passable
	if not passable.value:
		var safe := passable_cells(a, s, ctx, Grid.cells_within(map.value, target.cell, def.value.behavior.wanderRadius))
		if not Result.is_ok(safe):
			return safe
		safe.value.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
			var dx := Grid.chebyshev(x, target.cell); var dy := Grid.chebyshev(y, target.cell)
			if dx != dy: return dx < dy
			dx = Grid.chebyshev(x, a.pos.cell); dy = Grid.chebyshev(y, a.pos.cell)
			return dx < dy or dx == dy and (x.y < y.y or x.y == y.y and x.x < y.x))
		if safe.value.is_empty():
			a["path"] = []; return Result.success(a)
		var at: Dictionary = load("res://game/ops/war/loc.gd").loc_at(ctx, a.pos.map, safe.value[0])
		if not Result.is_ok(at):
			return at
		target = at.value
	if a.kind == "force":
		var destination := Clone.clone_value(target)
		if not Result.is_ok(destination): return destination
		a["destination"] = destination.value
	var old: Array = actor.get("path", [])
	if not avoid and not old.is_empty() and Grid.cell_key(old.back()) == Grid.cell_key(target.cell) and not stale:
		var all_safe := passable_cells(a, s, ctx, old)
		if not Result.is_ok(all_safe):
			return all_safe
		if all_safe.value.size() == old.size():
			return Result.success(a)
	var outside := func(c: Dictionary) -> bool: return Grid.chebyshev(c, s.ship.pos.cell) > minf(contact, distance(a.pos, s.ship.pos))
	var cost := Actors.actor_cost(s, ctx, a)
	if not Result.is_ok(cost):
		return cost
	var path: Dictionary
	if avoid:
		var route := Grid.find_path(map.value, a.pos.cell, target.cell, {"layer": a.get("layer", def.value.layer), "mp": a.mp}, func(c: Dictionary, base: float) -> Dictionary: return cost.value.call(c, base) if Grid.cell_key(c) == Grid.cell_key(a.pos.cell) or outside.call(c) else Result.success(null))
		if not Result.is_ok(route):
			return route
		path = Result.success(route.value.cells if route.value != null else [])
	else:
		path = Actors.actor_path(s, ctx, a, target)
	if not Result.is_ok(path):
		return path
	a["path"] = path.value
	if a.path.is_empty() and distance(a.pos, target) > 0 and a.kind != "force":
		var candidates := passable_cells(a, s, ctx, Grid.neighbors(map.value, a.pos.cell))
		if not Result.is_ok(candidates):
			return candidates
		var cells: Array = candidates.value.filter(func(c: Dictionary) -> bool: return not avoid or outside.call(c))
		if not cells.is_empty():
			var chosen := Rng.next_int(rng, cells.size())
			if not Result.is_ok(chosen):
				return chosen
			var at: Dictionary = load("res://game/ops/war/loc.gd").loc_at(ctx, a.pos.map, cells[chosen.value])
			if not Result.is_ok(at):
				return at
			a["path"] = [cells[chosen.value]]; a["goal"] = {"type": "goto", "target": at.value}
	return Result.success(a)


static func _collation_34(x: Dictionary, y: Dictionary, origin: Dictionary) -> bool:
	if distance(origin,x) < distance(origin,y): return true
	if distance(origin,x) > distance(origin,y): return false
	return Collation.default_compare(Grid.cell_key(x.cell), Grid.cell_key(y.cell)) < 0
