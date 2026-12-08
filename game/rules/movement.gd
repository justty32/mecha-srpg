extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const State = preload("res://game/rules/state.gd")
const Effects = preload("res://game/rules/effects.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const Pools = preload("res://game/rules/pools.gd")

static func _preferred(ctx: Dictionary, frame: Dictionary) -> String:
	for tag: String in frame.tags:
		if ctx.db.registries.locomotion.has(tag):
			return tag
	return "leg"

static func locomotion_of(ctx: Dictionary, unit_id: String) -> Variant:
	var parts: Variant = State.part_defs(ctx, unit_id)
	if State.failed(parts):
		return parts
	var u: Dictionary = ctx.s.units[unit_id]
	var frame := State.frame_view(ctx, unit_id)
	if State.failed(frame):
		return frame
	var preferred := _preferred(ctx, frame)
	if parts.any(func(p: Dictionary) -> bool: return p.has("mobility")):
		var available := {}
		for part: Dictionary in parts:
			if not u.parts[part.id].broken:
				for kind: String in part.get("mobility", []):
					available[kind] = int(available.get(kind, 0)) + 1
		var body := State.require_def(ctx, "bodyplan", frame.bodyPlan)
		if State.failed(body):
			return body
		var minimum: Dictionary = body.get("mobilityMinimum", {})
		var valid := []
		for kind: String in available:
			if available[kind] >= minimum.get(kind, 1):
				valid.append(kind)
		if preferred in valid:
			return preferred
		return valid[0] if not valid.is_empty() else null
	for part: Dictionary in parts:
		if "locomotion" in part.functions and not u.parts[part.id].broken:
			return preferred
	return null

static func movement_budget(ctx: Dictionary, id: String) -> Variant:
	var u := State.unit(ctx, id)
	if State.failed(u):
		return u
	var frame := State.frame_view(ctx, id)
	if State.failed(frame):
		return frame
	var constants: Dictionary = ctx.db.rules.constants
	var base: float = State.nullish(frame.get("moveBudget"), State.nullish(constants.get("moveBudgetDefault"), 4))
	var capacity: Variant = State.nullish(frame.get("moveLoadCapacity"))
	var mass := 0.0
	for part: Dictionary in u.parts.values():
		var part_mass := 0.0
		for component: Variant in part.components.values():
			if component != null:
				var def := State.require_def(ctx, "component", component)
				if State.failed(def):
					return def
				part_mass += float(def.mass)
		mass += part_mass
	var load_penalty := 0.0
	if capacity != null:
		load_penalty = ceilf(maxf(0.0, mass - float(capacity)) / maxf(2.220446049250313e-16, constants.get("moveLoadStep", 5)))
	var loco: Variant = locomotion_of(ctx, id)
	if State.failed(loco):
		return loco
	if loco == null:
		loco = _preferred(ctx, frame)
	var integrity: Variant = _integrity(ctx, u, loco)
	if State.failed(integrity):
		return integrity
	var can: Variant = can_move(ctx, id)
	if State.failed(can):
		return can
	var effective := floorf(maxf(0.0, base - load_penalty) * (0.5 + 0.5 * float(integrity))) if can else 0.0
	var spent: float = u.get("moveSpent", 0)
	var remaining := maxf(0.0, effective - spent)
	var pid: Variant = State.commander_of(ctx, id)
	if State.failed(pid):
		return pid
	var owner := {"unit": id}
	var pools: Dictionary = u.pools
	if pid != null and u.controlMode not in ["scripted", "instinct"]:
		owner = {"person": pid}
		var p := State.person(ctx, pid)
		if State.failed(p):
			return p
		pools = p.pools
	var decls: Variant = Pools.pool_decls(ctx, owner)
	if State.failed(decls):
		return decls
	var pool: Variant = pools.get("ap")
	var decl: Variant = State.find_id(decls, "ap")
	var ap_remaining := 0.0
	if pool != null and decl != null:
		ap_remaining = maxf(0.0, float(pool.max) - float(pool.cur) if decl.get("inverted", false) else float(pool.cur) - float(decl.min))
	return {"base": base, "mass": mass, "capacity": capacity, "loadPenalty": load_penalty, "integrity": integrity,
		"effective": effective, "spent": spent, "remaining": remaining, "apRemaining": ap_remaining,
		"reachableBudget": minf(remaining, ap_remaining)}

static func _integrity(ctx: Dictionary, u: Dictionary, loco: String) -> Variant:
	var parts: Variant = State.part_defs(ctx, u.id)
	if State.failed(parts):
		return parts
	var explicit: bool = parts.any(func(p: Dictionary) -> bool: return p.has("mobility"))
	var current := 0.0
	var maximum := 0.0
	for part: Dictionary in parts:
		var moves: bool = loco in part.get("mobility", []) if explicit else "locomotion" in part.functions
		if not moves:
			continue
		var layers: Variant = State.layer_defs(ctx, u.id, part.id)
		if State.failed(layers):
			return layers
		for index: int in range(layers.size()):
			var layer: Dictionary = layers[index]
			if layer.get("structural", false):
				maximum += float(layer.hp)
				current += maxf(0.0, minf(layer.hp, u.parts[part.id].layers[index].hp))
	return clampf(current / maximum, 0.0, 1.0) if maximum > 0.0 else 1.0

static func terrain_cost(ctx: Dictionary, loco: String, from: Dictionary, to: Dictionary) -> Variant:
	var cost: Variant = to.moveCost.get(loco)
	if cost == null:
		return null
	var factor: Variant = State.constant(ctx, "moveHeightCost")
	if State.failed(factor):
		return factor
	return maxf(1.0, float(cost) + maxf(0.0, float(to.height) - float(from.height)) * float(factor))

static func step_cost(ctx: Dictionary, unit_id: String, from: Dictionary, to: Dictionary) -> Variant:
	var loco: Variant = locomotion_of(ctx, unit_id)
	if State.failed(loco):
		return loco
	if loco == null or not State.in_bounds(ctx.s, from) or not State.in_bounds(ctx.s, to) or State.distance(from, to) != 1:
		return null
	var occupant: Variant = State.unit_at(ctx, to)
	if State.failed(occupant):
		return occupant
	if occupant != null and occupant != unit_id:
		return null
	var origin := State.terrain_at(ctx, from)
	if State.failed(origin):
		return origin
	var destination := State.terrain_at(ctx, to)
	if State.failed(destination):
		return destination
	return terrain_cost(ctx, loco, origin, destination)

static func can_move(ctx: Dictionary, id: String) -> Variant:
	var active: Variant = State.is_active(ctx, id)
	if State.failed(active) or not active:
		return active
	var loco: Variant = locomotion_of(ctx, id)
	if State.failed(loco):
		return loco
	if loco == null:
		return false
	for tag: String in ["immobilized", "rooted"]:
		var blocked: Variant = Effects.has_effect_tag(ctx, {"unit": id}, tag)
		if State.failed(blocked):
			return blocked
		if blocked:
			return false
	return true

static func move_along(ctx: Dictionary, unit_id: String, path: Array) -> Variant:
	var reaction: Variant = ModuleCache.resolve_module("move_reactions")
	for to: Dictionary in path:
		var movable: Variant = can_move(ctx, unit_id)
		if State.failed(movable):
			return movable
		if not movable:
			break
		var u: Dictionary = ctx.s.units[unit_id]
		var from: Dictionary = u.pos.duplicate()
		var amount: Variant = step_cost(ctx, unit_id, from, to)
		if State.failed(amount):
			return amount
		if amount == null:
			break
		var pid: Variant = State.commander_of(ctx, unit_id)
		if State.failed(pid):
			return pid
		var costs := [{"owner": "mech" if pid == null else "person", "pool": "ap", "amount": amount}]
		var budget: Variant = movement_budget(ctx, unit_id)
		if State.failed(budget):
			return budget
		if float(u.get("moveSpent", 0)) + float(amount) > budget.effective:
			break
		var payable: Variant = Pools.can_pay(ctx, unit_id, pid, costs)
		if State.failed(payable):
			return payable
		if not payable:
			break
		var paid: Variant = Pools.pay(ctx, unit_id, pid, costs, "move")
		if State.failed(paid):
			return paid
		u["moveSpent"] = float(u.get("moveSpent", 0)) + float(amount)
		u["pos"] = to.duplicate()
		var motion: Dictionary = u.get("motion", {})
		u["motion"] = {"dx": float(motion.get("dx", 0)) + float(to.x) - float(from.x),
			"dy": float(motion.get("dy", 0)) + float(to.y) - float(from.y)}
		var event := State.emit(ctx, "Moved", {"unit": unit_id, "from": [from.x, from.y], "to": [to.x, to.y], "cost": amount})
		if State.failed(event):
			return event
		var terrain := State.terrain_at(ctx, to)
		if State.failed(terrain):
			return terrain
		var subject := {"unit": unit_id, "cell": to, "faction": u.owner}
		if pid != null:
			subject["person"] = pid
		for ref: Variant in terrain.onEnter:
			var applied: Variant = Effects.apply_effect(ctx, ref, subject, terrain.id)
			if State.failed(applied):
				return applied
		var dispatched: Variant = Hooks.dispatch_hook(ctx, "onMove", {"unit": unit_id})
		if State.failed(dispatched):
			return dispatched
		if ctx.s.rt.unitStatus.get(unit_id) != "active":
			break
		var reacted: Variant = reaction.reactions(ctx, unit_id, from, to)
		if State.failed(reacted):
			return reacted
	return null

static func reachable(ctx: Dictionary, unit_id: String) -> Variant:
	var script: Variant = ModuleCache.resolve_module("reachable")
	return script.reachable(ctx, unit_id)
