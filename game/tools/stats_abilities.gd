extends RefCounted
const Stats = preload("res://game/tools/statistics.gd")
const ORDER := ["D", "C", "B", "A", "S", "SS", "SSS"]

static func generate(data: Dictionary) -> Dictionary:
	var owners: Dictionary = {}
	for f: Dictionary in data.frames:
		for id: String in f.get("innateAbilities", []):
			if not owners.has(id): owners[id] = "mechanical/" + f.grade if f.cls == "mechanical" else "ancient/S" if f.cls == "ancient" else "kaiju/" + f.grade
	for s: Dictionary in data.species:
		var grades: Array = s.get("gradeRange", []).duplicate()
		grades.sort_custom(func(a: String, b: String) -> bool: return ORDER.find(a) > ORDER.find(b))
		for id: String in s.get("abilities", []):
			if not owners.has(id): owners[id] = "kaiju/" + (grades[0] if not grades.is_empty() else "?")
	for c: Dictionary in data.components:
		for id: String in c.get("abilities", []):
			if not owners.has(id): owners[id] = "mechanical/comp" if c.id.trim_prefix("component/").begins_with("mx-") else "other"
	var damage: Dictionary = {}
	var no_packets: Dictionary = {}
	var target_kinds: Dictionary = {}
	var modes: Dictionary = {}
	var tactics: Dictionary = {}
	var friendly: Dictionary = {}
	var damage_types: Dictionary = {}
	var counter := {"count": 0}
	var numeric: Callable = func(v: Variant) -> Variant:
		if Stats.number(v): return v
		if v is Dictionary or v is Array: counter["count"] += 1
		return null
	for a: Dictionary in data.abilities:
		var costs: Array = a.get("costs", [])
		var packets: Array = a.get("packets", [])
		var produces: Array = a.get("produces", [])
		var ap: float = Stats.sum_numbers(costs.filter(func(c: Dictionary) -> bool: return c.pool == "ap").map(func(c: Dictionary) -> Variant: return numeric.call(c.amount)))
		var key: String = owners.get(a.id, "other")
		Stats.count(target_kinds, a.get("target", {}).get("kind"))
		Stats.count(modes, a.get("mode"))
		Stats.count(friendly, a.get("target", {}).get("friendly"))
		for tactic: String in a.get("ai", {}).get("tactics", {}): Stats.count(tactics, tactic)
		for p: Dictionary in packets: Stats.count(damage_types, p.type)
		if packets.is_empty():
			Stats.add(no_packets, key, {"apCost": ap, "cooldown": numeric.call(a.get("cooldown"))})
			continue
		var amount: float = Stats.sum_numbers(packets.map(func(p: Dictionary) -> Variant: return numeric.call(p.amount)))
		var crits: Array = packets.map(func(p: Dictionary) -> Variant: return numeric.call(p.get("crit"))).filter(Stats.number)
		Stats.add(damage, key, {"apCost": ap, "damage": amount, "damagePerAp": amount / ap if ap > 0 else null, "rangeMin": numeric.call(a.get("target", {}).get("range", {}).get("min")), "rangeMax": numeric.call(a.get("target", {}).get("range", {}).get("max")), "accuracy": numeric.call(a.get("accuracy")), "armorPen": Stats.sum_numbers(packets.map(func(p: Dictionary) -> Variant: return numeric.call(p.get("armorPen")))), "crit": crits.max() if not crits.is_empty() else null, "cooldown": numeric.call(a.get("cooldown")), "usesPerBattle": numeric.call(a.get("usesPerBattle")), "otherCostTotal": Stats.sum_numbers(costs.filter(func(c: Dictionary) -> bool: return c.pool != "ap").map(func(c: Dictionary) -> Variant: return numeric.call(c.amount))), "producesHeat": Stats.sum_numbers(produces.filter(func(c: Dictionary) -> bool: return c.pool == "heat").map(func(c: Dictionary) -> Variant: return numeric.call(c.amount))), "effectsOnHit": Stats.sum_numbers(a.get("effects", []).filter(func(e: Dictionary) -> bool: return e.on == "hit").map(func(e: Dictionary) -> Variant: return e.get("apply", []).size()))})
	var result := Stats.finish(damage)
	result.merge({"noPackets": Stats.finish(no_packets), "targetKinds": target_kinds, "modes": modes, "tactics": tactics, "friendly": friendly, "damageTypes": damage_types, "exprCount": counter.count})
	return result
