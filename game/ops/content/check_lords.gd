extends RefCounted
const Ctx = preload("res://game/ops/content/check_context.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Lords = preload("res://game/ops/world/lords.gd")

static func run(c: RefCounted) -> void:
	for action in c.world.all("action"):
		var script: Variant = action.get("lordScript")
		if script == null: continue
		var at: String = "%s.lordScript" % action.id
		c.ref_check(script.get("lord"), at + ".lord", "monster"); c.ref_check(script.get("aura"), at + ".aura", "effect")
		var monster: Variant = c.db.get_def("monster", script.get("lord", ""))
		if monster == null or monster.get("grade") != "S": c.errors.append(at + ".lord: must be S")
		if not script.get("startIds") is Array or script.startIds.is_empty(): c.errors.append(at + ".startIds: expected nonempty array")
		else:
			for id in script.startIds: c.ref_check(id, at + ".startIds", "start")
		if not script.get("windowMonths") is Array or script.windowMonths.size() != 2 or not Ctx.integer(script.get("minTide")) or script.minTide < 3 or script.minTide > 4: c.errors.append(at + ": invalid tide window")
		else:
			for cal in c.world.all("calendar"):
				var result := Lords.northward_candidates({"world": c.world}, script, cal)
				if not result.ok: c.errors.append("%s: %s" % [at, result.error])
				elif result.value.is_empty(): c.errors.append(at + ": empty tide candidates")
		if script.get("routeDelta") != 1 or script.get("gradeCap") != "A" or not Ctx.integer(script.get("observationDays"), true) or script.observationDays < 1: c.errors.append(at + ": invalid route settings")
		if not script.get("branchRiftAt") is Dictionary or not Ctx.integer(script.branchRiftAt.get("x"), true) or not Ctx.integer(script.branchRiftAt.get("y"), true) or script.get("branchRadius") != 4: c.errors.append(at + ": invalid branch search")
		if not script.get("route") is Array or script.route.size() != 4: c.errors.append(at + ".route: expected four stops")
		else:
			for i in script.route.size():
				var stop: Dictionary = script.route[i]
				c.ref_check(stop.get("place"), "%s.route[%s].place" % [at, i], "place"); c.ref_check(stop.get("loc", {}).get("map"), "%s.route[%s].map" % [at, i], "map")
				var map: Variant = c.grids.get(stop.get("loc", {}).get("map", ""))
				if map == null or not stop.loc.get("cell") or not Grid.in_bounds(map, stop.loc.cell) or stop.loc.get("region") not in map.regionKeys: c.errors.append("%s.route[%s]: invalid loc" % [at, i])
		var b: Variant = script.get("blight")
		if not b is Dictionary or not b.get("area") is String or b.area.is_empty() or b.get("to") != "shallow" or not b.get("cells") is Array or b.cells.is_empty() or b.cells.size() > 12: c.errors.append(at + ".blight: invalid area/cells/to")
		else: _blight(c, at, b)
		if not script.get("trace") is Dictionary or ["present", "northward", "gone"].any(func(k: String) -> bool: return not script.trace.get(k) is String or script.trace[k].is_empty()): c.errors.append(at + ".trace: missing text")
		if not script.get("routePrompts") is Array or script.routePrompts.size() != 2: c.errors.append(at + ".routePrompts: expected two prompts")
		else:
			for prompt in script.routePrompts:
				c.walk(prompt, at + ".routePrompts", "action")
				if not prompt.get("text") or prompt.get("choices", []).is_empty() or prompt.get("regions", []).is_empty(): c.errors.append(at + ".routePrompts: invalid prompt")
		if not script.get("contracts") is Array or script.contracts.size() != 3: c.errors.append(at + ".contracts: expected three requests")
		else:
			for request in script.contracts:
				c.ref_check(request.get("template"), at + ".contracts.template", "contract"); c.ref_check(request.get("issuer"), at + ".contracts.issuer", "faction-ops"); c.ref_check(request.get("place"), at + ".contracts.place", "place")
		var gate: Variant = script.get("gate")
		if not gate is Dictionary or not Ctx.integer(gate.get("month"), true) or gate.month != 40 or gate.get("dom") != 1 or not gate.get("text") or gate.get("choices", []).is_empty() or gate.get("allowedRegions", []).is_empty(): c.errors.append(at + ".gate: invalid gate")
		else:
			c.ref_check(gate.get("map"), at + ".gate.map", "map"); c.ref_check(gate.get("omen"), at + ".gate.omen", "omen"); c.ref_check(gate.get("place"), at + ".gate.place", "place")
			c.walk(gate.choices, at + ".gate.choices", "action")
			var map: Variant = c.grids.get(gate.map)
			if map != null and gate.allowedRegions.any(func(r: String) -> bool: return r not in map.regionKeys): c.errors.append(at + ".gate: unknown region")

static func _blight(c: RefCounted, at: String, b: Dictionary) -> void:
	c.ref_check(b.get("map"), at + ".blight.map", "map")
	var map: Variant = c.grids.get(b.map)
	if map == null: return
	var keys: Dictionary = {}
	for cell in b.cells: keys[Grid.cell_key(cell)] = true
	if keys.size() != b.cells.size(): c.errors.append(at + ".blight: duplicate cells")
	for cell in b.cells:
		if not Grid.in_bounds(map, cell): c.errors.append(at + ".blight: outside map"); continue
		var t := Grid.terrain_at(map, cell)
		if not t.ok: c.errors.append("%s.blight: %s" % [at, t.error]); continue
		if t.value.airCost == null or t.value.id.get_slice("/", t.value.id.get_slice_count("/") - 1) in ["tidesea", "cloudwall"]: c.errors.append(at + ".blight: forbidden terrain")
		for p in c.world.all("place"):
			if p.map != b.map or p.kind != "city": continue
			var fp := Grid.footprint_of(p)
			if not fp.ok: c.errors.append("%s.blight: %s" % [at, fp.error]); continue
			if fp.value.any(func(v: Dictionary) -> bool: return Grid.cell_key(v) == Grid.cell_key(cell)): c.errors.append(at + ".blight: city footprint"); break
	var queue: Array = [b.cells[0]]; var seen := {Grid.cell_key(b.cells[0]): true}; var i := 0
	while i < queue.size():
		for cell in Grid.neighbors(map, queue[i]):
			var key := Grid.cell_key(cell)
			if keys.has(key) and not seen.has(key): seen[key] = true; queue.append(cell)
		i += 1
	if seen.size() != keys.size(): c.errors.append(at + ".blight: disconnected cells")
