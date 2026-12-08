extends RefCounted
const Result = preload("res://game/core/result.gd")
const Files = preload("res://game/platform/content_files.gd")
const Generator = preload("res://game/ops/content/worldgen.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Ctx = preload("res://game/ops/content/check_context.gd")

static func _read_folder(root: String, folder: String, kind: String, errors: Array) -> Array:
	var values: Array = []; var ids: Dictionary = {}; var path := root.path_join(folder); var dir := DirAccess.open(path)
	if dir == null: errors.append("%s: %s" % [folder, error_string(DirAccess.get_open_error())]); return values
	var files := dir.get_files(); files.sort()
	for file in files:
		if not file.ends_with(".json"): continue
		var label := "%s/%s" % [folder, file]; var read := Files.read_json(path.path_join(file))
		if not read.ok: errors.append("%s: %s" % [label, read.error]); continue
		if not read.value is Dictionary: errors.append(label + ": expected object"); continue
		var value: Dictionary = read.value
		if value.get("id") != "%s/%s" % [kind, file.trim_suffix(".json")]: errors.append(label + ": id differs from kind/filename"); continue
		if ids.has(value.id): errors.append(label + ": duplicate id"); continue
		ids[value.id] = true; values.append(value)
	return values

static func _decode_layer(layer: Variant, legend: Dictionary, map: Dictionary, blank: bool = false) -> Dictionary:
	if not layer is Dictionary or not layer.get("rows") is Array or layer.rows.size() != map.height: return Result.failure("wrong row count")
	var rows: Array = []
	for row in layer.rows:
		var decoded := Generator.decode_row(row, map.width)
		if not decoded.ok: return decoded
		if not decoded.value.all(func(c: String) -> bool: return blank and c == " " or legend.has(c)): return Result.failure("unknown layer glyph")
		rows.append(decoded.value)
	return Result.success(rows)

static func _map(map: Dictionary, terrain_ids: Dictionary, regions: Array) -> Dictionary:
	if not Ctx.integer(map.get("width"), true) or map.width <= 0 or not Ctx.integer(map.get("height"), true) or map.height <= 0: return Result.failure("invalid dimensions")
	if not map.get("legend") is Dictionary or map.legend.is_empty(): return Result.failure("missing legend")
	for glyph in map.legend:
		if not Generator.valid_glyph(glyph): return Result.failure("invalid legend glyph")
		if not terrain_ids.has(map.legend[glyph]): return Result.failure("missing terrain %s" % map.legend[glyph])
	if map.get("fog") not in ["charted", "dark"]: return Result.failure("invalid fog")
	if not map.get("darkRects", []) is Array: return Result.failure("invalid darkRects")
	for rect in map.get("darkRects", []):
		if not Grid.in_bounds(map, rect) or not Ctx.integer(rect.get("w")) or rect.w <= 0 or not Ctx.integer(rect.get("h")) or rect.h <= 0 or rect.x + rect.w > map.width or rect.y + rect.h > map.height: return Result.failure("invalid dark rectangle")
	var rows := _decode_layer(map.get("base"), map.legend, map)
	if not rows.ok: return rows
	if map.get("region"):
		if not map.region.get("legend") is Dictionary or not map.region.legend.keys().all(func(glyph: String) -> bool: return Generator.valid_glyph(glyph)): return Result.failure("invalid region legend")
		var decoded := _decode_layer(map.region, map.region.legend, map, true)
		if not decoded.ok: return decoded
		var definitions: Variant = null
		for r in regions:
			if r.map == map.id: definitions = r.get("regions"); break
		if not definitions is Dictionary: return Result.failure("missing regions definition")
		for key in map.region.legend.values():
			if not definitions.has(key): return Result.failure("missing region %s" % key)
	return Result.success({"map": map, "rows": rows.value})

static func _place(place: Dictionary, decoded: Dictionary, occupied: Dictionary, valid: Dictionary, charted: Dictionary) -> Dictionary:
	var grid: Variant = decoded.get(place.get("map", ""))
	if grid == null: return Result.failure("missing/invalid map")
	if place.get("kind") not in ["city", "port", "ruin", "outpost", "rift-site", "lunar-base", "beacon"]: return Result.failure("invalid place kind")
	if not place.get("at") is Dictionary or not Grid.in_bounds(grid.map, place.at): return Result.failure("place outside map")
	var fp := Generator.footprint_of(place)
	if not fp.ok: return fp
	if not fp.value.any(func(c: Dictionary) -> bool: return c.x == place.at.x and c.y == place.at.y): return Result.failure("footprint must contain at")
	for c in fp.value:
		if not Grid.in_bounds(grid.map, c): return Result.failure("footprint outside map")
		var terrain: String = grid.map.legend[grid.rows[int(c.y)][int(c.x)]]
		if terrain == "wterrain/cloudwall" or terrain == "wterrain/tidesea" and place.kind != "port": return Result.failure("place on forbidden terrain")
		var key: String = "%s:%s" % [place.map, Grid.cell_key(c)]
		if occupied.has(key): return Result.failure("footprint overlap with %s" % occupied[key])
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var neighbor: Variant = occupied.get("%s:%s" % [place.map, Grid.cell_key({"x": c.x + dx, "y": c.y + dy})])
				if neighbor and neighbor != place.id: return Result.failure("footprints need one-cell gap from %s" % neighbor)
		occupied[key] = place.id
	valid[place.id] = true
	if grid.map.fog == "charted" and not grid.map.get("darkRects", []).any(func(r: Dictionary) -> bool: return place.at.x >= r.x and place.at.x < r.x + r.w and place.at.y >= r.y and place.at.y < r.y + r.h): charted[place.map] = true
	return Result.success(null)

static func check_world(root: String) -> Array:
	var errors: Array = []
	var terrains := _read_folder(root, "wterrains", "wterrain", errors); var maps := _read_folder(root, "maps", "map", errors)
	var regions := _read_folder(root, "regions", "regions", errors); var places := _read_folder(root, "places", "place", errors); var lanes := _read_folder(root, "lanes", "lane", errors)
	var terrain_ids: Dictionary = {}; var decoded: Dictionary = {}
	for t in terrains: terrain_ids[t.id] = true
	if maps.is_empty(): errors.append("maps: no definitions")
	if terrains.is_empty(): errors.append("wterrains: no definitions")
	for map in maps:
		var result := _map(map, terrain_ids, regions)
		if result.ok: decoded[map.id] = result.value
		else: errors.append("%s: %s" % [map.id, result.error])
	var occupied: Dictionary = {}; var valid_places: Dictionary = {}; var charted: Dictionary = {}
	for place in places:
		var result := _place(place, decoded, occupied, valid_places, charted)
		if not result.ok: errors.append("%s: %s" % [place.id, result.error])
	for lane in lanes:
		if not lane.get("a") is String or not valid_places.has(lane.a): errors.append("%s: missing/invalid lane endpoint a" % lane.id); continue
		if not lane.get("b") is String or not valid_places.has(lane.b): errors.append("%s: missing/invalid lane endpoint b" % lane.id)
	for item in decoded.values():
		if (item.map.fog == "dark" or not item.map.get("darkRects", []).is_empty()) and not charted.has(item.map.id): errors.append("%s: dark map needs a charted place" % item.map.id)
	return errors
