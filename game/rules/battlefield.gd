extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const State = preload("res://game/rules/state.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Ids = preload("res://game/core/ids.gd")
const Resistance = preload("res://game/rules/resistance.gd")
const Contribs = preload("res://game/rules/contribs.gd")
const Layers = preload("res://game/rules/layers.gd")
const Ability = preload("res://game/rules/ability.gd")
const Effects = preload("res://game/rules/effects.gd")
const Pools = preload("res://game/rules/pools.gd")

static func interact(ctx: Dictionary, actor: String, object_id: String) -> Variant:
	var probe := {"db": ctx.db, "s": Clone.clone_battle_state(ctx.s)}
	var checked: Variant = _execute_interact(probe, actor, object_id)
	if State.failed(checked):
		return {"code": "bad-target", "detail": "invalid-object-effect"}
	if checked != null:
		return checked
	return _execute_interact(ctx, actor, object_id)

static func _valuable(object: Dictionary) -> bool:
	return object.get("salvage", {}).values().any(func(n: Variant) -> bool: return n > 0)

static func _execute_interact(ctx: Dictionary, actor: String, object_id: String) -> Variant:
	if not ctx.s.units.has(actor):
		return {"code": "bad-actor"}
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	if runtime.active != actor or runtime.unitStatus.get(actor) != "active":
		return {"code": "not-active"}
	var object: Variant = State.find_id(ctx.s.map.get("objects", []), object_id)
	if object == null or not State.in_bounds(ctx.s, object.at) or object.get("collected", false):
		return {"code": "bad-target"}
	var effects: Array = object.get("effects", [])
	var debris: float = object.get("debris", 0)
	if effects.is_empty() and debris == 0 and not _valuable(object):
		return {"code": "bad-target"}
	var u: Dictionary = ctx.s.units[actor]
	var pid: Variant = State.commander_of(ctx, actor)
	if State.failed(pid):
		return pid
	if debris != 0:
		var has_manipulator: Variant = _has_manipulator(ctx, actor)
		if State.failed(has_manipulator):
			return has_manipulator
		if not has_manipulator:
			return {"code": "require-failed", "detail": "no-manipulator"}
	if State.distance(u.pos, object.at) > 1:
		return {"code": "out-of-range"}
	if u.controlMode in ["none", "disabled"]:
		return {"code": "no-commander"}
	var cost := [{"owner": "person", "pool": "ap", "amount": ctx.db.rules.constants.get("battlefieldInteractApCost", 1)}]
	if pid == null:
		return {"code": "cannot-pay"}
	var payable: Variant = Pools.can_pay(ctx, actor, pid, cost)
	if State.failed(payable):
		return payable
	if not payable:
		return {"code": "cannot-pay"}
	var resupply := false
	for ref: Variant in effects:
		var id: String = ref if ref is String else ref.effect
		var effect: Variant = ctx.db.get_def("effect", id)
		if effect == null or effect.scope in ["part", "layer"]:
			return {"code": "bad-target"}
		resupply = resupply or id.ends_with("effect/battlefield-resupply")
	if resupply and (not u.pools.has("charge") or u.pools.charge.cur >= u.pools.charge.max) and debris == 0 and not _valuable(object):
		return {"code": "bad-target", "detail": "resupply-unneeded"}
	runtime["actionSeq"] = float(runtime.actionSeq) + 1.0
	var paid: Variant = Pools.pay(ctx, actor, pid, cost, "interact")
	if State.failed(paid):
		return paid
	for ref: Variant in effects:
		var applied: Variant = Effects.apply_effect(ctx, ref, {"unit": actor, "person": pid, "cell": object.at, "faction": u.owner}, actor)
		if State.failed(applied):
			return applied
	if debris != 0:
		if not ctx.s.map.has("debrisAmmo"):
			ctx.s.map["debrisAmmo"] = {}
		ctx.s.map.debrisAmmo[actor] = float(ctx.s.map.debrisAmmo.get(actor, 0)) + debris
	if object.has("salvage"):
		if not ctx.s.map.has("salvage"):
			ctx.s.map["salvage"] = []
		var collected := {"object": object.id, "owner": u.owner, "materials": object.salvage.duplicate()}
		if object.has("sourceUnit"):
			collected["fromUnit"] = object.sourceUnit
		ctx.s.map.salvage.append(collected)
	object["collected"] = true
	var event := State.emit(ctx, "BattlefieldObjectCollected", {"unit": actor, "object": object.id, "x": object.at.x, "y": object.at.y})
	return event if State.failed(event) else null

static func damage_terrain(ctx: Dictionary, at: Dictionary, amount: float, actor: String) -> Variant:
	var terrain := State.terrain_at(ctx, at)
	if State.failed(terrain):
		return terrain
	var destructible: Variant = terrain.get("destructible")
	if destructible == null or amount <= 0.0:
		return null
	var key := Ids.cell_key(at.x, at.y)
	var hp := maxf(0.0, float(ctx.s.map.featureHp.get(key, destructible.hp)) - amount)
	ctx.s.map.featureHp[key] = hp
	var event := State.emit(ctx, "FeatureDamaged", {"unit": actor, "x": at.x, "y": at.y, "terrain": terrain.id, "amount": amount, "hp": hp})
	if State.failed(event):
		return event
	if hp > 0.0:
		return null
	var next := State.require_def(ctx, "terrain", destructible.becomes)
	if State.failed(next):
		return next
	ctx.s.map.terrain[int(at.y * ctx.s.map.width + at.x)] = next.id
	ctx.s.map.featureHp.erase(key)
	if next.has("destructible"):
		ctx.s.map.featureHp[key] = next.destructible.hp
	var object_id := "debris:" + key
	if not ctx.s.map.has("objects"):
		ctx.s.map["objects"] = []
	if State.find_id(ctx.s.map.objects, object_id) == null:
		ctx.s.map.objects.append({"id": object_id, "name": "崩塌碎石", "kind": "debris", "at": at.duplicate(),
			"debris": ctx.db.rules.constants.get("battlefieldDebrisCount", 1)})
	event = State.emit(ctx, "FeatureDestroyed", {"unit": actor, "x": at.x, "y": at.y, "from": terrain.id, "to": next.id})
	return event if State.failed(event) else null

static func leave_remains(ctx: Dictionary, id: String) -> Variant:
	var u := State.unit(ctx, id)
	if State.failed(u):
		return u
	var infantry: Variant = ctx.db.get_def("frame", "frame/infantry")
	var frame: Variant = ctx.db.get_def("frame", u.frame)
	if (infantry != null and u.frame == infantry.id) or (frame != null and "infantry" in frame.tags):
		return null
	if not ctx.s.map.has("objects"):
		ctx.s.map["objects"] = []
	var objects: Array = ctx.s.map.objects
	if objects.any(func(o: Dictionary) -> bool: return o.get("sourceUnit") == id):
		return null
	var corpse: bool = ctx.s.rt.monsters.has(id)
	var object_id := "remains:" + id
	while State.find_id(objects, object_id) != null:
		object_id += ":1"
	var stock := "stock:flesh" if corpse else "stock:scrap"
	var constant := "battlefieldCorpseSalvage" if corpse else "battlefieldWreckSalvage"
	objects.append({"id": object_id, "name": "遺骸" if corpse else "機體殘骸", "kind": "corpse" if corpse else "wreck",
		"at": u.pos.duplicate(), "sourceUnit": id, "salvage": {stock: ctx.db.rules.constants.get(constant, 5)}})
	return null

static func _has_manipulator(ctx: Dictionary, actor: String) -> Variant:
	var parts: Variant = State.part_defs(ctx, actor)
	if State.failed(parts):
		return parts
	return parts.any(func(p: Dictionary) -> bool: return "manipulator" in p.functions and not ctx.s.units[actor].parts[p.id].broken)

static func _visible(ctx: Dictionary, actor: Dictionary, target: Dictionary) -> Variant:
	if not ctx.s.knowledge.has(actor.owner):
		return true
	for observer: Dictionary in ctx.s.units.values():
		if ctx.s.rt.unitStatus.get(observer.id) != "active" or observer.owner != actor.owner:
			continue
		var commander: Variant = State.commander_of(ctx, observer.id)
		if State.failed(commander):
			return commander
		var sight: Variant = Contribs.role_attr(ctx, Ability._subject(observer.id, commander), "perception")
		if State.failed(sight):
			return sight
		if State.distance(observer.pos, target.pos) <= sight:
			return true
	return false

static func throw_debris(ctx: Dictionary, actor: String, target: String) -> Variant:
	var manipulator: Variant = _has_manipulator(ctx, actor)
	if State.failed(manipulator):
		return manipulator
	if not manipulator:
		return {"code": "require-failed", "detail": "no-manipulator"}
	if not ctx.s.units.has(target) or ctx.s.rt.unitStatus.get(target) != "active":
		return {"code": "bad-target"}
	var hostile: Variant = State.hostile(ctx, actor, target)
	if State.failed(hostile):
		return hostile
	if not hostile:
		return {"code": "bad-target"}
	var u: Dictionary = ctx.s.units[actor]
	var to: Dictionary = ctx.s.units[target]
	var pid: Variant = State.commander_of(ctx, actor)
	if State.failed(pid):
		return pid
	var visible: Variant = _visible(ctx, u, to)
	if State.failed(visible):
		return visible
	if not visible:
		return {"code": "bad-target"}
	if State.distance(u.pos, to.pos) > ctx.db.rules.constants.get("battlefieldDebrisRange", 3):
		return {"code": "out-of-range"}
	var los: Variant = Ability.los(ctx, u.pos, to.pos)
	if State.failed(los):
		return los
	if not los:
		return {"code": "no-los"}
	if ctx.s.map.get("debrisAmmo", {}).get(actor, 0) < 1:
		return {"code": "cannot-pay", "detail": "debris"}
	var cost := [{"owner": "person", "pool": "ap", "amount": ctx.db.rules.constants.get("battlefieldDebrisApCost", 1)}]
	if pid == null:
		return {"code": "cannot-pay"}
	var payable: Variant = Pools.can_pay(ctx, actor, pid, cost)
	if State.failed(payable):
		return payable
	if not payable:
		return {"code": "cannot-pay"}
	var attack: Variant = ModuleCache.resolve_module("attack")
	var part: Variant = attack.pick_part(ctx, target)
	if State.failed(part):
		return part
	ctx.s.rt["actionSeq"] = float(ctx.s.rt.actionSeq) + 1.0
	var paid: Variant = Pools.pay(ctx, actor, pid, cost, "throwDebris")
	if State.failed(paid):
		return paid
	ctx.s.map.debrisAmmo[actor] = float(ctx.s.map.debrisAmmo[actor]) - 1.0
	var resistance: Variant = Resistance.resistance(ctx, actor, null, target)
	if State.failed(resistance):
		return resistance
	var factor: Variant = attack.damage_factor(ctx, actor, null, target)
	if State.failed(factor):
		return factor
	var packet := {"type": "kinetic", "amount": float(ctx.db.rules.constants.get("battlefieldDebrisDamage", 12)) * float(factor), "armorPen": 0, "resistPen": 0}
	if resistance != null and resistance.has("reach"):
		packet["reach"] = resistance.reach
	var applied: Variant = Layers.apply_packet(ctx, target, part, packet, actor)
	if State.failed(applied):
		return applied
	var event := State.emit(ctx, "DebrisThrown", {"unit": actor, "target": target, "part": part})
	if State.failed(event):
		return event
	if ctx.s.rt.unitStatus.get(target) == "active":
		var dead: Variant = Layers.is_dead(ctx, target)
		if State.failed(dead):
			return dead
		if dead:
			return attack.kill_unit(ctx, target, actor)
	return null

