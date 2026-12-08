extends RefCounted

const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")


static func build(db: Variant, person_states: Dictionary, spawn: Dictionary, id: String, slot: String, pos: Dictionary) -> Dictionary:
	var monster: Dictionary = {}
	var species: Dictionary = {}
	var frame: Dictionary = {}
	var body_id: String
	if spawn.get("monster", "") != "":
		var loaded: Dictionary = db.require_def("monster", spawn.monster)
		if not Result.is_ok(loaded):
			return loaded
		monster = loaded.value
		loaded = db.require_def("species", monster.species)
		if not Result.is_ok(loaded):
			return loaded
		species = loaded.value
		body_id = species.bodyPlan
	else:
		var loaded: Dictionary = db.require_def("frame", spawn.mech)
		if not Result.is_ok(loaded):
			return loaded
		frame = loaded.value
		body_id = frame.bodyPlan
	var body: Dictionary = db.require_def("bodyplan", body_id)
	if not Result.is_ok(body):
		return body
	var seats: Array = []
	for part in body.value.parts:
		seats.append_array(part.get("seats", []))
	var persons := _persons(person_states, spawn.get("persons", []), id, seats)
	if not Result.is_ok(persons):
		return persons
	var unit: Dictionary = {"id": id, "owner": slot, "pos": pos.duplicate(), "persons": persons.value}
	for key in ["presence", "core", "crew", "pools"]:
		if spawn.has(key) and not Undefined.is_undefined(spawn[key]) and (spawn[key] != null or key == "core"):
			var copied := Clone.clone_value(spawn[key])
			if not Result.is_ok(copied):
				return copied
			unit[key] = copied.value
	var built: Dictionary = {"unit": unit}
	if not monster.is_empty():
		var grade: Variant = spawn.get("grade")
		if grade == null or Undefined.is_undefined(grade):
			grade = monster.grade
		unit["monster"] = {"species": monster.species, "grade": grade, "def": monster.id}
		var profile: Dictionary = db.require_def("aiprofile", species.aiProfile)
		if not Result.is_ok(profile):
			return profile
		built["policy"] = profile.value.policy
	else:
		var loadout: Variant = spawn.get("components")
		if loadout == null or Undefined.is_undefined(loadout):
			loadout = frame.get("defaultLoadout")
		if loadout is Dictionary:
			var components: Dictionary = {}
			var keys: Array = loadout.keys()
			keys.sort()
			for key in keys:
				var loaded: Dictionary = db.require_def("component", loadout[key])
				if not Result.is_ok(loaded):
					return loaded
				components[key] = loaded.value.id
			unit["components"] = components
		unit["frame"] = spawn.mech
	return Result.success(built)


static func _persons(states: Dictionary, persons: Array, id: String, seats: Array) -> Dictionary:
	var used: Dictionary = {}
	var assigned: Array = []
	for person in persons:
		var index := seats.find_custom(func(seat: Dictionary) -> bool: return person.seat in seat.accepts and not used.has(seat.id))
		if index < 0:
			return Result.failure("缺少 %s 座位：%s" % [person.seat, id])
		var seat: Dictionary = seats[index]
		used[seat.id] = true
		var state: Variant = states.get(person.id)
		if not state is Dictionary:
			assigned.append({"id": "%s-%s" % [id, seat.id], "def": person.id, "seat": seat.id})
			continue
		var retained: Dictionary = {}
		for key in ["pools", "effects", "contribs", "morale", "will", "attrsBase", "xp", "level"]:
			retained[key] = state.get(key, Undefined.value())
		for key in ["abilities", "driveHours", "maxDrivenGrade"]:
			if state.has(key) and not Undefined.is_undefined(state[key]):
				if key == "driveHours" or (state[key] != null and (not state[key] is String or not state[key].is_empty())):
					retained[key] = state[key]
		var copied := Clone.clone_value(retained)
		if not Result.is_ok(copied):
			return copied
		assigned.append({"id": state.id, "def": state.def, "seat": seat.id, "state": copied.value})
	return Result.success(assigned)
