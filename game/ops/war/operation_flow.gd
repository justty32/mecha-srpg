extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")

const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Rng = preload("res://game/core/rng.gd")
const Targets = preload("res://game/ops/war/targets.gd")
const Start = preload("res://game/ops/war/operation_start.gd")
const Forces = preload("res://game/ops/war/forces.gd")
const Drivers = preload("res://game/ops/war/drivers.gd")
const Loc = preload("res://game/ops/war/loc.gd")

static func operation_scope(s: Dictionary, ctx: Dictionary, op: Dictionary) -> Dictionary:
	var at: Dictionary = Loc.place_at(s, ctx, op.target.loc)
	if not Result.is_ok(at): return at
	var scope: Dictionary = {"operation": op.id, "faction": op.actor, "targetFaction": op.target.get("faction", Undefined.value()), "node": at.value if at.value != null else "", "rift": op.target.get("rift", Undefined.value())}
	return Result.success(scope)

static func set_phase(s: Dictionary, ctx: Dictionary, op: Dictionary, to: String) -> Dictionary:
	op["phase"] = to
	var def: Dictionary = ctx.world.require_def("operation", op.def)
	if not Result.is_ok(def): return def
	var days: Dictionary = Start.phase_days(s, ctx, def.value, to, op.actor)
	if not Result.is_ok(days): return days
	op["phaseEnd"] = s.clock.day + days.value
	var actors: Variant = load("res://game/ops/world/actors.gd")
	if to == "march":
		var spawned: Dictionary = actors.spawn_actor(s, ctx, {"id": "force:" + op.id, "kind": "force", "at": op.force.pos, "faction": op.actor, "operation": op.id, "str": Forces.strength(op.force, op.get("power", Forces.model_power(ctx))), "goal": {"type": "goto", "target": op.target.loc}})
		if not Result.is_ok(spawned): return spawned
		if spawned.value != null:
			var actor_def: Dictionary = ctx.world.require_def("actor", "actor/force")
			if not Result.is_ok(actor_def): return actor_def
			spawned.value["mp"] = actor_def.value.mp * op.force.speed
	if to == "aftermath":
		var despawned: Dictionary = actors.despawn_actor(s, ctx, "force:" + op.id, "aftermath")
		if not Result.is_ok(despawned): return despawned
	var emitted: Dictionary = ctx.emit.call("OperationPhase", {"operation": op.id, "phase": to})
	return Result.success(null) if Result.is_ok(emitted) else emitted

static func return_forces(s: Dictionary, op: Dictionary) -> void:
	var contributions: Dictionary = op.get("contributions", {op.actor: op.force.units})
	var ids: Array = contributions.keys(); Collation.stable_sort(ids, _collation_28)
	var totals: Dictionary = {}
	for id: String in ids:
		for u: Dictionary in contributions[id]: totals[u.model] = totals.get(u.model, 0) + u.count
	var remaining: Dictionary = {}
	for u: Dictionary in op.force.units: remaining[u.model] = u.count
	for i: int in range(ids.size()):
		var id: String = ids[i]
		var f: Variant = s.factions.get(id)
		if f == null or not f.has("forces"): continue
		var units: Array = []
		for u: Dictionary in contributions[id]:
			var survivor: Variant = null
			for x: Dictionary in op.force.units:
				if x.model == u.model: survivor = x; break
			var count: float = remaining.get(u.model, 0) if i == ids.size() - 1 else floor(float(survivor.count if survivor != null else 0) * u.count / totals[u.model])
			remaining[u.model] = remaining.get(u.model, 0) - count
			units.append({"model": u.model, "count": count, "readiness": survivor.readiness if survivor != null else 0})
		Forces.merge_units(f.forces, units)
		if f.has("ops"): f["ops"] = f.ops.filter(func(operation: String) -> bool: return operation != op.id)

static func end_operation(s: Dictionary, ctx: Dictionary, op: Dictionary, outcome: String) -> Dictionary:
	if not Targets.active_operation(op): return Result.success(null)
	var found: Dictionary = ctx.world.require_def("operation", op.def)
	if not Result.is_ok(found): return found
	var def: Dictionary = found.value
	var player_exposure: bool = false
	for e: Dictionary in op.log:
		if e.kind == "player-exposure": player_exposure = true; break
	if outcome == "failed" and def.get("covert", false) and op.target.has("faction") and s.has("warRng") and not player_exposure:
		op["exposed"] = Rng.next_float(s.warRng) < 0.3 or op.exposed
		if op.exposed:
			var driven: Dictionary = Drivers.drive(s, ctx, "op-success-against", op.actor, op.target.faction)
			if not Result.is_ok(driven): return driven
	if outcome != "done":
		var scope: Dictionary = operation_scope(s, ctx, op)
		if not Result.is_ok(scope): return scope
		var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effects(s, ctx, def.onFail if outcome == "failed" else def.onAbort, scope.value)
		if not Result.is_ok(applied): return applied
	op["phase"] = outcome; op["phaseEnd"] = s.clock.day
	var despawned: Dictionary = load("res://game/ops/world/actors.gd").despawn_actor(s, ctx, "force:" + op.id, outcome)
	if not Result.is_ok(despawned): return despawned
	var emitted: Dictionary = ctx.emit.call("OperationResolved" if outcome == "done" else ("OperationFailed" if outcome == "failed" else "OperationAborted"), {"operation": op.id, "actor": op.actor, "days": s.clock.day - op.startDay})
	if not Result.is_ok(emitted): return emitted
	return_forces(s, op)
	var ended: Dictionary = load("res://game/ops/war/merc.gd").on_operation_end(s, ctx, op)
	if not Result.is_ok(ended): return ended
	op.erase("power"); op.erase("contributions"); op.force.erase("path")
	return Result.success(null)


static func _collation_28(a: String, b: String) -> bool:
	return Collation.default_compare(a, b) < 0
