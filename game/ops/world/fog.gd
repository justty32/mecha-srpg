extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")
const Blight = preload("res://game/ops/world/blight.gd")

static func visible_cells(s: Dictionary, ctx: Dictionary, map_id: String) -> Dictionary:
	var map := Grid.grid_of(ctx.world, map_id)
	if not Result.is_ok(map):
		return map
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	var cfg: Dictionary = rules.value.grid; var visible: Dictionary = {}
	var add := func(cell: Dictionary, radius: float) -> void:
		for c in Grid.cells_within(map.value, cell, maxf(0, floor(radius))):
			visible[Grid.cell_key(c)] = true
	if s.ship.pos.map == map.value.id:
		var terrain := Grid.terrain_at(map.value, s.ship.pos.cell)
		if not Result.is_ok(terrain):
			return terrain
		add.call(s.ship.pos.cell, cfg.sight + terrain.value.sight + (2 if "moon" in map.value.id or "selene" in map.value.id else 0))
	for p in Places.all_places(s, ctx):
		if p.map != map.value.id or not p.services.any(func(id: String) -> bool: return id.ends_with("/uplink")):
			continue
		var owner: Variant = s.places.get(p.id, {}).get("ownerOverride", p.get("owner")); var faction: Variant = null
		for f in ctx.world.all("faction-ops"):
			if f.id == owner or f.faction == owner or not owner and p.id in s.factions.get(f.id, {}).get("territoryNow", []):
				faction = f; break
		var id: String = faction.id if faction != null else owner if owner != null else ""
		if s.factions.get(id, {}).get("rep", -1 if owner else 0) >= 0:
			add.call(p.at, cfg.uplinkSight)
	for info in s.get("reveals", []):
		if info.until < s.clock.day or info.get("cell", {}).get("map", info.get("map")) != map.value.id:
			continue
		if info.get("cell"):
			add.call(info.cell.cell, info.radius)
		if info.get("region"):
			var region: int = map.value.regionKeys.find(info.region)
			if region > 0:
				for i in map.value.region.size():
					if map.value.region[i] == region:
						add.call({"x": i % int(map.value.width), "y": int(floor(float(i) / map.value.width))}, info.radius)
	return Result.success(visible)

static func refresh_fog(s: Dictionary, ctx: Dictionary) -> Dictionary:
	s["reveals"] = s.get("reveals", []).filter(func(info: Dictionary) -> bool: return info.until >= s.clock.day)
	var actors: Array = s.actors.values(); Collation.stable_sort(actors, _collation_39)
	var maps: Array = s.maps.keys(); maps.sort()
	for map_id in maps:
		var known: Dictionary = s.maps[map_id].known
		var visible := visible_cells(s, ctx, map_id)
		if not Result.is_ok(visible):
			return visible
		var by_cell: Dictionary = {}; var observed: Dictionary = {}
		for actor in actors:
			var key := Grid.cell_key(actor.pos.cell)
			if actor.pos.map == map_id and visible.value.has(key):
				actor["lastSeenByPlayer"] = s.clock.day
				if not by_cell.has(key):
					by_cell[key] = []
				by_cell[key].append(actor); observed[actor.id] = key
		for key in known:
			var snapshot: Dictionary = known[key]
			snapshot["actors"] = snapshot.actors.filter(func(id: String) -> bool: return not observed.has(id) or observed[id] == key)
			if snapshot.has("actorSnapshots"):
				snapshot["actorSnapshots"] = snapshot.actorSnapshots.filter(func(a: Dictionary) -> bool: return not observed.has(a.id) or observed[a.id] == key)
		for key in visible.value:
			var seen: Array = by_cell.get(key, [])
			var parsed := Grid.parse_cell_key(key)
			if not Result.is_ok(parsed):
				return parsed
			var blight := Blight.blight_at(s, ctx, {"map": map_id, "cell": parsed.value, "region": ""})
			if not Result.is_ok(blight):
				return blight
			var cloned := Clone.clone_value(seen)
			if not Result.is_ok(cloned): return cloned
			var snapshot := {"day": s.clock.day, "actors": seen.map(func(a: Dictionary) -> String: return a.id), "actorSnapshots": cloned.value}
			if blight.value != null:
				snapshot["blight"] = blight.value
			known[key] = snapshot
	return Result.success(null)

static func reveal(s: Dictionary, ctx: Dictionary, input: Dictionary) -> Dictionary:
	var map_id: String = input.get("cell", {}).get("map", input.get("map", s.ship.pos.map))
	var def: Variant = ctx.world.get_def("map", map_id)
	var days: Variant = input.get("days"); var radius: Variant = input.get("radius")
	if def == null or not (days is int or days is float) or not is_finite(float(days)) or floor(float(days)) != days or days <= 0 or not (radius is int or radius is float) or not is_finite(float(radius)) or radius < 0:
		return Result.success(false)
	var map := Grid.grid_of(ctx.world, def.id)
	if not Result.is_ok(map):
		return map
	if input.get("cell") and not Grid.in_bounds(map.value, input.cell.cell) or not input.get("cell") and (not input.get("region") or input.region not in map.value.regionKeys):
		return Result.success(false)
	if not s.has("reveals"):
		s["reveals"] = []
	var cloned := Clone.clone_value(input)
	if not Result.is_ok(cloned): return cloned
	var info: Dictionary = cloned.value; info["map"] = def.id
	if input.get("cell"):
		var cell := Clone.clone_value(input.cell)
		if not Result.is_ok(cell): return cell
		info["cell"] = cell.value; info.cell["map"] = def.id
	info["until"] = s.clock.day + input.days - 1
	s.reveals.append(info)
	var refreshed := refresh_fog(s, ctx)
	return Result.success(true) if Result.is_ok(refreshed) else refreshed

static func known_actors(s: Dictionary) -> Array:
	var latest: Dictionary = {}
	for map in s.maps.values():
		for known in map.known.values():
			for actor in known.get("actorSnapshots", []):
				if not latest.has(actor.id) or latest[actor.id].day < known.day:
					latest[actor.id] = {"actor": actor, "day": known.day}
	var result: Array = latest.values(); Collation.stable_sort(result, _collation_40)
	return result


static func _collation_39(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.id, b.id) < 0


static func _collation_40(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.actor.id, b.actor.id) < 0
