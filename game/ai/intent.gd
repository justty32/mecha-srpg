extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const Retreat = preload("res://game/ai/retreat.gd")
const Score = preload("res://game/ai/score_math.gd")
const Profile = preload("res://game/ai/intent_profile.gd")
const Goals = preload("res://game/ai/intent_goals.gd")
const DEFAULTS := {
	"individualRetreatMinRound": 3,
	"intentGiveUpRatio": 0.45, "intentGiveUpLoss": 0.7, "intentMinRound": 8,
	"intentStallRounds": 5, "intentTravelPerRound": 4, "intentExitReserve": 1, "intentDamageAlpha": 0.4,
	"individualFleeHp": 0.25, "pilotFleeHp": 0.2, "commanderScatter": 0.6, "humanCommanderScatter": 0.3,
	"rotateHp": 0.45, "rotatePool": 0.15, "rotateRounds": 2, "rotateCooldown": 3,
	"retreatForceRatio": 0.5, "retreatMinRound": 3, "retreatDamage": 0.35,
}
const INTENTS = Profile.INTENTS

static func _own(ctx: Dictionary) -> Array:
	return Query.keys(ctx.s.units).filter(func(id: String) -> bool: return ctx.s.units[id].owner == ctx.slot)


static func infer_intent(ctx: Dictionary) -> Dictionary:
	return Profile.infer_intent(ctx)


static func select_commander(ctx: Dictionary) -> Variant:
	return Profile.select_commander(ctx)


static func mobile(q: Variant, s: Dictionary, id: String) -> Variant:
	return Profile.mobile(q, s, id)


static func _needs_rest(ctx: Dictionary, id: String, p: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var s: Dictionary = ctx.s
	var u: Dictionary = s.units[id]
	var pid: Variant = q.commander_of(s, id)
	if Query.failed(pid):
		return pid
	var person := Query.person(s, pid)
	var abilities: Variant = q.abilities_of(s, id)
	if Query.failed(abilities):
		return abilities
	var low_pool := false
	for ability: String in abilities:
		var def: Variant = q.ability_def(ability)
		if Query.failed(def):
			return def
		for cost: Dictionary in def.costs:
			var owner: Dictionary = person if cost.owner == "person" and u.controlMode != "scripted" else u
			var pool: Variant = owner.get("pools", {}).get(cost.pool)
			if cost.pool != "ap" and pool != null and pool.max > 0 and float(pool.cur) / pool.max < p.rotatePool:
				low_pool = true
				break
		if low_pool:
			break
	var tags: Variant = Profile.tags_for(q, s, id)
	if Query.failed(tags):
		return tags
	var negative: bool = tags.any(func(tag: String) -> bool: return tag in ["stagger", "suppressed", "jammed", "numb", "restraint"])
	if not negative:
		for owner: Dictionary in [u, person]:
			for c: Dictionary in owner.get("contribs", []):
				if ".attrs." in c.path and c.op in ["add", "mul"]:
					var value: Variant = q.eval_num(s, c.value, id)
					if Query.failed(value):
						return value
					if value < (0 if c.op == "add" else 1):
						negative = true
						break
			if negative:
				break
	var hp: Variant = Score.hp_fraction(q, s, id)
	if Query.failed(hp):
		return hp
	return hp < p.rotateHp or low_pool or negative or person.get("morale") == "shaken"


static func plan_intent(ctx: Dictionary, memory: Dictionary, assignments: Array) -> Variant:
	var p := DEFAULTS.merged(ctx.params, true)
	var intent := infer_intent(ctx)
	if Query.failed(intent):
		return intent
	var read: Variant = Goals.update_intent(ctx, memory, p, intent, _own(ctx), select_commander)
	if Query.failed(read):
		return read
	for assignment: Dictionary in assignments:
		var error: Variant = _assign_intent(ctx, memory, assignment, assignments, p, intent, read)
		if Query.failed(error):
			return error
	return null


static func _assign_intent(ctx: Dictionary, memory: Dictionary, a: Dictionary, assignments: Array, p: Dictionary, intent: Dictionary, leader_alive: bool) -> Variant:
	var q: Variant = ctx.q
	var s: Dictionary = ctx.s
	var movable: Variant = mobile(q, s, a.unit)
	if Query.failed(movable):
		return movable
	if not movable:
		return null
	if memory.get("leaderLost", false):
		var creature: Variant = Profile.is_monster(q, s, a.unit)
		if Query.failed(creature):
			return creature
		var hash_value := 2166136261
		for codepoint: int in range(a.unit.length()):
			var char_code: int = a.unit.unicode_at(codepoint)
			if char_code > 0xffff:
				char_code = 0xd800 + ((char_code - 0x10000) >> 10)
			hash_value = ((hash_value ^ char_code) * 16777619) & 0xffffffff
		hash_value = ((hash_value ^ (hash_value >> 16)) * 0x45d9f3b) & 0xffffffff
		var fraction := float(hash_value ^ (hash_value >> 16)) / 4294967296.0
		a["intentMode"] = "retreat" if fraction < (p.commanderScatter if creature else p.humanCommanderScatter) else "instinct"
		return null
	if memory.get("retreat", false):
		a["intentMode"] = "retreat"
		return null
	if not leader_alive:
		return null
	var creature: Variant = Profile.is_monster(q, s, a.unit)
	if Query.failed(creature):
		return creature
	if creature:
		if intent.kind == "guardNest":
			a["protect"] = memory.commander
			a["intentMode"] = "gather"
		return null
	var relief: Variant = _has_relief(ctx, a.unit, assignments, p)
	if Query.failed(relief):
		return relief
	if relief:
		var rest: Variant = _needs_rest(ctx, a.unit, p)
		if Query.failed(rest):
			return rest
		var rotation: Variant = memory.rotations.get(a.unit)
		if (rotation == null or s.round >= rotation.ready) and rest:
			rotation = {"until": s.round + p.rotateRounds, "ready": s.round + p.rotateRounds + p.rotateCooldown}
			memory.rotations[a.unit] = rotation
		if rotation != null and s.round < rotation.until and rest:
			a["intentMode"] = "regroup"
	return null


static func _has_relief(ctx: Dictionary, id: String, assignments: Array, p: Dictionary) -> Variant:
	for other: Dictionary in assignments:
		if other.unit == id:
			continue
		var active: Variant = ctx.q.is_active(ctx.s, other.unit)
		if Query.failed(active):
			return active
		if not active:
			continue
		var moving: Variant = mobile(ctx.q, ctx.s, other.unit)
		if Query.failed(moving):
			return moving
		if not moving:
			continue
		var rest: Variant = _needs_rest(ctx, other.unit, p)
		if Query.failed(rest):
			return rest
		if not rest:
			return true
	return false


static func individual_retreat(ctx: Dictionary, id: String) -> Variant:
	var q: Variant = ctx.q
	var s: Dictionary = ctx.s
	if Query.runtime(s).get("noRetreat", false) or s.units[id].controlMode == "berserk":
		return false
	var movable: Variant = mobile(q, s, id)
	if Query.failed(movable) or not movable:
		return movable
	var species: Variant = Profile.species(q, s, id)
	if Query.failed(species):
		return species
	var p := DEFAULTS.merged(species.params if species != null else {}, true).merged(ctx.params, true)
	var ready: Variant = Retreat.individual_retreat_ready(q, s, id, p)
	if Query.failed(ready) or not ready:
		return ready
	var pid: Variant = q.commander_of(s, id)
	if Query.failed(pid):
		return pid
	var creature: Variant = Profile.is_monster(q, s, id)
	if Query.failed(creature):
		return creature
	if not creature and pid == null and s.units[id].controlMode != "scripted":
		return false
	var hp: Variant = Score.hp_fraction(q, s, id)
	if Query.failed(hp):
		return hp
	if creature:
		return hp < p.individualFleeHp
	if hp < p.pilotFleeHp:
		return true
	var morale: Variant = Query.person(s, pid).get("morale")
	return Retreat.should_retreat(ctx, morale, 1, p, id) if morale in ["breaking", "fleeing"] else false
