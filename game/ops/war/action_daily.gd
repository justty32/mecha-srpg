extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Cond = preload("res://game/ops/content/cond.gd")
const State = preload("res://game/ops/war/state.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Drivers = preload("res://game/ops/war/drivers.gd")
const Treaties = preload("res://game/ops/war/treaties.gd")
const Targets = preload("res://game/ops/war/targets.gd")

static func war_actions_daily2d(s: Dictionary, ctx: Dictionary) -> Dictionary:
	if not s.has("warRng"): return Result.success(null)
	var opened: int = 0
	for r: Dictionary in s.rifts.values():
		if r.openedDay == s.clock.day: opened += 1
	if s.clock.phase == "spring" and opened >= 3:
		for r: Dictionary in s.get("relations", {}).values():
			var driven: Dictionary = Drivers.drive(s, ctx, "pressure-truce", r.a, r.b)
			if not Result.is_ok(driven): return driven
	var cards: Array = []
	for c: Dictionary in ctx.world.all("action"):
		if c.get("lane") == "war" and c.actor == "faction": cards.append(c)
	var ids: Dictionary = State.war_faction_ids(s, ctx)
	if not Result.is_ok(ids): return ids
	for actor: String in ids.value:
		var key: String = "war:" + actor
		if s.get("actionDrawDays", {}).get(key) == s.clock.day: continue
		if not s.has("actionDrawDays"): s["actionDrawDays"] = {}
		s.actionDrawDays[key] = s.clock.day
		var candidates: Array = []
		for card: Dictionary in cards:
			if card.lane != "war" or card.actor != "faction" or s.get("actionCooldowns", {}).get(key + "|" + card.id, 0) > s.clock.day: continue
			var diplomatic: bool = false
			for e: Dictionary in card.effects:
				if e.has("declareWar") or e.has("treaty"): diplomatic = true; break
			var scopes: Array = []
			if diplomatic:
				for r: Dictionary in s.get("relations", {}).values():
					if r.a == actor or r.b == actor: scopes.append({"faction": actor, "targetFaction": r.b if r.a == actor else r.a})
			else: scopes.append({"faction": actor})
			for scope: Dictionary in scopes:
				var condition: Dictionary = Cond.eval_ops_cond(s, ctx, card.valid, scope)
				if not Result.is_ok(condition): return condition
				if not condition.value: continue
				var evaluated: Dictionary = Cond.eval_ops_num(s, ctx, card.weight, scope)
				if not Result.is_ok(evaluated): return evaluated
				var weight: float = evaluated.value
				var valid: bool = true
				for effect: Dictionary in card.effects:
					if effect.has("startOperation"):
						var def: Dictionary = ctx.world.require_def("operation", effect.startOperation)
						if not Result.is_ok(def): return def
						var f: Dictionary = s.factions[actor]
						if not f.has("forces") or f.forces.supply < 40 or f.get("ops", []).size() >= (2 if f.scaleNow == "state" else 1) or not def.value.actorScales.has(f.scaleNow): valid = false; break
						var mult: Dictionary = Cond.eval_ops_num(s, ctx, def.value.weight, scope)
						if not Result.is_ok(mult): return mult
						weight *= mult.value
					var r: Variant = Relations.relation(s, actor, scope.targetFaction) if scope.has("targetFaction") else null
					if effect.has("declareWar") and (r == null or r.state == "war" or r.value > -60 or Relations.has_treaty(s, ctx, r, "ceasefire") or Relations.has_treaty(s, ctx, r, "nonaggression")): valid = false
					if effect.has("treaty"):
						var def: Dictionary = ctx.world.require_def("treaty", effect.treaty.def)
						if not Result.is_ok(def): return def
						var can_sign: Dictionary = Treaties.can_sign_treaty(s, ctx, r, def.value) if r != null else Result.success(false)
						if not Result.is_ok(can_sign): return can_sign
						if not can_sign.value: valid = false
						elif def.value.kind == "ceasefire":
							var cfg: Dictionary = Drivers.diplomacy_rules(ctx)
							if r.weariness < cfg.truceAt: valid = false
							else: weight *= r.weariness / 20.0
						elif def.value.kind == "alliance": weight *= Drivers.alliance_weight(s, ctx, actor, scope.targetFaction)
				if valid and weight > 0: candidates.append({"card": card, "scope": scope, "weight": weight})
		while not candidates.is_empty():
			var draw: Dictionary = Rng.pick_weighted(s.warRng, candidates, func(c: Dictionary) -> float: return c.weight)
			if not Result.is_ok(draw): return draw
			var selected: Dictionary = draw.value
			var card: Dictionary = selected.card
			var scope: Dictionary = selected.scope
			var valid: bool = true
			for e: Dictionary in card.effects:
				if not e.has("startOperation"): continue
				var def: Dictionary = ctx.world.require_def("operation", e.startOperation)
				if not Result.is_ok(def): return def
				var targets: Dictionary = Targets.operation_targets(s, ctx, actor, def.value)
				if not Result.is_ok(targets): return targets
				var found: bool = false
				for target: Dictionary in targets.value:
					var allowed: Dictionary = Targets.operation_allowed(s, ctx, actor, def.value, target)
					if not Result.is_ok(allowed): return allowed
					if allowed.value: found = true; break
				if not found: valid = false; break
			if not valid: candidates.erase(selected); continue
			var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effects(s, ctx, card.effects, scope)
			if not Result.is_ok(applied): return applied
			if not s.has("actionCooldowns"): s["actionCooldowns"] = {}
			s.actionCooldowns[key + "|" + card.id] = s.clock.day + card.cooldownDays
			if not card.effects.is_empty():
				var emitted: Dictionary = ctx.emit.call("WorldAction", {"actor": actor, "action": card.id, "lane": "war"})
				if not Result.is_ok(emitted): return emitted
			break
	return Relations.flush_relations2(s, ctx)
