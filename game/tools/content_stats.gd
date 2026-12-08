extends RefCounted
const Stats = preload("res://game/tools/statistics.gd")
const Abilities = preload("res://game/tools/stats_abilities.gd")
const Files = preload("res://game/platform/content_files.gd")
const CATEGORIES := ["frames", "bodyplans", "components", "abilities", "effects", "species", "monsters", "persons", "scenarios", "maps", "terrains", "models"]

static func by_id(values: Array) -> Dictionary:
	var output: Dictionary = {}
	for value: Dictionary in values: output[value.id] = value
	return output

static func collect(content: String) -> Dictionary:
	var data: Dictionary = {}
	for kind: String in CATEGORIES:
		data[kind] = []
		var path: String = content.path_join("world/models" if kind == "models" else kind)
		var dir := DirAccess.open(path)
		if dir == null: continue
		var files := dir.get_files()
		files.sort()
		for file: String in files:
			if not file.ends_with(".json"): continue
			var parsed := Files.read_json(path.path_join(file))
			if parsed.ok: data[kind].append(parsed.value)
			else: printerr("parse error ", path.path_join(file), ": ", parsed.error)
	return data

static func generate(content: String, date: String = "") -> Dictionary:
	var data := collect(content)
	var plans := by_id(data.bodyplans)
	var species := by_id(data.species)
	var maps := by_id(data.maps)
	var frames: Dictionary = {}
	var grades: Dictionary = {}
	for f: Dictionary in data.frames:
		var record := Stats.plan_info(plans.get(f.bodyPlan, {}))
		var heat := Stats.pool(f.get("pools", []), "heat")
		var charge := Stats.pool(f.get("pools", []), "charge")
		record.merge({"heatMax": heat.get("max"), "heatRegen": absf(heat.regen) if Stats.number(heat.get("regen")) else null, "chargeMax": charge.get("max"), "chargeRegen": absf(charge.regen) if Stats.number(charge.get("regen")) else null, "initiative": f.get("baseAttrs", {}).get("initiative"), "perception": f.get("baseAttrs", {}).get("perception"), "evasion": f.get("baseAttrs", {}).get("evasion"), "innateCount": f.get("innateAbilities", []).size(), "loadoutCount": f.get("defaultLoadout", {}).size(), "burden": f.get("burden")})
		for key: String in record.keys():
			if key.begins_with("resist"): record.erase(key)
		Stats.add(frames, "%s/%s" % [f.cls, f.grade], record)
		Stats.add(grades, f.grade, record)
	var frame_result := Stats.finish(frames)
	frame_result["byGradeAll"] = Stats.finish(grades)
	var monsters: Dictionary = {}
	var families: Dictionary = {}
	for m: Dictionary in data.monsters:
		if not species.has(m.species): printerr("monster ", m.id, ": species not found"); continue
		var sp: Dictionary = species[m.species]
		var pi := Stats.plan_info(plans.get(sp.bodyPlan, {}))
		var attrs: Dictionary = sp.get("baseAttrsByGrade", {}).get(m.grade, {})
		var record := {"totalHp": pi.totalHp, "partCount": pi.partCount, "coreParts": pi.coreParts, "structuralHp": pi.structuralHp, "abilityCount": sp.get("abilities", []).size()}
		for key: String in ["initiative", "perception", "accuracy", "evasion"]: record[key] = attrs.get(key)
		for key: String in pi:
			if key.begins_with("resist"): record[key] = pi[key]
		Stats.add(monsters, m.grade, record)
		Stats.add(families, sp.get("family", "?"), record)
	var monster_result := Stats.finish(monsters)
	monster_result["byFamily"] = Stats.finish(families)
	var components: Dictionary = {}
	for c: Dictionary in data.components:
		var pools: Array = c.get("pools", [])
		Stats.add(components, c.get("slot", "?"), {"hp": c.get("hp"), "size": c.get("size"), "mass": c.get("mass"), "poolMax": pools[0].get("max") if not pools.is_empty() else null, "abilityCount": c.get("abilities", []).size(), "layersAddHp": Stats.sum_numbers(c.get("layersAdd", []).map(func(l: Dictionary) -> Variant: return l.get("layer", {}).get("hp")))})
	var effects: Dictionary = {}
	var paths: Dictionary = {}
	var clocks: Dictionary = {}
	var stacking: Dictionary = {}
	var hooks: Dictionary = {}
	for e: Dictionary in data.effects:
		Stats.add(effects, e.get("scope", "?"), {"clockN": e.get("clock", {}).get("n")})
		Stats.count(clocks, e.get("clock", {}).get("kind"))
		Stats.count(stacking, e.get("stack", {}).get("policy"))
		for key: String in e.get("hooks", {}): Stats.count(hooks, key)
		for c: Dictionary in e.get("contribs", []):
			if not paths.has(c.path): paths[c.path] = []
			paths[c.path].append(c.value if Stats.number(c.value) else NAN)
	var effect_result := Stats.finish(effects)
	effect_result.merge({"clockKinds": clocks, "stackPolicies": stacking, "hookNames": hooks, "contribsByPath": {}})
	var path_keys: Array = paths.keys()
	path_keys.sort()
	for key: String in path_keys:
		var row := Stats.stat(paths[key])
		row["count"] = paths[key].size()
		effect_result.contribsByPath[key] = row
	var persons: Dictionary = {}
	for p: Dictionary in data.persons:
		var record: Dictionary = {}
		for key: String in ["accuracy", "evasion", "resolve", "initiative", "perception", "control"]: record[key] = p.get("attrs", {}).get(key)
		for key: String in ["hp", "ap", "fatigue"]: record[key + "Max"] = Stats.pool(p.get("pools", []), key).get("max")
		record["traitCount"] = p.get("traits", []).size()
		record["beliefCount"] = p.get("will", {}).get("beliefs", []).size()
		Stats.add(persons, p.get("kind", "?"), record)
	var scenarios := scenario_stats(data.scenarios, maps)
	var models: Dictionary = {}
	for m: Dictionary in data.models: Stats.add(models, str(m.tier), {"cost": m.get("cost")})
	var counts: Dictionary = {}
	for kind: String in data: counts[kind] = data[kind].size()
	return {"frames": frame_result, "monsters": monster_result, "abilities": Abilities.generate(data), "components": Stats.finish(components), "effects": effect_result, "persons": Stats.finish(persons), "scenarios": scenarios, "terrains": terrain_stats(data.terrains), "models": Stats.finish(models), "meta": {"content": content, "generated": Time.get_date_string_from_system(true) if date.is_empty() else date, "fileCounts": counts}}

static func scenario_stats(scenarios: Array, maps: Dictionary) -> Dictionary:
	var units: Array = []
	var slots: Array = []
	var rounds: Array = []
	var area: Array = []
	var objectives: Dictionary = {}
	var completions: Dictionary = {}
	for s: Dictionary in scenarios:
		slots.append(s.get("slots", {}).size())
		for slot: Dictionary in s.get("slots", {}).values(): units.append(slot.get("units", []).size())
		if Stats.number(s.get("rounds")): rounds.append(s.rounds)
		if maps.has(s.map): area.append(maps[s.map].width * maps[s.map].height)
		for objective: Dictionary in s.get("objectives", []):
			Stats.count(objectives, objective.kind)
			var values: Array = objective.onComplete if objective.onComplete is Array else [objective.onComplete]
			for value: Variant in values: Stats.count(completions, value.get("kind", value.get("type", value.keys()[0])) if value is Dictionary else value)
	return {"unitsPerSlot": Stats.stat(units), "slotsCount": Stats.stat(slots), "rounds": Stats.stat(rounds), "mapArea": Stats.stat(area), "objectiveKinds": objectives, "onComplete": completions}

static func terrain_stats(terrains: Array) -> Dictionary:
	var legs: Array = []
	var covers: Array = []
	var heights: Array = []
	var nulls := 0
	var destructible := 0
	var blocks := 0
	for t: Dictionary in terrains:
		var leg: Variant = t.get("moveCost", {}).get("leg")
		if Stats.number(leg): legs.append(leg)
		else: nulls += 1
		if Stats.number(t.get("cover")): covers.append(t.cover)
		if Stats.number(t.get("height")): heights.append(t.height)
		if t.get("destructible", false): destructible += 1
		if t.get("blocksLos", false): blocks += 1
	return {"moveCostLeg": Stats.stat(legs), "nullCount": nulls, "cover": Stats.stat(covers), "height": Stats.stat(heights), "destructibleCount": destructible, "blocksLosCount": blocks}
