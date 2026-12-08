extends RefCounted
const Result = preload("res://game/core/result.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")

static func rebuild_blight_index(s: Dictionary) -> Dictionary:
	for id in s.maps:
		s.maps[id]["blight"] = {}
	for patch in s.patches.values():
		if not s.maps.has(patch.map):
			return Result.failure("missing blight map: %s" % patch.map)
		var index: Dictionary = s.maps[patch.map].blight
		for cell in patch.cells:
			var key := Grid.cell_key(cell)
			if index.has(key):
				return Result.failure("overlapping blight: %s/%s" % [patch.map, key])
			index[key] = {"rift": patch.rift, "patch": patch.id}
	return Result.success(null)

static func patch_depth(s: Dictionary, ctx: Dictionary, patch: Dictionary) -> Dictionary:
	var patches: Array = s.rifts.get(patch.rift, {}).get("patches", [])
	if not patches.is_empty() and patches[0] == patch.id:
		return Result.success("core")
	if patch.get("depthOverride") == "shallow":
		return Result.success("shallow")
	var cal: Dictionary = ctx.world.require_def("calendar", s.calendar)
	if not Result.is_ok(cal):
		return cal
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	return Result.success("shallow" if s.clock.day - patch.sinceDay < rules.value.nodes.deepMonths * cal.value.daysPerMonth else "deep")

static func blight_at(s: Dictionary, ctx: Dictionary, loc: Dictionary) -> Dictionary:
	var ref: Variant = s.maps.get(loc.map, {}).get("blight", {}).get(Grid.cell_key(loc.cell))
	var patch: Variant = s.patches.get(ref.patch) if ref != null else null
	if patch == null:
		return Result.success(null)
	var depth := patch_depth(s, ctx, patch)
	if not Result.is_ok(depth):
		return depth
	return Result.success({"rift": patch.rift, "patch": patch.id, "depth": depth.value})

static func blighted_cells(s: Dictionary, map: String = "") -> int:
	var n := 0
	for p in s.patches.values():
		if map == "" or p.map == map:
			n += p.cells.size()
	return n
