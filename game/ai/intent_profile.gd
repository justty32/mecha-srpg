extends RefCounted

const Query = preload("res://game/ai/rules_query.gd")
const INTENTS := ["eliminate", "hunt", "guardNest", "hold", "escort", "reachExit", "killTarget", "capture", "survive"]

static func _own(ctx: Dictionary) -> Array:
	return Query.keys(ctx.s.units).filter(func(id: String) -> bool: return ctx.s.units[id].owner == ctx.slot)


static func species(q: Variant, s: Dictionary, id: String) -> Variant:
	return q.species_intent(s, id) if q.has_method("species_intent") else null


static func tags_for(q: Variant, s: Dictionary, id: String) -> Variant:
	var tags: Variant = q.unit_tags(s, id)
	if Query.failed(tags):
		return tags
	var species: Variant = species(q, s, id)
	if Query.failed(species):
		return species
	return tags + species.behaviors if species != null else tags


static func is_monster(q: Variant, s: Dictionary, id: String) -> Variant:
	if Query.runtime(s).get("monsters", {}).has(id):
		return true
	var tags: Variant = q.unit_tags(s, id)
	if Query.failed(tags):
		return tags
	return "kaiju" in tags


static func mobile(q: Variant, s: Dictionary, id: String) -> Variant:
	var tags: Variant = tags_for(q, s, id)
	if Query.failed(tags):
		return tags
	if tags.any(func(tag: String) -> bool: return tag in ["anchored", "tide-anchor", "nest", "immobile"]):
		return false
	var pid: Variant = q.commander_of(s, id)
	if Query.failed(pid):
		return pid
	var ap: Variant = Query.person(s, pid).get("pools", {}).get("ap", s.units[id].pools.get("ap"))
	if ap != null and ap.max <= 0:
		return false
	var defs: Variant = q.part_defs(s, id)
	if Query.failed(defs):
		return defs
	return defs.any(func(part: Dictionary) -> bool:
		return "locomotion" in part.functions and not s.units[id].parts.get(part.id, {}).get("broken", false))


static func infer_intent(ctx: Dictionary) -> Dictionary:
	var objectives: Array = Query.runtime(ctx.s).get("objectives", []).filter(func(o: Dictionary) -> bool:
		return o["for"] == ctx.slot and o.onComplete != "lose")
	if not objectives.is_empty():
		return {"kind": objectives[0].kind, "source": "objective", "objective": objectives[0], "objectives": objectives}
	var index: float = ctx.params.get("intent", -1)
	if index >= 0 and index < INTENTS.size() and floorf(index) == index:
		return {"kind": INTENTS[int(index)], "source": "profile"}
	var exists := false
	var territorial := false
	for id: String in _own(ctx):
		var monster: Variant = is_monster(ctx.q, ctx.s, id)
		if Query.failed(monster):
			return monster
		if not monster:
			continue
		exists = true
		var tags: Variant = tags_for(ctx.q, ctx.s, id)
		if Query.failed(tags):
			return tags
		var spawner: Variant = _has_spawner(ctx.q, ctx.s, id, tags)
		if Query.failed(spawner):
			return spawner
		if spawner:
			return {"kind": "guardNest", "source": "species"}
		territorial = territorial or "territorial" in tags
	if exists:
		return {"kind": "hold" if territorial else "hunt", "source": "species"}
	return {"kind": "eliminate", "source": "default"}


static func _has_spawner(q: Variant, s: Dictionary, id: String, tags: Array) -> Variant:
	if "spawner" in tags:
		return true
	var parts: Variant = q.part_defs(s, id)
	if Query.failed(parts):
		return parts
	return parts.any(func(part: Dictionary) -> bool: return "spawner" in part.functions)


static func select_commander(ctx: Dictionary) -> Variant:
	var q: Variant = ctx.q
	var s: Dictionary = ctx.s
	var ranks: Array = []
	for id: String in _own(ctx):
		var enabled: Variant = q.is_active(s, id)
		if Query.failed(enabled):
			return enabled
		if not enabled:
			continue
		var eligibility: Variant = _can_lead(q, s, id)
		if Query.failed(eligibility):
			return eligibility
		if not eligibility:
			continue
		var pid: Variant = q.commander_of(s, id)
		if Query.failed(pid):
			return pid
		var person := Query.person(s, pid)
		ranks.append({"id": id, "resolve": person.get("attrsBase", {}).get("resolve", 0), "level": person.get("level", 0)})
	Query.stable_sort(ranks, func(a: Dictionary, b: Dictionary) -> bool:
		if a.resolve != b.resolve:
			return a.resolve > b.resolve
		return a.level > b.level if a.level != b.level else Query.locale_less(a.id, b.id))
	return ranks[0].id if not ranks.is_empty() else null


static func _can_lead(q: Variant, s: Dictionary, id: String) -> Variant:
	var monster: Variant = is_monster(q, s, id)
	if Query.failed(monster):
		return monster
	if not monster:
		var pid: Variant = q.commander_of(s, id)
		if Query.failed(pid):
			return pid
		return pid != null or s.units[id].controlMode == "scripted"
	var tags: Variant = tags_for(q, s, id)
	if Query.failed(tags):
		return tags
	if tags.any(func(tag: String) -> bool: return tag in ["spawner", "tide-anchor", "anchored"]):
		return true
	var spawner: Variant = _has_spawner(q, s, id, tags)
	if Query.failed(spawner):
		return spawner
	if spawner:
		return true
	var grade: Variant = q.unit_grade(s, id)
	if Query.failed(grade):
		return grade
	return grade in ["S", "SS", "SSS"]


