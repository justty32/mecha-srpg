extends RefCounted
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Rng = preload("res://game/core/rng.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")
const Blight = preload("res://game/ops/world/blight.gd")

## Caller 明確結束 state 的快取生命期；仍需使用的 state 不可釋放。
static func forget_state_cache(state: Dictionary, world: RefCounted) -> Dictionary:
	var removed := {"depth": 0, "route": 0}
	for kind: String in ["depth", "route"]:
		var key := "actor_%s_cache" % kind
		if not world.has_meta(key): continue
		var kept: Array = []
		for entry: Dictionary in world.get_meta(key):
			if is_same(entry.state, state): removed[kind] += 1
			else: kept.append(entry)
		if removed[kind] > 0: world.set_meta(key, kept)
	return removed

static func actor_rules(ctx: Dictionary) -> Dictionary:
	var r := Places.world_rules(ctx)
	return Result.success(r.value.actors) if Result.is_ok(r) else r

static func actor_definition(ctx: Dictionary, actor: Dictionary) -> Dictionary:
	return ctx.world.require_def("actor", actor.get("def", "actor/%s" % actor.kind))

static func actor_cost(s: Dictionary, ctx: Dictionary, actor: Dictionary) -> Dictionary:
	var layer: Variant = actor.get("layer")
	if layer == null:
		var def := actor_definition(ctx, actor)
		if not Result.is_ok(def):
			return def
		layer = def.value.layer
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	var map_id: String = actor.pos.map
	var map := Grid.grid_of(ctx.world, map_id)
	if not Result.is_ok(map): return map
	if not ctx.world.has_meta("actor_depth_cache"): ctx.world.set_meta("actor_depth_cache", [])
	var caches: Array = ctx.world.get_meta("actor_depth_cache")
	var cache: Variant = null
	for entry in caches:
		if is_same(entry.state, s): cache = entry; break
	if cache == null:
		cache = {"state": s, "day": s.clock.day, "count": s.patches.size(), "maps": {}}; caches.append(cache)
	elif cache.day != s.clock.day or cache.count != s.patches.size():
		cache["day"] = s.clock.day; cache["count"] = s.patches.size(); cache["maps"] = {}
	if not cache.maps.has(map.value.id):
		var depths: Dictionary = {}; var patch_depths: Dictionary = {}
		for key in s.maps.get(map.value.id, {}).get("blight", {}):
			var ref: Dictionary = s.maps[map.value.id].blight[key]; var patch: Variant = s.patches.get(ref.patch)
			if patch == null: continue
			if not patch_depths.has(patch.id):
				var depth := Blight.patch_depth(s, ctx, patch)
				if not Result.is_ok(depth): return depth
				patch_depths[patch.id] = depth.value
			var cell := Grid.parse_cell_key(key)
			if not Result.is_ok(cell): return cell
			depths[Grid.cell_key(cell.value)] = patch_depths[patch.id]
		cache.maps[map.value.id] = depths
	var depths: Dictionary = cache.maps[map.value.id]
	return Result.success(func(cell: Dictionary, base: float) -> Dictionary:
		var depth: Variant = depths.get(Grid.cell_key(cell))
		if depth == null:
			return Result.success(base)
		if layer == "ground" and depth != "shallow":
			return Result.success(null)
		return Result.success(maxf(base, rules.value.grid.blightCost[depth])))

static func actor_passable(s: Dictionary, ctx: Dictionary, actor: Dictionary, cell: Dictionary) -> Dictionary:
	var map := Grid.grid_of(ctx.world, actor.pos.map)
	if not Result.is_ok(map):
		return map
	if not Grid.in_bounds(map.value, cell):
		return Result.success(false)
	var def := actor_definition(ctx, actor)
	if not Result.is_ok(def):
		return def
	var layer: String = actor.get("layer", def.value.layer)
	var terrain := Grid.terrain_at(map.value, cell)
	if not Result.is_ok(terrain):
		return terrain
	var base: Variant = terrain.value.airCost if layer == "air" else terrain.value.groundCost
	if base == null:
		return Result.success(false)
	var cost := actor_cost(s, ctx, actor)
	if not Result.is_ok(cost):
		return cost
	var value: Dictionary = cost.value.call(cell, float(base))
	return Result.success(value.value != null) if Result.is_ok(value) else value

static func actor_path(s: Dictionary, ctx: Dictionary, a: Dictionary, target: Dictionary) -> Dictionary:
	if Grid.chebyshev(a.pos.cell, target.cell) == 1:
		return Result.success([target.cell.duplicate()])
	if Grid.cell_key(a.pos.cell) == Grid.cell_key(target.cell):
		return Result.success([])
	var def := actor_definition(ctx, a)
	if not Result.is_ok(def):
		return def
	var layer: String = a.get("layer", def.value.layer)
	if not ctx.world.has_meta("actor_route_cache"): ctx.world.set_meta("actor_route_cache", [])
	var caches: Array = ctx.world.get_meta("actor_route_cache")
	var cache: Variant = null
	for entry in caches:
		if is_same(entry.state, s): cache = entry; break
	if cache == null:
		cache = {"state": s, "day": s.clock.day, "paths": {}}; caches.append(cache)
	elif cache.day != s.clock.day:
		cache["day"] = s.clock.day; cache["paths"] = {}
	var key: String = "%s/%s/%s/%s" % [a.pos.map, layer, Grid.cell_key(a.pos.cell), Grid.cell_key(target.cell)]
	if cache.paths.has(key): return Result.success(cache.paths[key].map(func(c: Dictionary) -> Dictionary: return c.duplicate()))
	var map := Grid.grid_of(ctx.world, a.pos.map)
	if not Result.is_ok(map):
		return map
	var cost := actor_cost(s, ctx, a)
	if not Result.is_ok(cost):
		return cost
	var path := Grid.find_path(map.value, a.pos.cell, target.cell, {"layer": layer, "mp": a.mp}, cost.value)
	if not Result.is_ok(path): return path
	cache.paths[key] = path.value.cells if path.value != null else []
	return Result.success(cache.paths[key].map(func(c: Dictionary) -> Dictionary: return c.duplicate()))

static func spawn_actor(s: Dictionary, ctx: Dictionary, input: Dictionary) -> Dictionary:
	var rules := actor_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	if s.actors.size() >= rules.value.max:
		return Result.success(null)
	var def := actor_definition(ctx, input)
	if not Result.is_ok(def):
		return def
	if not s.flags.has("actorSerial"):
		s.flags["actorSerial"] = 0
	var id: String = input.get("id", "")
	if id == "":
		s.flags["actorSerial"] += 1; id = "actor-%s" % int(s.flags.actorSerial)
	if s.actors.has(id):
		return Result.success(s.actors[id])
	var pos := Clone.clone_value(input.at)
	if not Result.is_ok(pos): return pos
	var power: Variant = input.get("str")
	if power == null:
		if not s.has("actorRng"):
			var rng := Clone.clone_value(s.rng)
			if not Result.is_ok(rng): return rng
			s["actorRng"] = rng.value
		var rolled := Rng.roll_int(s.actorRng, def.value.str[0], def.value.str[1])
		if not Result.is_ok(rolled):
			return rolled
		power = rolled.value
	var goal := Clone.clone_value(input.get("goal", {"type": "idle"}))
	if not Result.is_ok(goal): return goal
	var home := Clone.clone_value(input.at)
	if not Result.is_ok(home): return home
	var actor := {"id": id, "def": def.value.id, "kind": input.kind, "faction": input.get("faction", ""), "pos": pos.value, "mp": def.value.mp, "layer": def.value.layer, "contact": def.value.contact, "str": power, "goal": goal.value, "stance": def.value.stance, "born": s.clock.day, "flags": input.get("flags", []).duplicate(), "home": home.value, "lastMoveDay": s.clock.day}
	for key in ["swarm", "operation"]:
		if input.has(key):
			if key == "swarm":
				var swarm := Clone.clone_value(input[key])
				if not Result.is_ok(swarm): return swarm
				actor[key] = swarm.value
			else: actor[key] = input[key]
	var passable := actor_passable(s, ctx, actor, actor.pos.cell)
	if not Result.is_ok(passable):
		return passable
	if not passable.value:
		return Result.success(null)
	if def.value.spawn.get("maxAge"):
		actor["expires"] = s.clock.day + def.value.spawn.maxAge
	s.actors[id] = actor
	var event: Dictionary = ctx.emit.call("ActorSpawned", {"actor": id, "kind": actor.kind, "faction": actor.faction, "loc": actor.pos})
	return Result.success(actor) if Result.is_ok(event) else event

static func despawn_actor(s: Dictionary, ctx: Dictionary, id: String, reason: String) -> Dictionary:
	var actor: Variant = s.actors.get(id)
	if actor == null:
		return Result.success(null)
	s.actors.erase(id)
	var event: Dictionary = ctx.emit.call("ActorDespawned", {"actor": id, "kind": actor.kind, "reason": reason})
	return Result.success(null) if Result.is_ok(event) else event

static func init_actors(s: Dictionary, ctx: Dictionary) -> Dictionary:
	if s.flags.get("actorsInitialized") or ctx.world.all("actor").is_empty():
		return Result.success(null)
	s.flags["actorsInitialized"] = 1
	var generated: Dictionary = load("res://game/ops/world/actor_population.gd").generate_population(s, ctx, true)
	if not Result.is_ok(generated):
		return generated
	s.flags["actorPopulationDay"] = s.clock.day
	return Result.success(null)

static func plan_actor(actor: Dictionary, s: Dictionary, ctx: Dictionary, rng: Dictionary) -> Dictionary:
	return load("res://game/ops/world/actor_plan.gd").plan_actor(actor, s, ctx, rng)

static func actors_daily2c(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var init := init_actors(s, ctx)
	if not Result.is_ok(init):
		return init
	if s.flags.get("actorPopulationDay") != s.clock.day:
		var generated: Dictionary = load("res://game/ops/world/actor_population.gd").generate_population(s, ctx, false)
		if not Result.is_ok(generated):
			return generated
		s.flags["actorPopulationDay"] = s.clock.day
	var keys: Array = s.actors.keys(); keys.sort()
	for id in keys:
		var a: Dictionary = s.actors[id]
		if a.get("expires", INF) <= s.clock.day or a.str <= 0 or a.get("swarm") and s.rifts.get(a.swarm.rift, {}).get("phase") == "closed":
			var gone := despawn_actor(s, ctx, id, "expired")
			if not Result.is_ok(gone):
				return gone
			continue
		if a.kind == "band" and a.goal.get("until") == s.clock.day:
			var event: Dictionary = ctx.emit.call("ContractContested", {"actor": id, "loc": a.pos})
			if not Result.is_ok(event):
				return event
		if not s.has("actorRng"):
			var rng := Clone.clone_value(s.rng)
			if not Result.is_ok(rng): return rng
			s["actorRng"] = rng.value
		var planned := plan_actor(a, s, ctx, s.actorRng)
		if not Result.is_ok(planned):
			return planned
		s.actors[id] = planned.value
	return Result.success(null)

static func actors_daily3(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var keys: Array = s.actors.keys(); keys.sort()
	for id in keys:
		if s.get("pendingEncounter", {}).get("actor") == id:
			continue
		var a: Dictionary = s.actors[id]; var def := actor_definition(ctx, a)
		if not Result.is_ok(def):
			return def
		var map := Grid.grid_of(ctx.world, a.pos.map)
		if not Result.is_ok(map):
			return map
		var mover := {"layer": a.get("layer", def.value.layer), "mp": a.mp}; var mp: float = a.mp + a.get("mpCarry", 0)
		var cost := actor_cost(s, ctx, a)
		if not Result.is_ok(cost):
			return cost
		while not a.get("path", []).is_empty():
			var next: Dictionary = a.path[0]; var step := Grid.step_cost(map.value, mover, a.pos.cell, next, cost.value)
			if not Result.is_ok(step):
				return step
			if step.value == null:
				a["path"] = []; break
			if step.value > mp:
				break
			var at: Dictionary = load("res://game/ops/war/loc.gd").loc_at(ctx, map.value.id, next)
			if not Result.is_ok(at):
				return at
			mp -= float(step.value); a["pos"] = at.value; a.path.pop_front(); a["lastMoveDay"] = s.clock.day
			if a.get("operation") and s.get("operations", {}).has(a.operation):
				var cloned := Clone.clone_value(a.pos)
				if not Result.is_ok(cloned): return cloned
				s.operations[a.operation].force["pos"] = cloned.value
			var contacts: Dictionary = load("res://game/ops/world/encounter.gd").check_actor_contacts(s, ctx, id)
			if not Result.is_ok(contacts):
				return contacts
			if s.get("pendingEncounter", {}).get("actor") == id:
				break
		a["mpCarry"] = mp if not a.get("path", []).is_empty() and not s.get("pendingEncounter") else 0
		var passable := actor_passable(s, ctx, a, a.pos.cell)
		if not Result.is_ok(passable):
			return passable
		var final: Dictionary = despawn_actor(s, ctx, id, "overrun") if not passable.value else load("res://game/ops/world/encounter.gd").check_actor_contacts(s, ctx, id)
		if not Result.is_ok(final):
			return final
	return Result.success(null)
