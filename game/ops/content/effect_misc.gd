extends RefCounted
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Rng = preload("res://game/core/rng.gd")
const Places = preload("res://game/ops/world/places.gd")

static func apply(s: Dictionary, ctx: Dictionary, effect: Dictionary, scope: Dictionary) -> Dictionary:
	if effect.has("spawnContract"):
		var d: Dictionary = ctx.world.require_def("contract", effect.spawnContract)
		if not Result.is_ok(d): return d
		var request := {"template": d.value.id}
		if effect.get("near"): request["near"] = effect.near
		s.pendingContracts.append(request)
	elif effect.has("spawnEvent"):
		var d: Dictionary = ctx.world.require_def("event", effect.spawnEvent)
		if not Result.is_ok(d): return d
		s.pendingEvents.append(d.value.id)
	elif effect.has("setPlace"):
		var place := Places.require_place(s, ctx, effect.setPlace.id)
		if not Result.is_ok(place): return place
		var id: String = place.value.id; var node: Variant = s.places.get(id)
		if node == null: return Result.failure("缺少節點狀態：%s" % id)
		var cloned := Clone.clone_value(effect.setPlace.patch)
		if not Result.is_ok(cloned): return cloned
		var def: String = node.def; node.merge(cloned.value, true); node["def"] = def
		if effect.setPlace.get("clearBlight"):
			var clear: Dictionary = load("res://game/ops/world/patches.gd").clear_place_blight(s, ctx, id)
			if not Result.is_ok(clear): return clear
	elif effect.has("setRift"):
		var rift: Variant = s.rifts.get(effect.setRift.id)
		if rift == null: return Result.failure("缺少營運實體：%s" % effect.setRift.id)
		var before: String = rift.phase; var id: String = rift.id
		var cloned := Clone.clone_value(effect.setRift.patch)
		if not Result.is_ok(cloned): return cloned
		rift.merge(cloned.value, true); rift["id"] = id
		if scope.get("operation") and before != rift.phase:
			var e: Dictionary = ctx.emit.call("RiftPhase", {"rift": id, "from": before, "to": rift.phase})
			if not Result.is_ok(e): return e
	elif effect.has("nameMech"):
		var e: Dictionary = effect.nameMech
		if not s.mechs.has(e.mech): return Result.failure("缺少營運實體：%s" % e.mech)
		if e.name.strip_edges().is_empty(): return Result.failure("機甲名稱不可空白")
		if not s.roster.names.has(e.mech): s.roster.names[e.mech] = []
		s.roster.names[e.mech].append({"name": e.name, "by": e.by, "day": s.clock.day, "kind": e.get("kind", "title")})
		var event: Dictionary = ctx.emit.call("Named", {"mech": e.mech, "by": e.by, "index": s.roster.names[e.mech].size() - 1})
		if not Result.is_ok(event): return event
	elif effect.has("restraintChoice"):
		var input: Dictionary = effect.restraintChoice; var beast: Variant = s.restraint.beasts.get(input.mech)
		if beast == null: return Result.success(false)
		var ops: GDScript = load("res://game/ops/content/opseffect.gd")
		if input.action == "kill":
			var stiffened: Dictionary = ops.stiffen(s, ctx, input.mech)
			if not Result.is_ok(stiffened): return stiffened
		elif input.action == "release":
			ops.remove_restraint(s, input.mech)
			var e: Dictionary = ctx.emit.call("LostMech", {"mech": input.mech})
			if not Result.is_ok(e): return e
		else:
			s.flags["restraintHoursOwed"] = s.flags.get("restraintHoursOwed", 0) + input.get("hours", 0); beast["wear"] = input.get("wear", 60); s.flags["looseDay:%s" % input.mech] = s.clock.day
			var keys: Array = s.roster.employment.keys(); keys.sort(); var tech: Variant = null
			for id in keys:
				if s.roster.employment[id].role == "technician": tech = id; break
			if tech != null and Rng.chance(s.rng, input.get("injuryChance", 0)):
				var hp: Variant = s.roster.persons.get(tech, {}).get("pools", {}).get("hp")
				if hp != null: hp["cur"] = maxf(0, hp.cur - input.get("injuryHp", 0))
			var e: Dictionary = ctx.emit.call("Suppressed", {"mech": input.mech})
			if not Result.is_ok(e): return e
	elif effect.has("salvage"): return load("res://game/ops/content/effect_salvage.gd").apply(s, ctx, effect.salvage)
	elif effect.has("applyEffect"):
		var result: Dictionary = load("res://game/ops/content/effect_core.gd").apply(s, ctx, effect.applyEffect, scope)
		if not Result.is_ok(result): return result
	else: return Result.failure("未知 OpsEffect")
	return Result.success(true)
