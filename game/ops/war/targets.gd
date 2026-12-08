extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")

const Result = preload("res://game/core/result.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Forces = preload("res://game/ops/war/forces.gd")
const Cond = preload("res://game/ops/content/cond.gd")
const Places = preload("res://game/ops/world/places.gd")
const Blight = preload("res://game/ops/world/blight.gd")

static func active_operation(op: Dictionary) -> bool: return not ["done", "failed", "aborted"].has(op.phase)

static func place_owner(s: Dictionary, ctx: Dictionary, node: String) -> Variant:
	var place: Variant = Places.place_def(s, ctx, node)
	var raw: Variant = s.places.get(node, {}).get("ownerOverride", place.get("owner") if place != null else null)
	if raw != null and raw != "": return Relations.faction_id(s, ctx, raw)
	var ids: Array = s.factions.keys(); ids.sort()
	for id: String in ids:
		if s.factions[id].territoryNow.has(node): return id
	return null

static func operation_targets(s: Dictionary, ctx: Dictionary, actor: String, def: Dictionary) -> Dictionary:
	var targets: Array = []
	if def.kind == "relief":
		for op: Dictionary in s.get("operations", {}).values():
			if not active_operation(op): continue
			var operation: Dictionary = ctx.world.require_def("operation", op.def)
			if not Result.is_ok(operation): return operation
			if not ["siege", "assault"].has(operation.value.kind): continue
			var owner: Variant = op.target.get("faction")
			if owner == null:
				var at: Dictionary = Loc.place_at(s, ctx, op.target.loc)
				if not Result.is_ok(at): return at
				owner = place_owner(s, ctx, at.value if at.value != null else "")
			var r: Variant = Relations.relation(s, actor, owner) if owner != null else null
			if owner == actor or (r != null and (r.state == "allied" or (r.state == "friendly" and Relations.has_treaty(s, ctx, r, "alliance")))):
				var target: Dictionary = op.target.duplicate(); target["faction"] = owner; targets.append(target)
		return Result.success(targets)
	if def.targetSel == "ruin-shell":
		var shells: Array = s.get("shells", {}).values(); Collation.stable_sort(shells, _collation_25)
		for shell: Dictionary in shells:
			if shell.holder is Dictionary:
				var loc: Dictionary = Loc.place_loc(s, ctx, shell.holder.ruin)
				if not Result.is_ok(loc): return loc
				targets.append({"loc": loc.value, "shell": shell.id})
	elif def.targetSel == "rift-core":
		var rifts: Array = s.rifts.values(); Collation.stable_sort(rifts, _collation_26)
		for r: Dictionary in rifts:
			if r.phase == "anchored":
				var loc: Dictionary = Loc.place_loc(s, ctx, r.site)
				if not Result.is_ok(loc): return loc
				targets.append({"loc": loc.value, "rift": r.id})
	elif def.targetSel == "shallow-place" or def.kind == "contain":
		for patch: Dictionary in s.patches.values():
			var depth: Dictionary = Blight.patch_depth(s, ctx, patch)
			if not Result.is_ok(depth): return depth
			if (depth.value != "core" if def.kind == "contain" else depth.value == "shallow"):
				var loc: Dictionary = Loc.loc_at(ctx, patch.map, patch.cells[0])
				if not Result.is_ok(loc): return loc
				targets.append({"loc": loc.value, "rift": patch.rift})
	elif ["enemy-place", "port"].has(def.targetSel):
		for n: Dictionary in Places.all_places(s, ctx):
			var owner: Variant = place_owner(s, ctx, n.id)
			var r: Variant = Relations.relation(s, actor, owner) if owner != null else null
			if owner == null or r == null or owner == actor or not s.factions.get(owner, {}).get("alive", false): continue
			if def.targetSel == "port" and n.kind != "port": continue
			if def.kind == "siege" and n.kind != "city": continue
			if def.has("requiresRelation") and Relations.RELATION_RANK[r.state] > Relations.RELATION_RANK[def.requiresRelation]: continue
			if Relations.has_treaty(s, ctx, r, "ceasefire"): continue
			var loc: Dictionary = Loc.place_loc(s, ctx, n.id)
			if not Result.is_ok(loc): return loc
			targets.append({"loc": loc.value, "faction": owner})
	else:
		var homes: Array = s.factions[actor].territoryNow.duplicate(); homes.sort()
		for home: String in homes:
			var near: Dictionary = Places.nearby_places(s, ctx, home)
			if not Result.is_ok(near): return near
			for destination: String in near.value:
				var to: Dictionary = Loc.place_loc(s, ctx, destination)
				if not Result.is_ok(to): return to
				var from: Dictionary = Loc.place_loc(s, ctx, home)
				if not Result.is_ok(from): return from
				var second_to: Dictionary = Loc.place_loc(s, ctx, destination)
				if not Result.is_ok(second_to): return second_to
				targets.append({"loc": to.value, "lane": [from.value, second_to.value]})
	return Result.success(targets)

static func target_strength(s: Dictionary, ctx: Dictionary, target: Dictionary, def: Dictionary) -> Dictionary:
	if def.kind == "relief":
		for siege: Dictionary in s.get("operations", {}).values():
			if not active_operation(siege): continue
			var operation: Dictionary = ctx.world.require_def("operation", siege.def)
			if not Result.is_ok(operation): return operation
			if ["siege", "assault"].has(operation.value.kind) and Loc.same_region(siege.target.loc, target.loc): return Result.success(Forces.strength(siege.force, siege.get("power", Forces.model_power(ctx))))
	if target.has("rift") and s.rifts.has(target.rift): return Forces.rift_strength(s, ctx, s.rifts[target.rift])
	if target.has("faction") and s.factions.get(target.faction, {}).has("forces"): return Result.success(max(1, Forces.strength(s.factions[target.faction].forces, Forces.model_power(ctx))))
	return Result.success(ctx.world.all("forces")[0].rift.width)

static func operation_allowed(s: Dictionary, ctx: Dictionary, actor: String, def: Dictionary, target: Dictionary) -> Dictionary:
	var f: Variant = s.factions.get(actor)
	var force: Variant = f.get("forces") if f != null else null
	if not s.has("warRng") or f == null or not f.alive or force == null or not def.actorScales.has(f.scaleNow) or force.supply < 40 or f.get("ops", []).size() >= (2 if f.scaleNow == "state" else 1): return Result.success(false)
	var at: Dictionary = Loc.place_at(s, ctx, target.loc)
	if not Result.is_ok(at): return at
	var scope: Dictionary = {"faction": actor, "node": at.value if at.value != null else ""}
	if target.has("faction"): scope["targetFaction"] = target.faction
	if target.has("rift"): scope["rift"] = target.rift
	var condition: Dictionary = Cond.eval_ops_cond(s, ctx, def.valid, scope)
	if not Result.is_ok(condition): return condition
	if not condition.value: return Result.success(false)
	if def.kind == "contain":
		var spring: Dictionary = load("res://game/ops/world/rifts.gd").next_spring(s, ctx)
		if not Result.is_ok(spring): return spring
		if spring.value - s.clock.day > 5: return Result.success(false)
	if def.has("requiresRelation") and target.has("faction"):
		var r: Variant = Relations.relation(s, actor, target.faction)
		if r == null or Relations.RELATION_RANK[r.state] > Relations.RELATION_RANK[def.requiresRelation] or Relations.has_treaty(s, ctx, r, "ceasefire"): return Result.success(false)
	var enemy: Dictionary = target_strength(s, ctx, target, def)
	if not Result.is_ok(enemy): return enemy
	if Forces.strength(force, Forces.model_power(ctx)) < 0.8 * enemy.value: return Result.success(false)
	var path: Dictionary = Loc.march_path(s, ctx, force.pos, target.loc)
	if not Result.is_ok(path): return path
	return Result.success(path.value != null)


static func _collation_25(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.id, b.id) < 0


static func _collation_26(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.id, b.id) < 0
