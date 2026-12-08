extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Result = preload("res://game/core/result.gd")
const Grid = preload("res://game/ops/world/grid.gd")

static func world_rules(ctx: Dictionary) -> Dictionary:
	var def: Dictionary = ctx.world.require_def("action", "action/ops-world")
	return Result.success(def.value.rules) if Result.is_ok(def) else def

static func place_def(s: Dictionary, ctx: Dictionary, id: String) -> Variant:
	return s.places.get(id, {}).get("dyn", ctx.world.get_def("place", id))

static func require_place(s: Dictionary, ctx: Dictionary, id: String) -> Dictionary:
	var def: Variant = place_def(s, ctx, id)
	return Result.failure("missing place: %s" % id) if def == null else Result.success(def)

static func all_places(s: Dictionary, ctx: Dictionary) -> Array:
	var by_id: Dictionary = {}
	for p in ctx.world.all("place"):
		by_id[p.id] = p
	for p in s.places.values():
		if p.get("dyn"):
			by_id[p.dyn.id] = p.dyn
	var values: Array = by_id.values()
	Collation.stable_sort(values, _collation_44)
	return values

static func nearby_places(s: Dictionary, ctx: Dictionary, id: String) -> Dictionary:
	var from := require_place(s, ctx, id)
	if not Result.is_ok(from):
		return from
	var cells := Grid.footprint_of(from.value)
	if not Result.is_ok(cells):
		return cells
	var rules := world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	var result: Array = []
	for p in all_places(s, ctx):
		if p.id == from.value.id or p.map != from.value.map:
			continue
		var fp := Grid.footprint_of(p)
		if not Result.is_ok(fp):
			return fp
		var near := false
		for b in fp.value:
			for a in cells.value:
				if Grid.chebyshev(a, b) <= rules.value.grid.interimAdjacency:
					near = true
		if near:
			result.append(p.id)
	return Result.success(result)

static func blight_place(s: Dictionary, ctx: Dictionary, node_id: String, rift_id: String) -> Dictionary:
	var rift: Variant = s.rifts.get(rift_id); var def: Variant = place_def(s, ctx, node_id)
	if rift == null or def == null:
		return Result.success(null)
	var patches: GDScript = load("res://game/ops/world/patches.gd")
	var core: Dictionary = patches.ensure_core(s, ctx, rift)
	if not Result.is_ok(core):
		return core
	if node_id != rift.site:
		var fp := Grid.footprint_of(def)
		if not Result.is_ok(fp):
			return fp
		var added: Dictionary = patches.add_patch(s, ctx, rift, fp.value, def.map)
		if not Result.is_ok(added):
			return added
	return Result.success(null)

static func reclaim_place(s: Dictionary, ctx: Dictionary, node_id: String, rift_id: String) -> Dictionary:
	var r: Dictionary = load("res://game/ops/world/patches.gd").clear_place_blight(s, ctx, node_id, rift_id)
	return Result.success(null) if Result.is_ok(r) else r

static func places_daily2(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var rules := world_rules(ctx)
	if not Result.is_ok(rules):
		return rules
	var cal: Dictionary = ctx.world.require_def("calendar", s.calendar)
	if not Result.is_ok(cal):
		return cal
	var keys: Array = s.places.keys(); keys.sort()
	for id in keys:
		var node: Dictionary = s.places[id]
		var def := require_place(s, ctx, id)
		if not Result.is_ok(def):
			return def
		if def.value.kind != "city":
			continue
		var cells := Grid.footprint_of(def.value)
		if not Result.is_ok(cells):
			return cells
		var blight: Variant = null
		for cell in cells.value:
			var b: Dictionary = load("res://game/ops/world/blight.gd").blight_at(s, ctx, {"map": def.value.map, "cell": cell, "region": ""})
			if not Result.is_ok(b):
				return b
			if b.value != null:
				blight = b.value
				break
		var faction: Dictionary = ctx.db.require_def("faction", rules.value.places.insectOwner)
		if not Result.is_ok(faction):
			return faction
		var owner: String = faction.value.id
		if blight != null and "blight-lost" not in node.flags:
			if node.get("ownerOverride"):
				node["blightOwnerBefore"] = node.ownerOverride
			node.flags.append("blight-lost"); node.erase("recoveringUntil")
			node["flags"] = node.flags.filter(func(f: String) -> bool: return f != "recovering")
			var emitted: Dictionary = ctx.emit.call("CityLost", {"node": id, "place": id, "faction": owner, "rift": blight.rift})
			if not Result.is_ok(emitted):
				return emitted
		elif blight == null and "blight-lost" in node.flags:
			if node.get("blightOwnerBefore"):
				node["ownerOverride"] = node.blightOwnerBefore
			else:
				node.erase("ownerOverride")
			node.erase("blightOwnerBefore")
			node["flags"] = node.flags.filter(func(f: String) -> bool: return f != "blight-lost")
			node.flags.append("recovering"); node["recoveringUntil"] = s.clock.day + cal.value.daysPerMonth
			var emitted: Dictionary = ctx.emit.call("PlaceReclaimed", {"node": id, "place": id})
			if not Result.is_ok(emitted):
				return emitted
		if blight != null:
			node["ownerOverride"] = owner
		if node.has("recoveringUntil") and s.clock.day >= node.recoveringUntil:
			node.erase("recoveringUntil")
			node["flags"] = node.flags.filter(func(f: String) -> bool: return f != "recovering")
	return Result.success(null)


static func _collation_44(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.id, b.id) < 0
