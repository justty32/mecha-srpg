extends RefCounted
const Grid = preload("res://game/ops/world/grid.gd")
const Ids = preload("res://game/core/ids.gd")

static func run(c: RefCounted) -> void:
	build_grids(c)
	check_places(c)

static func build_grids(c: RefCounted) -> void:
	for def in c.world.all("map"):
		for glyph in def.get("legend", {}): c.ref_check(def.legend[glyph], "%s.legend.%s" % [def.id, glyph], "wterrain")
		var built := Grid.build_grid_map(def, c.world.all("wterrain"))
		if built.ok: c.grids[def.id] = built.value
		else: c.errors.append("%s: %s" % [def.id, built.error])

static func check_places(c: RefCounted) -> void:
	var occupied: Dictionary = {}; var charted: Dictionary = {}
	for place in c.world.all("place"):
		c.ref_check(place.get("map"), "%s.map" % place.id, "map")
		var def: Variant = c.world.get_def("map", place.map); var map: Variant = c.grids.get(def.id) if def != null else null
		if map == null: continue
		var footprint := Grid.footprint_of(place)
		if not footprint.ok: c.errors.append("%s: %s" % [place.id, footprint.error]); continue
		for cell in [place.at] + footprint.value:
			if not Grid.in_bounds(map, cell): c.errors.append("%s: cell %s outside map" % [place.id, Grid.cell_key(cell)]); continue
			var terrain := Grid.terrain_at(map, cell)
			if not terrain.ok: c.errors.append("%s: %s" % [place.id, terrain.error]); continue
			var parsed: Variant = Ids.parse_id(terrain.value.id); var name: Variant = parsed.name if parsed != null else null
			if terrain.value.airCost == null and terrain.value.groundCost == null or name == "cloudwall" or name == "tidesea" and place.kind != "port": c.errors.append("%s: forbidden terrain %s at %s" % [place.id, terrain.value.id, Grid.cell_key(cell)])
		if not occupied.has(map.id): occupied[map.id] = {}
		for cell in footprint.value:
			var key := Grid.cell_key(cell); var other: Variant = occupied[map.id].get(key)
			if other and other != place.id: c.errors.append("%s: footprint overlaps %s at %s" % [place.id, other, key])
			occupied[map.id][key] = place.id
		if Grid.in_bounds(map, place.at) and not map.dark[Grid.idx(map, place.at)]: charted[map.id] = true
	for def in c.world.all("map"):
		if (def.get("fog") == "dark" or not def.get("darkRects", []).is_empty()) and c.grids.has(def.id) and not charted.has(def.id): c.errors.append("%s: dark map requires a place on a charted cell" % def.id)
