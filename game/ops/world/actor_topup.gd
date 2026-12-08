extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Result = preload("res://game/core/result.gd")
const Actors = preload("res://game/ops/world/actors.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")
const Population = preload("res://game/ops/world/actor_population.gd")

static func run(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var rules := Actors.actor_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	var alive := 0
	for a in s.actors.values():
		if a.get("expires", INF) <= s.clock.day or a.str <= 0 or a.get("swarm") and s.rifts.get(a.swarm.rift, {}).get("phase") == "closed":
			continue
		var passable := Actors.actor_passable(s, ctx, a, a.pos.cell)
		if not Result.is_ok(passable):
			return passable
		if passable.value:
			alive += 1
	var count: int = mini(rules.value.maxTopUp, maxi(0, int(rules.value.minPopulation) - alive))
	if count == 0:
		return Result.success(null)
	var places := Places.all_places(s, ctx)
	var cities: Array = places.filter(func(p: Dictionary) -> bool: return p.kind in ["city", "port", "lunar-base"] and Population.owner(s, ctx, p.id, p.get("owner")) != "")
	var rifts: Array = s.rifts.values().filter(func(r: Dictionary) -> bool: return r.phase == "anchored"); Collation.stable_sort(rifts, _collation_31)
	var loc: GDScript = load("res://game/ops/war/loc.gd")
	for n in count:
		var spawned: Variant = null
		for city in cities:
			if s.actors.values().any(func(a: Dictionary) -> bool: return a.kind == "patrol" and city.id in a.flags):
				continue
			var at: Dictionary = loc.place_loc(s, ctx, city.id)
			if not Result.is_ok(at):
				return at
			var a := Actors.spawn_actor(s, ctx, {"kind": "patrol", "at": at.value, "faction": Population.owner(s, ctx, city.id, city.get("owner")), "flags": [city.id, "population-top-up"]})
			if not Result.is_ok(a):
				return a
			spawned = a.value
			if spawned != null:
				break
		if spawned == null:
			for r in rifts:
				var family: Variant = Population._family(ctx, r.family)
				if family == null:
					continue
				var wr := Places.world_rules(ctx)
				if not Result.is_ok(wr):
					return wr
				var a := Actors.spawn_actor(s, ctx, {"kind": "swarm", "at": r.at, "faction": wr.value.places.insectOwner, "swarm": {"rift": r.id, "family": family.family, "grades": family.gradeByWidth.get(r.width, [r.width])}, "flags": ["population-top-up"]})
				if not Result.is_ok(a):
					return a
				spawned = a.value
				if spawned != null:
					break
		if spawned == null:
			var faction: Variant = null
			for f in ctx.world.all("faction-ops"):
				var fd: Variant = ctx.db.get_def("faction", f.faction)
				if "rival-hunters" in f.tags or fd != null and "rival-hunters" in fd.tags:
					faction = f.id; break
			var maps: Array = s.maps.keys(); maps.sort()
			for map_id in maps:
				var map := Grid.grid_of(ctx.world, map_id)
				if not Result.is_ok(map):
					return map
				for i in int(map.value.width * map.value.height):
					var cell := {"x": i % int(map.value.width), "y": int(floor(float(i) / map.value.width))}
					var t := Grid.terrain_at(map.value, cell)
					if not Result.is_ok(t):
						return t
					if t.value.groundCost == null or places.any(func(p: Dictionary) -> bool: return p.map == map_id and Grid.cell_key(p.at) == Grid.cell_key(cell)):
						continue
					var at: Dictionary = loc.loc_at(ctx, map_id, cell)
					if not Result.is_ok(at):
						return at
					var def := Actors.actor_definition(ctx, {"kind": "band"})
					if not Result.is_ok(def):
						return def
					var cost := Actors.actor_cost(s, ctx, {"kind": "band", "pos": at.value})
					if not Result.is_ok(cost):
						return cost
					var base: Variant = t.value.airCost if def.value.layer == "air" else t.value.groundCost
					var passable: Dictionary = cost.value.call(cell, INF if base == null else float(base))
					if not Result.is_ok(passable):
						return passable
					if passable.value == null:
						continue
					var input := {"kind": "band", "at": at.value, "flags": ["population-top-up"]}
					if faction != null:
						input["faction"] = faction
					var a := Actors.spawn_actor(s, ctx, input)
					if not Result.is_ok(a):
						return a
					spawned = a.value
					if spawned != null:
						break
				if spawned != null:
					break
		if spawned == null:
			break
	return Result.success(null)


static func _collation_31(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.id, b.id) < 0
