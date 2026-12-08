extends RefCounted

const Undefined = preload("res://game/core/undefined.gd")
const NumberText = preload("res://game/core/number_text.gd")


static func valid(save: Variant) -> bool:
	if not save is Dictionary or not _number(save.get("version")) or save.version != 1:
		return false
	var scenario: Variant = save.get("scenario", Undefined.value())
	var seed: Variant = save.get("seed")
	return (scenario == null or scenario is String) and _integer(seed) and seed >= 0 \
		and _array(save.get("commands"), _command) and _array(save.get("contentPacks"), _pack) \
		and _optional(save, "setup", _setup) and _optional(save, "snapshot", _snapshot) \
		and (scenario != null or not Undefined.is_undefined(save.get("setup", Undefined.value())) \
			or not Undefined.is_undefined(save.get("snapshot", Undefined.value())))


static func _number(value: Variant) -> bool:
	return value is int or value is float


static func _integer(value: Variant) -> bool:
	return NumberText.is_safe_integer(value)


static func _string(value: Variant) -> bool:
	return value is String


static func _boolean(value: Variant) -> bool:
	return value is bool


static func _positive(value: Variant) -> bool:
	return _integer(value) and value > 0


static func _finite(value: Variant) -> bool:
	return _number(value) and is_finite(float(value))


static func _optional(object: Dictionary, field: String, predicate: Callable) -> bool:
	var value: Variant = object.get(field, Undefined.value())
	return Undefined.is_undefined(value) or predicate.call(value)


static func _array(value: Variant, predicate: Callable) -> bool:
	return value is Array and value.all(predicate)


static func _values(value: Variant, predicate: Callable) -> bool:
	return value is Dictionary and value.values().all(predicate)


static func _cell(value: Variant) -> bool:
	return value is Dictionary and _integer(value.get("x")) and _integer(value.get("y"))


static func _slot_cells(value: Variant) -> bool:
	return _values(value, func(cells: Variant) -> bool:
		return _array(cells, func(cell: Variant) -> bool:
			return _cell(cell) and cell.keys().all(func(key: String) -> bool: return key in ["x", "y"])))


static func _map_slots(value: Dictionary) -> bool:
	return _optional(value, "exitsBySlot", _slot_cells) and _optional(value, "deployZones", _slot_cells)


static func _command(value: Variant) -> bool:
	if not value is Dictionary or not value.get("actor") is String:
		return false
	match value.get("kind"):
		"move":
			return _array(value.get("path"), _cell)
		"useAbility":
			return value.get("ability") is String and _optional(value, "target", func(target: Variant) -> bool:
				return target is Dictionary and _optional(target, "unit", _string) \
					and _optional(target, "part", _string) and _optional(target, "cell", _cell))
		"engagePresence", "throwDebris":
			return value.get("target") is String
		"interact":
			return value.get("object") is String
		"end", "wait", "eject", "retreat":
			return true
	return false


static func _presence(value: Variant) -> bool:
	return value is Dictionary and value.get("aura") is String \
		and _optional(value, "engageable", _boolean) and _optional(value, "captureLocked", _boolean)


static func _setup_unit(unit: Variant) -> bool:
	if not unit is Dictionary or not unit.get("id") is String or not unit.get("owner") is String or not _cell(unit.get("pos")):
		return false
	var monster: Variant = unit.get("monster")
	return (unit.get("frame") is String or (monster is Dictionary and monster.get("species") is String and monster.get("grade") is String)) \
		and _optional(unit, "presence", _presence) \
		and _optional(unit, "persons", func(persons: Variant) -> bool:
			return _array(persons, func(person: Variant) -> bool:
				return person is Dictionary and person.get("id") is String and person.get("def") is String and person.get("seat") is String))


static func _setup(setup: Variant) -> bool:
	if not setup is Dictionary or not setup.get("id") is String or not setup.get("map") is Dictionary:
		return false
	var map: Dictionary = setup.map
	return _positive(map.get("width")) and _positive(map.get("height")) and map.get("fill") is String \
		and _array(map.get("exits"), _cell) and _map_slots(map) \
		and _optional(map, "cells", func(cells: Variant) -> bool:
			return _array(cells, func(cell: Variant) -> bool:
				return cell is Dictionary and _cell(cell.get("at")) and cell.get("terrain") is String)) \
		and _array(setup.get("units"), _setup_unit) \
		and _array(setup.get("objectives"), func(objective: Variant) -> bool:
			return objective is Dictionary and objective.get("kind") is String and objective.get("params") is Dictionary \
				and objective.get("for") is String and objective.get("onComplete") is String) \
		and _optional(setup, "maxRounds", _positive)


static func _snapshot_unit(unit: Variant) -> bool:
	return unit is Dictionary and unit.get("id") is String and unit.get("frame") is String \
		and unit.get("owner") is String and _cell(unit.get("pos")) \
		and _optional(unit, "moveSpent", func(value: Variant) -> bool: return _finite(value) and value >= 0) \
		and _optional(unit, "motion", func(motion: Variant) -> bool:
			return motion is Dictionary and _finite(motion.get("dx")) and _finite(motion.get("dy"))) \
		and _optional(unit, "defense", func(defense: Variant) -> bool:
			return defense is Dictionary and defense.get("ability") is String and str(defense.get("kind")) in ["block", "parry"] \
				and defense.get("part") is String and _positive(defense.get("charges"))) \
		and unit.get("parts") is Dictionary and unit.get("pools") is Dictionary and unit.get("contribs") is Array and unit.get("effects") is Array


static func _snapshot(value: Variant) -> bool:
	if not value is Dictionary or not value.get("map") is Dictionary or not value.get("rng") is Dictionary or not value.get("log") is Dictionary:
		return false
	var map: Dictionary = value.map
	return _integer(value.get("round")) and _array(value.get("order"), _string) \
		and _values(value.get("units"), _snapshot_unit) \
		and _values(value.get("persons"), func(person: Variant) -> bool:
			return person is Dictionary and person.get("id") is String and person.get("def") is String \
				and person.get("pools") is Dictionary and person.get("contribs") is Array and person.get("effects") is Array) \
		and _integer(map.get("width")) and _integer(map.get("height")) and _array(map.get("terrain"), _string) \
		and value.get("factions") is Dictionary and value.get("knowledge") is Dictionary \
		and value.rng.get("state") is String and value.rng.get("inc") is String \
		and _optional(value, "rt", func(runtime: Variant) -> bool:
			return runtime is Dictionary and _map_slots(runtime) and _optional(runtime, "presences", func(presences: Variant) -> bool:
				return _values(presences, func(presence: Variant) -> bool:
					return _presence(presence) and _optional(presence, "engaged", _boolean)))) \
		and value.get("pending") is Array and _array(value.log.get("events"), func(event: Variant) -> bool:
			return event is Dictionary and _integer(event.get("seq")) and _integer(event.get("round")) \
				and event.get("type") is String and event.get("payload") is Dictionary)


static func _pack(value: Variant) -> bool:
	return value is Dictionary and value.get("id") is String and value.get("version") is String \
		and value.get("hash") is String and RegEx.create_from_string(r"\A[0-9a-f]{16}\z").search(value.hash) != null
