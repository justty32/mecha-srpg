extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")

const Result = preload("res://game/core/result.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Places = preload("res://game/ops/world/places.gd")
const Grid = preload("res://game/ops/world/grid.gd")

static func diplomacy_rules(ctx: Dictionary) -> Dictionary: return ctx.world.all("affinity")[0].rules

static func allies(s: Dictionary, id: String) -> Array:
	var found: Array = []
	for r: Dictionary in s.get("relations", {}).values():
		if r.state == "allied" and [r.a, r.b].has(id): found.append(r.b if r.a == id else r.a)
	found.sort(); return found

static func alliance_weight(s: Dictionary, ctx: Dictionary, a: String, b: String) -> float:
	var cfg: Dictionary = diplomacy_rules(ctx)
	return cfg.burdenWeight if maxi(allies(s, a).size(), allies(s, b).size()) >= cfg.burdenAt else 1

static func drive(s: Dictionary, ctx: Dictionary, kind: String, a: String, b: String, op: Variant = null) -> Dictionary:
	var c: Dictionary = diplomacy_rules(ctx)
	var r: Variant = Relations.relation(s, a, b)
	var delta: Callable = func(x: String, y: String, n: float, w: float = 0) -> bool: return Relations.change_relation(s, ctx, x, y, n, kind, w)
	match kind:
		"drift":
			if r != null: r["value"] += sign(r.baseline - r.value) * min(c.drift, abs(r.baseline - r.value))
		"grievance-decay":
			if r != null:
				for g: Dictionary in r.grievances: g["w"] = max(1, g.w * c.decay)
		"border-blight": delta.call(a, b, c.borderBlight, 1)
		"shared-threat": delta.call(a, b, c.sharedThreat)
		"op-success-against":
			delta.call(a, b, c.against, 1)
			for id: String in allies(s, b):
				if id != a: delta.call(id, a, c.victimAlly, 1)
			for id: String in allies(s, a):
				if id != b: delta.call(id, b, c.actorAlly, 1)
		"op-relief": delta.call(a, b, c.relief)
		"same-target":
			if r != null and ["friendly", "allied"].has(r.state) and op != null:
				if not op.coActors.has(b): op.coActors.append(b)
				op.coActors.sort()
			else: delta.call(a, b, c.sameTarget, 1)
		"shell-envy":
			var ids: Array = s.factions.keys(); ids.sort()
			for other: String in ids:
				var rel: Variant = Relations.relation(s, a, other)
				if rel == null: continue
				var def: Dictionary = ctx.world.require_def("faction-ops", other)
				if not Result.is_ok(def): return def
				var stance: float = def.value.stance.ancient
				if ["war", "hostile", "tense"].has(rel.state): delta.call(a, other, c.envy * (1 + stance / 2))
				elif rel.state == "allied": delta.call(a, other, c.alliedShell * (1 + stance / 2))
		"tech-leak": delta.call(a, b, c.techLeak, 1)
		"treaty-honored": delta.call(a, b, c.honored)
		"treaty-broken":
			delta.call(a, b, c.broken, 3)
			var ids: Array = s.factions.keys(); ids.sort()
			for id: String in ids:
				if id != a and id != b: delta.call(a, id, c.thirdParty)
			if s.factions.has(a): s.factions[a]["prestige"] = s.factions[a].get("prestige", 0) - 1
		"war-weariness":
			if r != null: r["weariness"] = r.weariness + c.weariness if r.state == "war" else max(0, r.weariness - c.truceRecovery)
		"alliance-burden":
			if r != null:
				var n: int = maxi(allies(s, a).size(), allies(s, b).size())
				if n >= c.burdenAt: r["value"] = max(-100, r.value - (n - c.burdenAt + 1))
		"pressure-truce":
			if r != null and r.state == "war": r["weariness"] += c.pressureTruce
		_: return Result.failure("unknown diplomacy driver: " + kind)
	return Result.success(null)

static func _touches(s: Dictionary, ctx: Dictionary, id: String, node: String) -> Dictionary:
	for n: String in s.factions[id].territoryNow:
		if n == node: return Result.success(true)
		var near: Dictionary = Places.nearby_places(s, ctx, n)
		if not Result.is_ok(near): return near
		if near.value.has(node): return Result.success(true)
	return Result.success(false)

static func daily_drivers(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var keys: Array = s.get("relations", {}).keys(); keys.sort()
	for key: String in keys:
		var r: Dictionary = s.relations[key]
		if not s.factions.get(r.a, {}).get("alive", false) or not s.factions.get(r.b, {}).get("alive", false): continue
		if s.clock.dom == 1:
			for kind: String in ["drift", "grievance-decay", "alliance-burden"]:
				var driven: Dictionary = drive(s, ctx, kind, r.a, r.b)
				if not Result.is_ok(driven): return driven
		var driven: Dictionary = drive(s, ctx, "war-weariness", r.a, r.b)
		if not Result.is_ok(driven): return driven
		if s.clock.phase != "spring": continue
		var rifts: Array = s.rifts.values(); Collation.stable_sort(rifts, _collation_22)
		for rift: Dictionary in rifts:
			if rift.phase != "anchored": continue
			var touch_a: Dictionary = _touches(s, ctx, r.a, rift.site)
			if not Result.is_ok(touch_a): return touch_a
			if touch_a.value:
				var touch_b: Dictionary = _touches(s, ctx, r.b, rift.site)
				if not Result.is_ok(touch_b): return touch_b
				if touch_b.value:
					driven = drive(s, ctx, "shared-threat", r.a, r.b)
					if not Result.is_ok(driven): return driven
			for pair: Array in [[r.a, r.b], [r.b, r.a]]:
				if not s.factions[pair[1]].territoryNow.has(rift.site): continue
				var touches_blight: bool = false
				for n: String in s.factions[pair[0]].territoryNow:
					var place: Dictionary = Places.require_place(s, ctx, n)
					if not Result.is_ok(place): return place
					var cells: Dictionary = Grid.footprint_of(place.value)
					if not Result.is_ok(cells): return cells
					for cell: Dictionary in cells.value:
						if s.maps.get(place.value.map, {}).get("blight", {}).get(Grid.cell_key(cell), {}).get("rift") == rift.id: touches_blight = true; break
					if touches_blight: break
				if touches_blight:
					driven = drive(s, ctx, "border-blight", pair[0], pair[1])
					if not Result.is_ok(driven): return driven
	return Result.success(null)

static func operation_diplomacy(s: Dictionary, ctx: Dictionary, op: Dictionary) -> Dictionary:
	var def: Dictionary = ctx.world.require_def("operation", op.def)
	if not Result.is_ok(def): return def
	var target: Variant = op.target.get("faction")
	if target != null and (["seize", "siege"].has(def.value.kind) or (def.value.kind == "raid" and op.exposed)):
		var driven: Dictionary = drive(s, ctx, "op-success-against", op.actor, target)
		if not Result.is_ok(driven): return driven
	if target != null and def.value.kind == "relief": return drive(s, ctx, "op-relief", op.actor, target)
	return Result.success(null)


static func _collation_22(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.id, b.id) < 0
