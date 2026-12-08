extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Result = preload("res://game/core/result.gd")

static func run(s: Dictionary, ctx: Dictionary, sortie: Dictionary, result: Dictionary) -> Dictionary:
	var forces: GDScript = load("res://game/ops/war/forces.gd")
	for id in sortie.get("actors", []):
		var actor: Variant = s.actors.get(id)
		if actor == null: continue
		var prefix: String = "%s/actor/%s/" % [sortie.id, id]
		var units: Array = result.units.filter(func(u: Dictionary) -> bool: return u.id.begins_with(prefix))
		if units.is_empty(): continue
		var lost: Dictionary = {}
		for u in units:
			if u.status in ["dead", "captured", "derelict-lost"]: lost[int(u.id.substr(prefix.length()))] = true
		var op: Variant = s.get("operations", {}).get(actor.get("operation", ""))
		var force: Variant = op.get("force") if op != null else s.factions.get(actor.faction, {}).get("forces") if actor.kind == "force" else null
		if force != null:
			var offset := 0; var sorted: Array = force.units.duplicate(); Collation.stable_sort(sorted, _collation_38)
			for unit in sorted:
				if unit.readiness <= 0: continue
				var count: int = unit.count
				for i in count:
					if lost.has(offset + i): unit["count"] -= 1
				offset += count
			actor["str"] = forces.strength(force, op.get("power", forces.model_power(ctx)) if op != null else forces.model_power(ctx))
		else: actor["str"] *= float(units.size() - lost.size()) / units.size()
		if actor.str <= 0 if force != null else lost.size() == units.size():
			if actor.kind == "caravan":
				var e: Dictionary = ctx.emit.call("CaravanLost", {"actor": id, "loc": actor.pos})
				if not Result.is_ok(e): return e
			s.actors.erase(id)
			var e: Dictionary = ctx.emit.call("ActorDespawned", {"actor": id, "kind": actor.kind, "reason": "battle"})
			if not Result.is_ok(e): return e
	return Result.success(null)


static func _collation_38(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.model, b.model) < 0
