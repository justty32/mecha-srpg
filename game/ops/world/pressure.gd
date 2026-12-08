extends RefCounted
const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")
const Rifts = preload("res://game/ops/world/rifts.gd")

static func poisson(rng: Dictionary, mean: float) -> Dictionary:
	if not is_finite(mean) or mean < 0: return Result.failure("invalid Poisson mean")
	var count := 0; var elapsed := 0.0
	while mean > 0:
		elapsed -= log(1.0 - Rng.next_float(rng))
		if elapsed >= mean: break
		count += 1
	return Result.success(count)

static func pressure_daily2(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules): return rules
	var cfg: Dictionary = rules.value.pressure; var cal: Dictionary = ctx.world.require_def("calendar", s.calendar)
	if not Result.is_ok(cal): return cal
	var patches: int = s.patches.values().filter(func(p: Dictionary) -> bool: return p.get("origin") != "event").size()
	s["pressure"] += cfg.daily + float(cfg.blightPerMonth) * patches / cal.value.daysPerMonth
	if s.clock.phase != "spring": return Result.success(null)
	var families: Array = ctx.world.all("rift")
	if families.is_empty(): return Result.success(null)
	var maps: Array = []; var total := 0.0
	for def in ctx.world.all("map"):
		var grid := Grid.grid_of(ctx.world, def.id)
		if not Result.is_ok(grid): return grid
		if def.riftRate > 0: maps.append({"def": def, "grid": grid.value}); total += grid.value.land * def.riftRate
	if total == 0: return Result.success(null)
	for pair in maps:
		var def: Dictionary = pair.def; var grid: Dictionary = pair.grid
		var count := poisson(s.rng, s.pressure * cfg.poissonScale * grid.land * def.riftRate / total)
		if not Result.is_ok(count): return count
		if count.value == 0: continue
		var cities: Array = []
		for p in Places.all_places(s, ctx):
			if p.map == def.id and p.kind == "city":
				var cells := Grid.footprint_of(p)
				if not Result.is_ok(cells): return cells
				cities.append_array(cells.value)
		var index: Dictionary = s.maps[def.id].blight
		var city_distance := func(cell: Dictionary) -> float:
			var d := INF
			for c in cities: d = minf(d, Grid.chebyshev(cell, c))
			return d
		var free := func(cell: Dictionary) -> bool:
			var t: Dictionary = grid.terrains[grid.base[Grid.idx(grid, cell)]]
			return not index.has(Grid.cell_key(cell)) and t.airCost != null and t.riftAffinity > 0
		var weight := func(cell: Dictionary) -> float:
			var t: Dictionary = grid.terrains[grid.base[Grid.idx(grid, cell)]]
			return t.riftAffinity * (1 + cfg.cityBiasPerPressure * s.pressure if city_distance.call(cell) <= 2 else 1)
		for n in int(count.value):
			var adjacent: Dictionary = {}
			for rift in s.rifts.values():
				if rift.phase == "closed" or rift.at.map != def.id: continue
				var owned: Dictionary = {}
				for id in rift.patches:
					for c in s.patches.get(id, {}).get("cells", []): owned[Grid.cell_key(c)] = true
				var frontier := Grid.frontier(grid, owned)
				if not Result.is_ok(frontier): return frontier
				for edge in frontier.value:
					for cell in Grid.cells_within(grid, edge, 3):
						var key := Grid.cell_key(cell)
						if free.call(cell) and not adjacent.has(key): adjacent[key] = {"cell": cell, "rift": rift.id}
			var use_adjacent: bool = Rng.next_float(s.rng) < cfg.adjacentChance; var cell: Variant = null; var source: Variant = null
			if use_adjacent and not adjacent.is_empty():
				var pick := Rng.pick_weighted(s.rng, adjacent.values(), func(c: Dictionary) -> float: return weight.call(c.cell))
				if not Result.is_ok(pick): return pick
				cell = pick.value.cell; source = pick.value.rift
			else:
				var wild: Array = []
				for y in int(grid.height):
					for x in int(grid.width):
						var c := {"x": x, "y": y}
						if free.call(c) and city_distance.call(c) >= 6: wild.append(c)
				if not wild.is_empty():
					var pick := Rng.pick_weighted(s.rng, wild, weight)
					if not Result.is_ok(pick): return pick
					cell = pick.value
			if cell == null: continue
			var family: Dictionary
			if source != null:
				var f := Rifts.rift_definition(ctx, s.rifts[source])
				if not Result.is_ok(f): return f
				family = f.value
			else:
				var pick := Rng.next_int(s.rng, families.size())
				if not Result.is_ok(pick): return pick
				family = families[pick.value]
			var limit: int = mini(cfg.widths.size(), 1 + int(floor(s.pressure / cfg.widthStep)))
			var picked := Rng.next_int(s.rng, limit)
			if not Result.is_ok(picked): return picked
			var at: Dictionary = load("res://game/ops/war/loc.gd").loc_at(ctx, def.id, cell)
			if not Result.is_ok(at): return at
			var opened := Rifts.open_rift(s, ctx, at.value, family, cfg.widths[picked.value])
			if not Result.is_ok(opened): return opened
	return Result.success(null)
