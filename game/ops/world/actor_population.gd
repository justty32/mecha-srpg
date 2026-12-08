extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Rng = preload("res://game/core/rng.gd")
const Actors = preload("res://game/ops/world/actors.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")

static func owner(s: Dictionary, ctx: Dictionary, place: String, fallback: Variant = null) -> String:
	var raw: Variant = s.places.get(place, {}).get("ownerOverride", fallback)
	if raw:
		var id: Variant = load("res://game/ops/war/relations.gd").faction_id(s, ctx, raw)
		if id:
			return id
	var keys: Array = s.factions.keys(); keys.sort()
	for id in keys:
		if place in s.factions[id].territoryNow:
			return id
	return ""

static func _place_loc(s: Dictionary, ctx: Dictionary, id: String) -> Dictionary:
	return load("res://game/ops/war/loc.gd").place_loc(s, ctx, id)

static func _family(ctx: Dictionary, value: String) -> Variant:
	var family: Variant = ctx.world.get_def("rift", value)
	if family == null:
		for f in ctx.world.all("rift"):
			if f.family == value:
				return f
	return family

static func generate_population(s: Dictionary, ctx: Dictionary, initial: bool) -> Dictionary:
	if not s.flags.has("actorSerial"):
		s.flags["actorSerial"] = 0
	var places := Places.all_places(s, ctx)
	var patrol: Dictionary = ctx.world.require_def("actor", "actor/patrol")
	if not Result.is_ok(patrol):
		return patrol
	var caravan: Dictionary = ctx.world.require_def("actor", "actor/caravan")
	if not Result.is_ok(caravan):
		return caravan
	var band: Dictionary = ctx.world.require_def("actor", "actor/band")
	if not Result.is_ok(band):
		return band
	for p in places:
		if p.kind not in ["city", "port", "lunar-base"]:
			continue
		var faction := owner(s, ctx, p.id, p.get("owner"))
		if faction == "" or not patrol.value.spawn.get("perCity"):
			continue
		var home := _place_loc(s, ctx, p.id)
		if not Result.is_ok(home):
			return home
		if not s.actors.values().any(func(a: Dictionary) -> bool: return a.kind == "patrol" and p.id in a.flags):
			var spawned := Actors.spawn_actor(s, ctx, {"kind": "patrol", "at": home.value, "faction": faction, "flags": [p.id]})
			if not Result.is_ok(spawned):
				return spawned
	var markets: Array = places.filter(func(p: Dictionary) -> bool: return p.services.any(func(id: String) -> bool: return id.ends_with("service/market")))
	if initial or int(s.clock.day) % int(caravan.value.spawn.intervalDays) == 0:
		for a in markets:
			for b in markets:
				if a.id == b.id or a.map != b.map:
					continue
				var tag: String = "route:%s>%s" % [a.id, b.id]
				var current: int = s.actors.values().filter(func(actor: Dictionary) -> bool: return tag in actor.flags).size()
				var count: int = int(caravan.value.spawn.get("perRoute", 1)) - current
				if not initial:
					count = mini(1, count)
				for i in maxi(0, count):
					var home := _place_loc(s, ctx, a.id)
					if not Result.is_ok(home):
						return home
					var dest := _place_loc(s, ctx, b.id)
					if not Result.is_ok(dest):
						return dest
					var actor := Actors.spawn_actor(s, ctx, {"kind": "caravan", "at": home.value, "faction": owner(s, ctx, a.id, a.get("owner")), "goal": {"type": "trade", "target": dest.value}, "flags": [tag]})
					if not Result.is_ok(actor):
						return actor
					if actor.value == null:
						break
					actor.value["destination"] = dest.value
					if initial:
						var map := Grid.grid_of(ctx.world, a.map)
						if not Result.is_ok(map):
							return map
						var cost := Actors.actor_cost(s, ctx, actor.value)
						if not Result.is_ok(cost):
							return cost
						var path := Grid.find_path(map.value, a.at, b.at, {"layer": caravan.value.layer, "mp": caravan.value.mp}, cost.value)
						if not Result.is_ok(path):
							return path
						if path.value != null and not path.value.cells.is_empty():
							var at: Dictionary = load("res://game/ops/war/loc.gd").loc_at(ctx, a.map, path.value.cells[int(floor(float(i) * path.value.cells.size() / count))])
							if not Result.is_ok(at):
								return at
							actor.value["pos"] = at.value
	for f in ctx.world.all("faction-ops"):
		var faction: Variant = ctx.db.get_def("faction", f.faction)
		if "rival-hunters" not in f.tags and (faction == null or "rival-hunters" not in faction.tags):
			continue
		var home: Variant = null
		for id in s.factions.get(f.id, {}).get("territoryNow", []):
			for p in places:
				if p.id == id:
					home = p; break
			if home != null:
				break
		if home == null and not markets.is_empty():
			home = markets[0]
		if home == null:
			continue
		var n: int = band.value.spawn.get("perFaction", [0, 1])[1]
		var existing: int = s.actors.values().filter(func(a: Dictionary) -> bool: return a.kind == "band" and a.faction == f.id).size()
		for i in range(existing, n):
			var at := _place_loc(s, ctx, home.id)
			if not Result.is_ok(at):
				return at
			var spawned := Actors.spawn_actor(s, ctx, {"kind": "band", "at": at.value, "faction": f.id})
			if not Result.is_ok(spawned):
				return spawned
	var swarm: Dictionary = ctx.world.require_def("actor", "actor/swarm")
	if not Result.is_ok(swarm):
		return swarm
	var rifts: Array = s.rifts.values(); Collation.stable_sort(rifts, _collation_33)
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	for r in rifts:
		if r.phase != "anchored":
			continue
		var family: Variant = _family(ctx, r.family)
		if family == null or family.family == "mycelium":
			continue
		if not initial and (s.clock.phase != "spring" if family.family == "insect" else int(s.clock.day) % int(swarm.value.spawn.intervalDays) != 0):
			continue
		for i in int(swarm.value.spawn.get("perRift", 1)):
			var map := Grid.grid_of(ctx.world, r.at.map)
			if not Result.is_ok(map):
				return map
			var cells := Grid.cells_within(map.value, r.at.cell, swarm.value.behavior.wanderRadius)
			var at: Dictionary = Result.success(r.at)
			if not cells.is_empty():
				if not s.has("actorRng"):
					var cloned := Clone.clone_value(s.rng)
					if not Result.is_ok(cloned): return cloned
					s["actorRng"] = cloned.value
				var choice := Rng.next_int(s.actorRng, cells.size())
				if not Result.is_ok(choice):
					return choice
				at = load("res://game/ops/war/loc.gd").loc_at(ctx, r.at.map, cells[choice.value])
			if not Result.is_ok(at):
				return at
			var spawned := Actors.spawn_actor(s, ctx, {"kind": "swarm", "at": at.value, "faction": rules.value.places.insectOwner, "swarm": {"rift": r.id, "family": family.family, "grades": family.gradeByWidth.get(r.width, [r.width])}})
			if not Result.is_ok(spawned):
				return spawned
	return load("res://game/ops/world/actor_topup.gd").run(s, ctx)


static func _collation_33(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.id, b.id) < 0
