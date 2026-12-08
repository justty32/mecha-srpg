extends RefCounted
const Result = preload("res://game/core/result.gd")
const Ids = preload("res://game/core/ids.gd")
const Rng = preload("res://game/core/rng.gd")
const JsNumber = preload("res://game/core/js_number.gd")
const NumberText = preload("res://game/core/number_text.gd")
const Undefined = preload("res://game/core/undefined.gd")

static func cell_key(c: Dictionary) -> String:
	return "%s,%s" % [_number_string(float(c.x)), _number_string(float(c.y))]

static func _number_string(n: float) -> String:
	if is_nan(n): return "NaN"
	if is_inf(n): return "-Infinity" if n < 0 else "Infinity"
	return JsNumber.format_number(n)

static func parse_cell_key(k: String) -> Dictionary:
	var regex := RegEx.new()
	regex.compile("^-?\\d+,-?\\d+$")
	if regex.search(k) == null:
		return Result.failure("invalid cell key: %s" % k)
	return Result.success({"x": NumberText.number(k.get_slice(",", 0)), "y": NumberText.number(k.get_slice(",", 1))})

static func idx(map: Dictionary, c: Dictionary) -> int:
	return int(c.y) * int(map.width) + int(c.x)

static func in_bounds(map: Dictionary, c: Dictionary) -> bool:
	return floor(float(c.x)) == c.x and floor(float(c.y)) == c.y and c.x >= 0 and c.y >= 0 and c.x < map.width and c.y < map.height

static func decode_row(row: String, width: Variant) -> Dictionary:
	if not NumberText.is_safe_integer(width) or width < 0:
		return Result.failure("invalid row width")
	var result: Array = []
	var i := 0
	while i < row.length():
		var glyph := row[i]
		i += 1
		if glyph >= "0" and glyph <= "9":
			return Result.failure("RLE glyph cannot be a digit")
		var digits := ""
		while i < row.length() and row[i] >= "0" and row[i] <= "9":
			digits += row[i]
			i += 1
		var count: float = NumberText.number(digits) if digits != "" else 1.0
		if not NumberText.is_safe_integer(count) or count < 1 or result.size() + count > width:
			return Result.failure("decoded row length exceeds width %s or invalid run" % width)
		for n in int(count):
			result.append(glyph)
	if result.size() != width:
		return Result.failure("decoded row length %s != width %s" % [result.size(), width])
	return Result.success(result)

static func build_grid_map(def: Dictionary, terrains: Array) -> Dictionary:
	for key in ["width", "height"]:
		if not NumberText.is_safe_integer(def.get(key)) or def[key] < 1:
			return Result.failure("invalid map dimensions")
	if def.base.rows.size() != def.height:
		return Result.failure("base row count != height")
	if def.get("region") and def.region.rows.size() != def.height:
		return Result.failure("region row count != height")
	var used: Array = []
	var legend: Dictionary = {}
	for glyph in def.legend:
		var id: String = def.legend[glyph]
		var terrain: Variant = null
		for t in terrains:
			if t.id == id:
				terrain = t
				break
		var parsed: Variant = Ids.parse_id(id)
		if terrain == null and parsed != null and parsed.pack == null:
			for t in terrains:
				var p: Variant = Ids.parse_id(t.id)
				if p != null and p.name == parsed.name:
					terrain = t
					break
		if terrain == null:
			return Result.failure("missing wterrain %s" % id)
		var index: int = used.find(terrain)
		if index < 0:
			index = used.size()
			used.append(terrain)
		if index > 255:
			return Result.failure("too many map terrains")
		legend[glyph] = index
	var region_keys: Array = [""]
	for key in def.get("region", {}).get("legend", {}).values():
		if key and key not in region_keys:
			region_keys.append(key)
	if region_keys.size() > 65536:
		return Result.failure("too many regions")
	var length: int = int(def.width) * int(def.height)
	var base: Array = []; base.resize(length); base.fill(0)
	var region: Array = base.duplicate()
	var dark: Array = base.duplicate()
	var map := {"id": def.id, "width": def.width, "height": def.height, "base": base, "terrains": used, "region": region, "regionKeys": region_keys, "road": {}, "dark": dark, "land": 0}
	for y in int(def.height):
		var row := decode_row(def.base.rows[y], def.width)
		if not Result.is_ok(row):
			return row
		var regions: Variant = null
		if def.get("region"):
			var decoded := decode_row(def.region.rows[y], def.width)
			if not Result.is_ok(decoded):
				return decoded
			regions = decoded.value
		for x in int(def.width):
			var i: int = y * int(def.width) + x
			if not legend.has(row.value[x]):
				return Result.failure("base unknown glyph %s" % row.value[x])
			var terrain: int = legend[row.value[x]]
			base[i] = terrain
			var p: Variant = Ids.parse_id(used[terrain].id)
			if p == null or p.name != "tidesea":
				map["land"] += 1
			if regions != null and regions[x] != " ":
				if not def.region.legend.has(regions[x]):
					return Result.failure("region unknown glyph %s" % regions[x])
				region[i] = region_keys.find(def.region.legend[regions[x]])
	for c in def.get("road", []):
		if in_bounds(map, {"x": c[0], "y": c[1]}):
			map.road[int(c[1]) * int(map.width) + int(c[0])] = true
	if def.get("darkRects", []).is_empty() and def.get("fog") == "dark":
		dark.fill(1)
	for rect in def.get("darkRects", []):
		for y in range(maxi(0, int(rect.y)), mini(int(map.height), int(rect.y + rect.h))):
			for x in range(maxi(0, int(rect.x)), mini(int(map.width), int(rect.x + rect.w))):
				dark[y * int(map.width) + x] = 1
	return Result.success(map)

static func grid_of(world: RefCounted, map_id: String) -> Dictionary:
	var def: Dictionary = world.require_def("map", map_id)
	if not Result.is_ok(def):
		return def
	# WorldDB實例擁有自己的快取，不保留全域強引用。
	if not world.has_meta("ops_grid_cache"):
		world.set_meta("ops_grid_cache", {})
	var maps: Dictionary = world.get_meta("ops_grid_cache")
	if not maps.has(def.value.id):
		var built := build_grid_map(def.value, world.all("wterrain"))
		if not Result.is_ok(built):
			return built
		maps[def.value.id] = built.value
	return Result.success(maps[def.value.id])

static func terrain_at(map: Dictionary, c: Dictionary) -> Dictionary:
	if not in_bounds(map, c):
		return Result.failure("cell outside map: %s" % cell_key(c))
	return Result.success(map.terrains[map.base[idx(map, c)]])

static func neighbors(map: Dictionary, c: Dictionary) -> Array:
	var result: Array = []
	for y in range(int(c.y) - 1, int(c.y) + 2):
		for x in range(int(c.x) - 1, int(c.x) + 2):
			if (x != c.x or y != c.y) and in_bounds(map, {"x": x, "y": y}):
				result.append({"x": x, "y": y})
	return result

static func chebyshev(a: Dictionary, b: Dictionary) -> int:
	return maxi(absi(int(a.x) - int(b.x)), absi(int(a.y) - int(b.y)))

static func octile(a: Dictionary, b: Dictionary) -> int:
	var dx := absi(int(a.x) - int(b.x)); var dy := absi(int(a.y) - int(b.y))
	return 10 * maxi(dx, dy) + 4 * mini(dx, dy)

static func entry_cost(map: Dictionary, mover: Dictionary, c: Dictionary, cost: Callable = Callable()) -> Dictionary:
	var terrain := terrain_at(map, c)
	if not Result.is_ok(terrain):
		return terrain
	var base: Variant = terrain.value.get("airCost", Undefined.value()) if mover.layer == "air" else terrain.value.get("groundCost", Undefined.value())
	if base == null:
		return Result.success(null)
	var tc: Variant = _road_number(base) / 2.0 if mover.layer == "ground" and map.road.has(idx(map, c)) else base
	var value: Variant = cost.call(c, tc) if cost.is_valid() else tc
	if value is Dictionary and value.has("ok"):
		if not Result.is_ok(value):
			return value if value.get("ok") == false and value.get("error") is String else Result.failure("entry cost must be finite and nonnegative")
		value = value.value
		if value == null: return Result.success(null)
	if Undefined.is_undefined(value): return Result.success(null)
	if not (value is int or value is float) or not is_finite(float(value)) or value < 0:
		return Result.failure("entry cost must be finite and nonnegative")
	return Result.success(value)

# 僅原road除法做JS ToNumber；非road不得先洗掉來源型別。
static func _road_number(value: Variant) -> float:
	if value is int or value is float: return float(value)
	if value is bool: return 1.0 if value else 0.0
	if value == null: return 0.0
	if value is String: return NumberText.number(value)
	if value is Array: return NumberText.number(_array_text(value, []))
	return NAN

static func _array_text(value: Array, ancestors: Array) -> String:
	for ancestor: Array in ancestors:
		if is_same(value, ancestor): return ""
	ancestors.append(value)
	var texts := PackedStringArray()
	for item: Variant in value:
		if item == null or Undefined.is_undefined(item): texts.append("")
		elif item is Array: texts.append(_array_text(item, ancestors))
		elif item is String: texts.append(item)
		elif item is bool: texts.append("true" if item else "false")
		elif item is int or item is float: texts.append(_number_string(float(item)))
		else: texts.append("[object Object]")
	ancestors.pop_back()
	return ",".join(texts)

static func step_cost(map: Dictionary, mover: Dictionary, from: Dictionary, to: Dictionary, cost: Callable = Callable()) -> Dictionary:
	if not in_bounds(map, from) or not in_bounds(map, to) or chebyshev(from, to) != 1:
		return Result.success(null)
	var base := entry_cost(map, mover, to, cost)
	if not Result.is_ok(base) or base.value == null:
		return base
	return Result.success(floor(float(base.value) * 1.4 + 0.5) if from.x != to.x and from.y != to.y else base.value)

static func find_path(map: Dictionary, from: Dictionary, to: Dictionary, mover: Dictionary, cost: Callable = Callable()) -> Dictionary:
	return load("res://game/ops/world/grid_path.gd").find_path(map, from, to, mover, cost)

static func flood_fill(map: Dictionary, seed: Dictionary, size: Variant, allow: Callable, rng: Dictionary) -> Dictionary:
	if not (size is int or size is float) or not is_finite(float(size)) or floor(float(size)) != size or size < 0:
		return Result.failure("size must be a nonnegative integer")
	if size == 0 or not in_bounds(map, seed) or not allow.call(seed):
		return Result.success([])
	var result: Array = []; var pending: Array = [seed.duplicate()]; var seen := {cell_key(seed): true}
	while not pending.is_empty() and result.size() < size:
		var choice := Rng.next_int(rng, pending.size())
		if not Result.is_ok(choice):
			return choice
		var cell: Dictionary = pending[choice.value]
		pending[choice.value] = pending.back(); pending.pop_back(); result.append(cell)
		for next in neighbors(map, cell):
			var key := cell_key(next)
			if seen.has(key):
				continue
			seen[key] = true
			if allow.call(next):
				pending.append(next)
	return Result.success(result)

static func frontier(map: Dictionary, cells: Variant) -> Dictionary:
	var result: Dictionary = {}
	for key in cells:
		var parsed := parse_cell_key(key)
		if not Result.is_ok(parsed):
			return parsed
		for cell in neighbors(map, parsed.value):
			var next := cell_key(cell)
			if not cells.has(next):
				result[next] = cell
	var values: Array = result.values()
	values.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.y < b.y or a.y == b.y and a.x < b.x)
	return Result.success(values)

static func cells_within(map: Dictionary, center: Dictionary, radius: float) -> Array:
	var result: Array = []
	for y in range(maxi(0, int(ceil(center.y - radius))), mini(int(map.height) - 1, int(floor(center.y + radius))) + 1):
		for x in range(maxi(0, int(ceil(center.x - radius))), mini(int(map.width) - 1, int(floor(center.x + radius))) + 1):
			result.append({"x": x, "y": y})
	return result

static func footprint_of(def: Dictionary) -> Dictionary:
	if def.has("footprint"):
		return Result.success(def.footprint.map(func(c: Dictionary) -> Dictionary: return c.duplicate()))
	var size: Variant = def.get("size", 1)
	if not NumberText.is_safe_integer(size) or size < 1 or int(size) % 2 != 1:
		return Result.failure("place size must be a positive odd integer")
	var result: Array = []
	var radius: int = int(size - 1) >> 1
	for y in range(int(def.at.y) - radius, int(def.at.y) + radius + 1):
		for x in range(int(def.at.x) - radius, int(def.at.x) + radius + 1):
			result.append({"x": x, "y": y})
	return Result.success(result)
