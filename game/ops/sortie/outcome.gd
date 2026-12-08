extends RefCounted

static func nullish(data: Dictionary,key: String,fallback: Variant=null) -> Variant:
	var value: Variant=data.get(key)
	return fallback if value==null or preload("res://game/core/undefined.gd").is_undefined(value) else value

static func classify_outcome(result: Dictionary, sortie: Dictionary) -> Dictionary:
	var enemy: Array = result.units.filter(func(u: Dictionary) -> bool: return u.state.owner == "enemy")
	var ratio := float(enemy.filter(func(u: Dictionary) -> bool: return u.status == "dead").size()) / enemy.size() if not enemy.is_empty() else 0.0
	var ordered: Array = sortie.units.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.mech < b.mech)
	var own: Array = []
	for i in ordered.size():
		var matches: Array = result.units.filter(func(u: Dictionary) -> bool: return u.id == ordered[i].mech or u.id == "player-%d" % i)
		own.append(matches[0] if not matches.is_empty() else null)
	var outcome: String
	if result.get("detail") == "repelled":
		outcome = "repelled" if result.winner in ["player", "ally"] else "withdrew"
	elif "player" in result.get("withdrawn", []) or result.reason == "withdrew": outcome = "withdrew"
	elif "enemy" in result.get("withdrawn", []) or result.reason == "repelled": outcome = "repelled"
	elif not enemy.is_empty() and enemy.all(func(u: Dictionary) -> bool: return u.status in ["dead", "retreated"]) and enemy.any(func(u: Dictionary) -> bool: return u.status == "retreated"): outcome = "repelled"
	elif not own.is_empty() and own.all(func(u: Variant) -> bool: return u != null and u.status == "retreated"): outcome = "withdrew"
	elif result.winner == null and result.reason == "timeout": outcome = "timeout"
	else: outcome = "win" if result.winner in ["player", "ally"] else "lost"
	return {"outcome": outcome, "killRatio": ratio}

static func retreat_rules(ctx: Dictionary) -> Dictionary:
	var found: Dictionary = ctx.world.require_def("service", "service/retreat")
	if not found.ok: return found
	return preload("res://game/core/result.gd").success(found.value.retreat)
