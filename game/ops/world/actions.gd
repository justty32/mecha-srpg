extends RefCounted
const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Cond = preload("res://game/ops/content/cond.gd")

static func actions_daily2(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var actors: Array = []; var keys: Array = s.factions.keys(); keys.sort()
	for id in keys:
		if not s.factions[id].alive: continue
		var def: Dictionary = ctx.world.require_def("faction-ops", s.factions[id].def)
		if not Result.is_ok(def): return def
		if "world" in def.value.get("actionLanes", ["world"]): actors.append({"id": id, "kind": "faction", "scope": {"faction": id, "tags": def.value.tags}})
	if s.clock.phase == "spring":
		keys = s.rifts.keys(); keys.sort()
		for id in keys:
			if s.rifts[id].phase not in ["closed", "sealed", "receding"]: actors.append({"id": id, "kind": "rift", "scope": {"rift": id, "node": s.rifts[id].site}})
	actors.append({"id": "world", "kind": "world", "scope": {}}); actors.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
	for actor in actors:
		if s.get("actionDrawDays", {}).get(actor.id) == s.clock.day: continue
		var cards: Array = []
		for card in ctx.world.all("action"):
			if card.get("lane") == "war" or card.get("actor") != actor.kind or s.get("actionCooldowns", {}).get("%s|%s" % [actor.id, card.id], 0) > s.clock.day: continue
			var valid := Cond.eval_ops_cond(s, ctx, card.valid, actor.scope)
			if not Result.is_ok(valid): return valid
			if not valid.value: continue
			var weight := Cond.eval_ops_num(s, ctx, card.weight, actor.scope)
			if not Result.is_ok(weight): return weight
			if weight.value > 0: cards.append({"card": card, "weight": weight.value})
		if not s.has("actionDrawDays"): s["actionDrawDays"] = {}
		s.actionDrawDays[actor.id] = s.clock.day
		if cards.is_empty(): continue
		var picked := Rng.pick_weighted(s.rng, cards, func(c: Dictionary) -> float: return c.weight)
		if not Result.is_ok(picked): return picked
		var card: Dictionary = picked.value.card; var first: int = s.pendingContracts.size()
		var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effects(s, ctx, card.effects, actor.scope)
		if not Result.is_ok(applied): return applied
		for request in s.pendingContracts.slice(first):
			if actor.scope.get("faction"): request["issuer"] = actor.scope.faction
			if actor.scope.get("rift"): request["rift"] = actor.scope.rift; request["place"] = actor.scope.get("place", actor.scope.node)
		if not s.has("actionCooldowns"): s["actionCooldowns"] = {}
		s.actionCooldowns["%s|%s" % [actor.id, card.id]] = s.clock.day + card.cooldownDays
		var event: Dictionary = ctx.emit.call("WorldAction", {"actor": actor.id, "action": card.id})
		if not Result.is_ok(event): return event
	return Result.success(null)
