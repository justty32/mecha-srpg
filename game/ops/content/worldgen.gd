extends RefCounted
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Ctx = preload("res://game/ops/content/check_context.gd")
const NumberText = preload("res://game/core/number_text.gd")

static func valid_glyph(glyph: String) -> bool:
	return glyph.length() == 1 and glyph not in ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "\r", "\n"]

static func _quoted(value: Variant) -> String:
	return JSON.stringify(value)

static func encode_row(cells: Array) -> Dictionary:
	var result := ""; var start := 0
	while start < cells.size():
		var glyph: String = cells[start]
		if not valid_glyph(glyph): return Result.failure("invalid RLE glyph: %s" % _quoted(glyph))
		var end := start + 1
		while end < cells.size() and cells[end] == glyph: end += 1
		result += glyph + ("" if end - start == 1 else str(end - start)); start = end
	return Result.success(result)

static func decode_row(row: Variant, width: Variant) -> Dictionary:
	if not row is String: return Result.failure("RLE row must be a string")
	if not Ctx.integer(width, true) or width <= 0: return Result.failure("invalid row width")
	var cells: Array = []; var i := 0
	while i < row.length():
		var glyph: String = row[i]; i += 1
		if not valid_glyph(glyph): return Result.failure("invalid RLE glyph: %s" % _quoted(glyph))
		var digits := ""
		while i < row.length() and row[i] >= "0" and row[i] <= "9": digits += row[i]; i += 1
		var count: float = NumberText.number(digits) if digits != "" else 1.0
		if not Ctx.integer(count, true) or count <= 0 or cells.size() + count > width: return Result.failure("invalid RLE count/width")
		for n in int(count): cells.append(glyph)
	if cells.size() != width: return Result.failure("row width %s != %s" % [cells.size(), int(width)])
	return Result.success(cells)

static func random_source(seed: int) -> Callable:
	var state: Array = [seed & 0xffffffff]
	return func() -> float:
		state[0] = (int(state[0]) + 0x6d2b79f5) & 0xffffffff
		var value: int = ((int(state[0]) ^ (int(state[0]) >> 15)) * (int(state[0]) | 1)) & 0xffffffff
		value ^= (value + (((value ^ (value >> 7)) * (value | 61)) & 0xffffffff)) & 0xffffffff
		return float((value ^ (value >> 14)) & 0xffffffff) / 4294967296.0

static func sketch_rows(text: String, width: int, height: int, legend: Dictionary, blank: bool = false) -> Dictionary:
	var normalized := text.replace("\r\n", "\n").trim_suffix("\n")
	var rows: Array = []
	for row in normalized.split("\n"):
		var chars: Array = []
		for glyph in row: chars.append(glyph)
		rows.append(chars)
	if rows.size() != height or rows.any(func(row: Array) -> bool: return row.size() != width): return Result.failure("sketch must be %s×%s" % [width, height])
	if not legend.keys().all(func(glyph: String) -> bool: return valid_glyph(glyph)): return Result.failure("legend keys must be non-digit single characters")
	for row in rows:
		for glyph in row:
			if not (blank and glyph == " " or legend.has(glyph)): return Result.failure("unknown sketch glyph %s" % _quoted(glyph))
	return Result.success(rows)

static func footprint_of(place: Dictionary) -> Dictionary:
	if place.has("footprint"):
		if not place.footprint is Array or place.footprint.is_empty(): return Result.failure("empty/invalid footprint")
		return Result.success(place.footprint)
	var size: Variant = place.get("size", 1)
	if not Ctx.integer(size, true) or size <= 0 or int(size) % 2 != 1: return Result.failure("size must be a positive odd integer")
	return Grid.footprint_of(place)

static func generate_map(config: Dictionary, terrain_text: String, region_text: Variant = null) -> Dictionary:
	var map: Dictionary = config.map; var scale: Variant = config.scale; var noise_rate: Variant = config.noiseRate
	if not Ctx.integer(map.get("width"), true) or map.width <= 0 or not Ctx.integer(map.get("height"), true) or map.height <= 0: return Result.failure("invalid dimensions")
	if not Ctx.integer(scale, true) or scale <= 0: return Result.failure("invalid scale")
	if not Ctx.integer(config.get("seed"), true): return Result.failure("seed must be an integer")
	if not (noise_rate is int or noise_rate is float) or not is_finite(float(noise_rate)) or noise_rate < 0 or noise_rate > 1: return Result.failure("noiseRate must be in [0,1]")
	var sw: int = int(ceil(float(map.width) / scale)); var sh: int = int(ceil(float(map.height) / scale))
	var sketch := sketch_rows(terrain_text, sw, sh, map.legend)
	if not Result.is_ok(sketch): return sketch
	var source: Array = []
	for y in int(map.height):
		var row: Array = []
		for x in int(map.width): row.append(sketch.value[int(floor(float(y) / scale))][int(floor(float(x) / scale))])
		source.append(row)
	var locked: Dictionary = {}
	for site in config.sites:
		var terrain: Variant = map.legend.get(site.glyph)
		if not terrain or terrain in ["wterrain/tidesea", "wterrain/cloudwall"]: return Result.failure("site glyph must be stoppable")
		var cells := footprint_of(site)
		if not Result.is_ok(cells): return cells
		for c in cells.value:
			if not Grid.in_bounds(map, c): return Result.failure("site outside map")
			source[int(c.y)][int(c.x)] = site.glyph; locked[Grid.cell_key(c)] = true
	var random := random_source(int(config.seed)); var rows: Array = []
	for y in int(map.height):
		var row: Array = []
		for x in int(map.width):
			var glyph: String = source[y][x]
			if locked.has(Grid.cell_key({"x": x, "y": y})): row.append(glyph); continue
			var boundary: Array = []
			for pos in [[x - 1, y], [x + 1, y], [x, y - 1], [x, y + 1]]:
				if Grid.in_bounds(map, {"x": pos[0], "y": pos[1]}) and source[pos[1]][pos[0]] != glyph: boundary.append(source[pos[1]][pos[0]])
			row.append(boundary[int(floor(random.call() * boundary.size()))] if not boundary.is_empty() and random.call() < noise_rate else glyph)
		var encoded := encode_row(row)
		if not Result.is_ok(encoded): return encoded
		rows.append(encoded.value)
	var cloned := Clone.clone_value(map)
	if not Result.is_ok(cloned): return cloned
	var result: Dictionary = cloned.value; result["base"] = {"rows": rows}
	if config.has("regionSketch"):
		if region_text == null or not config.has("regionLegend"): return Result.failure("missing region sketch/legend")
		var regions := sketch_rows(region_text, sw, sh, config.regionLegend, true)
		if not Result.is_ok(regions): return regions
		rows = []
		for y in int(map.height):
			var row: Array = []
			for x in int(map.width): row.append(regions.value[int(floor(float(y) / scale))][int(floor(float(x) / scale))])
			var encoded := encode_row(row)
			if not Result.is_ok(encoded): return encoded
			rows.append(encoded.value)
		result["region"] = {"legend": config.regionLegend.duplicate(), "rows": rows}
	return Result.success(result)

static func generate_file(config_path: String, out: String) -> Dictionary:
	return load("res://game/ops/content/worldgen_io.gd").generate_file(config_path, out)

static func check_world(root: String) -> Array:
	return load("res://game/ops/content/worldgen_check.gd").check_world(root)

static func main(args: Array) -> int:
	return load("res://game/ops/content/worldgen_io.gd").main(args)
