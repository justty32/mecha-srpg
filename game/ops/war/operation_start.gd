extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Targets = preload("res://game/ops/war/targets.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Forces = preload("res://game/ops/war/forces.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Drivers = preload("res://game/ops/war/drivers.gd")
const Treaties = preload("res://game/ops/war/treaties.gd")
const Cond = preload("res://game/ops/content/cond.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Undefined = preload("res://game/core/undefined.gd")

static func phase_days(s: Dictionary, ctx: Dictionary, def: Dictionary, phase: String, actor: String) -> Dictionary:
	var expression: Variant = 1
	for p: Dictionary in def.phases:
		if p.phase == phase: expression = p.days; break
	var days: Dictionary = Cond.eval_ops_num(s, ctx, expression, {"faction": actor})
	if not Result.is_ok(days): return days
	return Result.success(max(1, ceil(days.value)))

static func start_operation(s: Dictionary, ctx: Dictionary, actor_input: String, id: String, explicit: Variant = null) -> Dictionary:
	var actor: Variant = Relations.faction_id(s, ctx, actor_input)
	var def: Variant = ctx.world.get_def("operation", id)
	if actor == null or def == null or not s.has("operations") or not s.has("warRng"): return Result.success(null)
	var options: Dictionary = Result.success([explicit]) if explicit != null else Targets.operation_targets(s, ctx, actor, def)
	if not Result.is_ok(options): return options
	var targets: Array = []
	for target: Dictionary in options.value:
		var allowed: Dictionary = Targets.operation_allowed(s, ctx, actor, def, target)
		if not Result.is_ok(allowed): return allowed
		if allowed.value: targets.append(target)
	if targets.is_empty(): return Result.success(null)
	var drawn: Dictionary = Rng.pick_weighted(s.warRng, targets, func(_target: Dictionary) -> float: return 1)
	if not Result.is_ok(drawn): return drawn
	var target: Dictionary = drawn.value
	var main: Dictionary = s.factions[actor].forces
	var power: Dictionary = Forces.model_power(ctx)
	var committed: Dictionary = Cond.eval_ops_num(s, ctx, def.commit, {"faction": actor})
	if not Result.is_ok(committed): return committed
	var fraction: float = clamp(committed.value, 0.2, 0.8)
	var units: Array = _commit(main, fraction)
	if units.is_empty(): return Result.success(null)
	var op_id: String = "operation-%s" % (s.operations.size() + 1)
	var cloned_target: Dictionary = Clone.clone_value(target)
	if not Result.is_ok(cloned_target): return cloned_target
	var muster: Dictionary = phase_days(s, ctx, def, "muster", actor)
	if not Result.is_ok(muster): return muster
	var cloned_main: Dictionary = Clone.clone_value(main)
	if not Result.is_ok(cloned_main): return cloned_main
	var path: Dictionary = Loc.march_path(s, ctx, main.pos, target.loc)
	if not Result.is_ok(path): return path
	var enemy: Dictionary = Targets.target_strength(s, ctx, target, def)
	if not Result.is_ok(enemy): return enemy
	var engage: Dictionary = phase_days(s, ctx, def, "engage", actor)
	if not Result.is_ok(engage): return engage
	var cloned_units: Dictionary = Clone.clone_value(units)
	if not Result.is_ok(cloned_units): return cloned_units
	var force: Dictionary = cloned_main.value.duplicate(); force["units"] = units
	force["path"] = path.value if path.value != null else Undefined.value()
	var op: Dictionary = {"id": op_id, "def": def.id, "actor": actor, "coActors": [], "target": cloned_target.value, "phase": "muster", "startDay": s.clock.day, "phaseEnd": s.clock.day + muster.value, "force": force, "enemyStr": enemy.value, "progress": 0, "engagesLeft": engage.value, "mercSlots": [], "exposed": not def.get("covert", false), "log": [], "power": power, "contributions": {actor: cloned_units.value}}
	_subtract(main, units)
	if def.kind == "contain":
		var spring: Dictionary = load("res://game/ops/world/rifts.gd").next_spring(s, ctx)
		if not Result.is_ok(spring): return spring
		op["phaseEnd"] = min(op.phaseEnd, spring.value - 1)
	var others: Array = s.operations.values(); Collation.stable_sort(others, _collation_27)
	for other: Dictionary in others:
		if not Targets.active_operation(other) or other.actor == actor: continue
		if (target.has("shell") and other.target.get("shell") == target.shell) or (target.has("rift") and other.target.get("rift") == target.rift and def.kind == "assault"):
			var driven: Dictionary = Drivers.drive(s, ctx, "same-target", actor, other.actor, op)
			if not Result.is_ok(driven): return driven
	var ids: Array = s.factions.keys(); ids.sort()
	for ally_id: String in ids:
		var r: Variant = Relations.relation(s, actor, ally_id)
		var ally: Dictionary = s.factions[ally_id]
		var home: Variant = ally.get("forces")
		if ally_id == actor or home == null or not ally.alive or home.supply < 40 or ally.get("ops", []).size() >= (2 if ally.scaleNow == "state" else 1): continue
		if (r == null or r.state != "allied") and not op.coActors.has(ally_id): continue
		if home.pos.map != main.pos.map: continue
		var contributed: Array = _commit(home, fraction)
		if contributed.is_empty(): continue
		_subtract(home, contributed)
		op.contributions[ally_id] = contributed; Forces.merge_units(op.force, contributed)
		if not op.coActors.has(ally_id): op.coActors.append(ally_id)
		if not ally.has("ops"): ally["ops"] = []
		ally.ops.append(op_id)
	op["initialStr"] = Forces.strength(op.force, power)
	if def.kind == "relief":
		for other: Dictionary in s.operations.values():
			if not Targets.active_operation(other): continue
			var operation: Dictionary = ctx.world.require_def("operation", other.def)
			if not Result.is_ok(operation): return operation
			if ["siege", "assault"].has(operation.value.kind) and Loc.same_region(other.target.loc, target.loc): op["reliefOf"] = other.id; break
	s.operations[op_id] = op
	if not s.factions[actor].has("ops"): s.factions[actor]["ops"] = []
	s.factions[actor].ops.append(op_id)
	var rel: Variant = Relations.relation(s, actor, target.faction) if target.has("faction") else null
	if rel != null and ["seize", "siege", "blockade"].has(def.kind):
		for treaty: Dictionary in rel.treaties:
			var t: Dictionary = ctx.world.require_def("treaty", treaty.def)
			if not Result.is_ok(t): return t
			if ["nonaggression", "alliance"].has(t.value.kind):
				var broken: Dictionary = Treaties.break_treaty(s, ctx, rel, treaty, actor)
				if not Result.is_ok(broken): return broken
	var at: Dictionary = Loc.place_at(s, ctx, target.loc)
	if not Result.is_ok(at): return at
	var emitted: Dictionary = ctx.emit.call("OperationStarted", {"operation": op.id, "actor": actor, "def": def.id, "kind": def.kind, "node": at.value if at.value != null else ""})
	if not Result.is_ok(emitted): return emitted
	var mustered: Dictionary = load("res://game/ops/war/merc.gd").on_muster(s, ctx, op)
	if not Result.is_ok(mustered): return mustered
	return Result.success(op)

static func _commit(force: Dictionary, fraction: float) -> Array:
	var units: Array = []
	for u: Dictionary in force.units:
		var copy: Dictionary = u.duplicate(); copy["count"] = floor(u.count * fraction)
		if copy.count > 0: units.append(copy)
	return units

static func _subtract(force: Dictionary, units: Array) -> void:
	for u: Dictionary in units:
		for x: Dictionary in force.units:
			if x.model == u.model: x["count"] -= u.count; break


static func _collation_27(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.id, b.id) < 0
