extends RefCounted

const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")
const Ids = preload("res://game/core/ids.gd")
const Files = preload("res://game/platform/content_files.gd")
const Bands = preload("res://game/sim/probe_bands.gd")

const BASELINES := "res://game/sim/probe_baselines.json"


static func plan_probe(db: Variant, id: String, opts: Dictionary = {}, numeric_bands: Variant = null) -> Dictionary:
	if numeric_bands == null:
		var bands := Bands.read_bands(opts.get("bands", Bands.DEFAULT_SOURCE))
		if not Result.is_ok(bands):
			return bands
		numeric_bands = bands.value
	var loaded := Files.read_json(BASELINES)
	if not Result.is_ok(loaded):
		return loaded
	var baseline: Dictionary = loaded.value
	var warnings: Array = []
	var findings: Array = []
	var carrier := id
	var focus: Variant = null
	if Ids.kind_of(id) == "ability":
		var ability: Dictionary = db.require_def("ability", id)
		if not Result.is_ok(ability):
			return ability
		focus = ability.value.id
		var candidates: Array = []
		for kind in ["frame", "monster"]:
			for definition in db.all(kind):
				var abilities := unit_abilities(db, {"mech" if kind == "frame" else kind: definition.id})
				if not Result.is_ok(abilities):
					return abilities
				if focus in abilities.value:
					candidates.append(definition.id)
		candidates.sort()
		if candidates.is_empty():
			return Result.failure(id + " 找不到載體（frame innate／defaultLoadout／species／monster）")
		carrier = candidates[0]
	var kind: Variant = Ids.kind_of(carrier)
	var pairings: Array = []
	if kind == "scenario":
		var definition: Dictionary = db.require_def("scenario", carrier)
		if not Result.is_ok(definition):
			return definition
		var copied := Clone.clone_value(definition.value)
		if not Result.is_ok(copied):
			return copied
		var scenario: Dictionary = copied.value
		scenario["rounds"] = opts.get("rounds", scenario.get("rounds", 20))
		var slots: Array = scenario.slots.keys()
		slots.sort()
		var protagonist: String = "player" if scenario.slots.has("player") else slots[0]
		if protagonist != "player":
			warnings.append("情境沒有 player；以 %s 為主角方" % protagonist)
		for spawn in scenario.slots[protagonist].units:
			var found := _scan(db, spawn, warnings, numeric_bands)
			if not Result.is_ok(found):
				return found
			findings.append_array(found.value)
		carrier = scenario.id
		pairings.append({"name": carrier, "scenario": scenario, "protagonist": protagonist})
	elif kind in ["frame", "monster"]:
		var definition: Dictionary = db.require_def(kind, carrier)
		if not Result.is_ok(definition):
			return definition
		var def: Dictionary = definition.value
		carrier = def.id
		if not baseline.grades.has(def.grade):
			return Result.failure("沒有 %s 級基準（僅支援 D／C／B／A／S）" % def.grade)
		var grade: Dictionary = baseline.grades[def.grade]
		var hero: Dictionary = {"at": baseline.playerAt.duplicate()}
		if kind == "frame":
			hero["mech"] = def.id
			hero["components"] = def.get("defaultLoadout", {}).duplicate()
			var crew := _crew(db, def.bodyPlan, grade, baseline)
			if not Result.is_ok(crew):
				return crew
			hero["persons"] = crew.value
			if not def.has("defaultLoadout"):
				warnings.append(def.id + " 沒有 defaultLoadout：空手（仍保留內建能力）")
		else:
			hero["monster"] = def.id
		var found := _scan(db, hero, warnings, numeric_bands)
		if not Result.is_ok(found):
			return found
		findings = found.value
		var opponents: Array = []
		if kind == "frame":
			opponents = [{"name": grade.frame + " ×1", "units": [_mech(baseline, grade, 0)]},
				{"name": grade.monster + " ×1", "units": [{"monster": grade.monster, "at": baseline.enemyAt.duplicate()}]}]
		else:
			var units: Array = []
			for index in range(baseline.monsterOpponents):
				units.append(_mech(baseline, grade, index))
			opponents = [{"name": "%s ×%d" % [grade.frame, baseline.monsterOpponents], "units": units}]
		for opponent in opponents:
			var scenario: Dictionary = {"id": "scenario/content-probe", "map": baseline.map, "rounds": opts.get("rounds", 20),
				"slots": {"player": {"faction": baseline.playerFaction, "units": [hero]},
					"enemy": {"faction": baseline.enemyFaction, "units": opponent.units}},
				"objectives": [{"kind": "eliminate", "params": {}, "for": "player", "onComplete": "win"},
					{"kind": "eliminate", "params": {}, "for": "enemy", "onComplete": "win"}]}
			pairings.append({"name": opponent.name, "protagonist": "player", "scenario": scenario})
	else:
		return Result.failure("不支援的 id：" + id)
	var unique: Array = []
	for warning in warnings:
		if warning not in unique:
			unique.append(warning)
	return Result.success({"id": id, "carrier": carrier, "focusAbility": focus, "warnings": unique, "bands": findings, "pairings": pairings})


static func _mech(baseline: Dictionary, grade: Dictionary, offset: int) -> Dictionary:
	return {"mech": grade.frame, "components": grade.components.duplicate(),
		"persons": [{"id": grade.person, "seat": grade.seat}],
		"at": {"x": baseline.enemyAt.x, "y": baseline.enemyAt.y + offset}}


static func _crew(db: Variant, body_id: String, grade: Dictionary, baseline: Dictionary) -> Dictionary:
	var loaded: Dictionary = db.require_def("bodyplan", body_id)
	if not Result.is_ok(loaded):
		return loaded
	var accepts: Array = []
	for part in loaded.value.parts:
		for seat in part.get("seats", []):
			accepts.append_array(seat.accepts)
	if "pilot" in accepts:
		return Result.success([{"id": grade.person if grade.seat == "pilot" else baseline.grades.C.person, "seat": "pilot"}])
	if "soul" in accepts:
		return Result.success([{"id": baseline.fallbackSoul, "seat": "soul"}])
	return Result.success([])


static func _scan(db: Variant, spawn: Dictionary, warnings: Array, bands: Dictionary) -> Dictionary:
	var unit := _unit(db, spawn)
	if not Result.is_ok(unit):
		return unit
	var abilities := _abilities(db, unit.value)
	if not Result.is_ok(abilities):
		return abilities
	return Bands.scan(db, unit.value, abilities.value, warnings, bands)


static func unit_abilities(db: Variant, spawn: Dictionary) -> Dictionary:
	var unit := _unit(db, spawn)
	if not Result.is_ok(unit):
		return unit
	return _abilities(db, unit.value)


static func _unit(db: Variant, spawn: Dictionary) -> Dictionary:
	if spawn.has("monster"):
		var monster: Dictionary = db.require_def("monster", spawn.monster)
		if not Result.is_ok(monster):
			return monster
		var species: Dictionary = db.require_def("species", monster.value.species)
		if not Result.is_ok(species):
			return species
		return Result.success({"id": monster.value.id, "kind": "monster", "grade": spawn.get("grade", monster.value.grade),
			"body": species.value.bodyPlan, "abilities": species.value.abilities + monster.value.get("extraAbilities", []),
			"partsOverride": monster.value.get("partsOverride", [])})
	var frame: Dictionary = db.require_def("frame", spawn.mech)
	if not Result.is_ok(frame):
		return frame
	return Result.success({"id": frame.value.id, "kind": "frame", "grade": spawn.get("grade", frame.value.grade),
		"body": frame.value.bodyPlan, "abilities": frame.value.innateAbilities.duplicate(),
		"loadout": spawn.get("components", frame.value.get("defaultLoadout", {}))})


static func _abilities(db: Variant, unit: Dictionary) -> Dictionary:
	var refs: Array = unit.abilities.duplicate()
	for component in unit.get("loadout", {}).values():
		var loaded: Dictionary = db.require_def("component", component)
		if not Result.is_ok(loaded):
			return loaded
		refs.append_array(loaded.value.abilities)
	var found: Array = []
	for ref in refs:
		var loaded: Dictionary = db.require_def("ability", ref)
		if not Result.is_ok(loaded):
			return loaded
		if loaded.value.id not in found:
			found.append(loaded.value.id)
	found.sort()
	return Result.success(found)
