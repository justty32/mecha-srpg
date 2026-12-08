extends RefCounted
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Rng = preload("res://game/core/rng.gd")
const Cond = preload("res://game/ops/content/cond.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Events = preload("res://game/ops/state/events.gd")
const Places = preload("res://game/ops/world/places.gd")

static func beast_species(ctx: Dictionary, frame: String) -> Variant:
	var monster: Variant = ctx.db.get_def("monster", frame)
	var species: Variant = ctx.db.get_def("species", monster.species if monster != null else frame)
	if species != null: return species
	var fd: Variant = ctx.db.get_def("frame", frame)
	for sp in ctx.db.all("species"):
		if fd != null and sp.capture.frame == fd.id or "base:frame/corpse-%s" % sp.id.get_slice("/", sp.id.get_slice_count("/") - 1) == frame: return sp
	return null

static func remove_restraint(s: Dictionary, id: String) -> void:
	s.restraint["slots"] = s.restraint.slots.map(func(v: Variant) -> Variant: return null if v == id else v)
	s.restraint.beasts.erase(id); s.restraint["carcasses"] = s.restraint.carcasses.filter(func(c: Dictionary) -> bool: return c.id != id)
	s.inventory["mechs"] = s.inventory.mechs.filter(func(v: String) -> bool: return v != id)
	for room in s.ship.rooms.values(): room["items"] = room.items.filter(func(v: String) -> bool: return v != id)
	s["jobs"] = s.jobs.filter(func(j: Dictionary) -> bool: return j.target != id); s.mechs.erase(id)

static func stiffen(s: Dictionary, ctx: Dictionary, id: String) -> Dictionary:
	var mech: Variant = s.mechs.get(id); var species: Variant = beast_species(ctx, mech.frame) if mech != null else null; var slot: int = s.restraint.slots.find(id)
	if mech == null or species == null or slot < 0: return Result.success(null)
	var cfg: Dictionary = ctx.world.require_def("beasts", "beasts/%s" % species.family)
	if not Result.is_ok(cfg): return cfg
	var frame: Dictionary = ctx.db.require_def("frame", mech.frame)
	if not Result.is_ok(frame): return frame
	var cloned := Clone.clone_value(mech.parts)
	if not Result.is_ok(cloned): return cloned
	var carcass := {"id": id, "species": species.id, "grade": frame.value.grade, "parts": cloned.value, "decayPerDay": cfg.value.decay, "slot": slot}
	remove_restraint(s, id); s.restraint.slots[slot] = id; s.restraint.carcasses.append(carcass)
	var e: Dictionary = ctx.emit.call("Stiffened", {"mech": id})
	return Result.success(null) if Result.is_ok(e) else e

static func _bind(value: Variant, bindings: Dictionary) -> Dictionary:
	if value is String and bindings.has(value): return Result.success(bindings[value]) if bindings[value] else Result.failure("missing war binding: %s" % value)
	if value is Array:
		var result: Array = []
		for item in value:
			var b := _bind(item, bindings)
			if not Result.is_ok(b): return b
			result.append(b.value)
		return Result.success(result)
	if value is Dictionary:
		var result: Dictionary = {}
		for key in value:
			var b := _bind(value[key], bindings)
			if not Result.is_ok(b): return b
			result[key] = b.value
		return Result.success(result)
	return Result.success(value)

static func apply_ops_effect(s: Dictionary, ctx: Dictionary, effect: Dictionary, scope: Dictionary = {}) -> Dictionary:
	scope = Cond.normalized_scope(scope)
	if scope.get("operation") or scope.get("targetFaction"):
		var op: Variant = s.get("operations", {}).get(scope.get("operation", ""))
		var bound := _bind(effect, {"$actor": scope.get("faction"), "$target": scope.get("targetFaction"), "$node": scope.get("place", scope.get("node")), "$place": scope.get("place", scope.get("node")), "$rift": scope.get("rift"), "$shell": op.target.get("shell") if op != null else null, "$operation": scope.get("operation")})
		if not Result.is_ok(bound): return bound
		effect = bound.value
	for key in ["blightShift", "lordChoice", "reveal", "setGoal", "spawnActor", "startOperation", "opProgress", "relation", "declareWar", "treaty", "leakModel", "forceLoss", "transferPlace", "transferShell"]:
		if effect.has(key): return load("res://game/ops/content/effect_war.gd").apply(s, ctx, effect, scope)
	if effect.has("ledger"):
		var entry: Dictionary = effect.ledger; var delta := Cond.eval_ops_num(s, ctx, entry.delta, scope)
		if not Result.is_ok(delta): return delta
		if entry.account.begins_with("stock:") and s.ledger.balances.get(entry.account, 0) + delta.value < 0: return Result.success(false)
		var copy: Dictionary = entry.duplicate(); copy["delta"] = delta.value
		if not entry.has("ref") and not entry.get("counter"):
			var event: Dictionary = ctx.emit.call("OpsEffectApplied", {"account": entry.account, "delta": delta.value})
			if not Result.is_ok(event): return event
			copy["ref"] = Events.event_ref(event.value)
		return Ledger.post(s, ctx, copy)
	if effect.has("rep"):
		var keys: Array = effect.rep.keys(); keys.sort()
		for key in keys:
			var id: Variant = scope.get("faction", s.contracts.get(scope.get("contract", ""), {}).get("issuer")) if key == "issuer" else key
			var def: Variant = ctx.world.get_def("faction-ops", id) if id else null; var faction: Variant = s.factions.get(def.id if def != null else id) if id else null
			if faction == null: return Result.failure("缺少勢力：%s" % key)
			var delta := Cond.eval_ops_num(s, ctx, effect.rep[key], scope)
			if not Result.is_ok(delta): return delta
			faction["rep"] = clampf(faction.rep + delta.value, -100, 100)
	elif effect.has("flag"):
		var value := Cond.eval_ops_num(s, ctx, effect.get("value", 1), scope)
		if not Result.is_ok(value): return value
		s.flags[effect.flag] = value.value
	elif effect.has("mood"):
		var keys: Array = effect.mood.keys(); keys.sort()
		for key in keys:
			var ids: Array = s.roster.employment.keys() if key == "all" else [key] if s.roster.persons.has(key) else []
			ids.sort()
			if key != "all" and ids.is_empty():
				var def: Variant = ctx.db.get_def("person", key); var persons: Array = s.roster.persons.keys(); persons.sort()
				for id in persons:
					if def != null and s.roster.persons[id].def == def.id: ids.append(id); break
			if ids.is_empty() and key != "all": return Result.failure("缺少人物：%s" % key)
			var delta := Cond.eval_ops_num(s, ctx, effect.mood[key], scope)
			if not Result.is_ok(delta): return delta
			for id in ids:
				if s.roster.employment.has(id): s.roster.employment[id]["mood"] = clampf(s.roster.employment[id].mood + delta.value, -3, 3)
	elif effect.has("techHours"):
		var value := Cond.eval_ops_num(s, ctx, effect.techHours, scope)
		if not Result.is_ok(value): return value
		var total: float = s.techHours + value.value
		if not is_finite(total) or total < 0: return Result.failure("工時池超界")
		s["techHours"] = total
	else: return load("res://game/ops/content/effect_misc.gd").apply(s, ctx, effect, scope)
	return Result.success(true)

static func apply_ops_effects(s: Dictionary, ctx: Dictionary, effects: Array, scope: Dictionary = {}) -> Dictionary:
	for effect in effects:
		var result := apply_ops_effect(s, ctx, effect, scope)
		if not Result.is_ok(result) or not result.value: return result
	return Result.success(true)
