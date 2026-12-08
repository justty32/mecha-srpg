extends RefCounted

const ContentDB = preload("res://game/content/content_db.gd")
const Ids = preload("res://game/core/ids.gd")
const Registry = preload("res://game/content/registry.gd")
const Values = preload("res://game/content/value.gd")


static func check(db: ContentDB, definitions: Dictionary, rule_sources: Array, errors: Array, warnings: Array) -> void:
	var pools: Dictionary = {}
	for declarations in db.rules.get("cockpit", {}).get("crewPools", {}).values():
		_collect_pools(declarations, pools)
	for kind in ["frame", "component", "person", "species"]:
		for def in db.all(kind):
			_collect_pools(def.pools, pools)
	for source in definitions.values() + rule_sources:
		_visit(db, pools, source.value, source.path, source.file, errors)
	_check_growth(db, definitions, rule_sources, errors)
	_check_loadouts(db, definitions, errors)
	_check_monsters(db, definitions, errors, warnings)


static func _collect_pools(declarations: Array, pools: Dictionary) -> void:
	for declaration in declarations:
		pools[declaration.id] = true


static func _reference(db: ContentDB, id: String, at: String, file: String, errors: Array) -> void:
	var parsed: Variant = Ids.parse_id(id)
	if parsed != null and parsed.pack != null and Ids.is_content_kind(parsed.kind) and db.get_def(parsed.kind, id) == null:
		Values.issue(errors, file, at, "missing reference " + id)


static func _entry(registries: Dictionary, kind: String, id: Variant, at: String, file: String, errors: Array) -> void:
	if id is String and not Registry.has_entry(registries, kind, id):
		Values.issue(errors, file, at, "unregistered %s: %s" % [kind, id])


static func _entries(registries: Dictionary, kind: String, keys: Variant, at: String, file: String, errors: Array) -> void:
	if keys is Dictionary:
		for key in Values.keys(keys):
			_entry(registries, kind, key, "%s.%s" % [at, key], file, errors)
	elif keys is Array:
		for i in keys.size():
			_entry(registries, kind, keys[i], "%s[%d]" % [at, i], file, errors)


static func _visit(db: ContentDB, pools: Dictionary, value: Variant, at: String, file: String, errors: Array) -> void:
	if value is String:
		_reference(db, value, at, file, errors)
	elif value is Array:
		for i in value.size():
			_visit(db, pools, value[i], "%s[%d]" % [at, i], file, errors)
	elif value is Dictionary:
		if value.get("ref") is String and value.ref.get_slice(".", 0) not in ["self", "target", "part", "layer", "battle"]:
			Values.issue(errors, file, at + ".ref", "invalid NumExpr root: " + value.ref)
		for key in ["pool", "ammoPool", "regenPool"]:
			var id: Variant = value.get(key)
			if id is String and not pools.has(id):
				Values.issue(errors, file, at + "." + key, "undeclared pool " + id)
		_check_registry_fields(db.registries, value, at, file, errors)
		for key in Values.keys(value):
			var location := "%s.%s" % [at, key]
			_reference(db, key, location, file, errors)
			_visit(db, pools, value[key], location, file, errors)


static func _check_registry_fields(registries: Dictionary, value: Dictionary, at: String, file: String, errors: Array) -> void:
	if at == "$":
		for key in ["attrs", "baseAttrs"]:
			if value.get(key) is Dictionary:
				_entries(registries, "attrs", value[key], "$." + key, file, errors)
		if value.get("baseAttrsByGrade") is Dictionary:
			for grade in Values.keys(value.baseAttrsByGrade):
				var attrs: Variant = value.baseAttrsByGrade[grade]
				if attrs is Dictionary:
					_entries(registries, "attrs", attrs, "$.baseAttrsByGrade." + grade, file, errors)
	if value.has("structural"):
		_entry(registries, "layer-types", value.get("type"), at + ".type", file, errors)
	if value.has("amount") and value.has("type"):
		_entry(registries, "damage-types", value.type, at + ".type", file, errors)
	if value.get("when") is String:
		_entry(registries, "layer-types", value.get("layer"), at + ".layer", file, errors)
	if value.has("size") and value.has("type"):
		_entry(registries, "slot-types", value.type, at + ".type", file, errors)
	_entry(registries, "slot-types", value.get("slot"), at + ".slot", file, errors)
	for pair in [["layerFilter", "layer-types"], ["layerTypes", "layer-types"], ["damageTypes", "damage-types"],
			["resist", "damage-types"], ["passThrough", "damage-types"], ["functions", "part-functions"],
			["requireIntact", "part-functions"], ["requireBroken", "part-functions"], ["moveCost", "locomotion"], ["tactics", "tactics"]]:
		var field: Variant = value.get(pair[0])
		var list_field: bool = pair[0] in ["layerFilter", "layerTypes", "damageTypes", "functions", "requireIntact", "requireBroken"]
		if (list_field and field is Array) or (not list_field and field is Dictionary):
			_entries(registries, pair[1], field, at + "." + pair[0], file, errors)


static func _source_file(definitions: Dictionary, id: String) -> String:
	return definitions.get(id, {}).get("file", id)


static func _check_growth(db: ContentDB, definitions: Dictionary, rule_sources: Array, errors: Array) -> void:
	var growth: Variant = db.rules.get("cockpit", {}).get("growth")
	if growth != null:
		var file := "rules/cockpit.json"
		for source in rule_sources:
			if source.file.ends_with(file):
				file = source.file
				break
		var thresholds: Array = growth.abilityHours
		var ordered := true
		for i in range(1, thresholds.size()):
			if thresholds[i] < thresholds[i - 1]:
				ordered = false
				break
		if thresholds.size() < growth.abilityCap or not ordered:
			Values.issue(errors, file, "$.growth.abilityHours", "ability thresholds must cover cap and be ordered")
		_check_abilities(db, growth.abilityPool, file, "$.growth.abilityPool", errors)
		var soul: Variant = db.get_def("person", growth.awakenSoulTemplate)
		if soul == null or soul.kind != "soul":
			Values.issue(errors, file, "$.growth.awakenSoulTemplate", "awakening template must be a soul")
	for person in db.all("person"):
		_check_abilities(db, person.get("abilities", []), _source_file(definitions, person.id), "$.abilities", errors)


static func _check_abilities(db: ContentDB, ids: Array, file: String, at: String, errors: Array) -> void:
	for i in ids.size():
		if db.get_def("ability", ids[i]) == null:
			Values.issue(errors, file, "%s[%d]" % [at, i], "missing ability " + ids[i])


static func _check_loadouts(db: ContentDB, definitions: Dictionary, errors: Array) -> void:
	for frame in db.all("frame"):
		if frame.has("defaultLoadout"):
			_loadout(db, frame.id, frame.defaultLoadout, _source_file(definitions, frame.id), "$.defaultLoadout", errors)
	for scenario in db.all("scenario"):
		var slot_ids: Array = scenario.slots.keys()
		slot_ids.sort()
		for slot in slot_ids:
			var units: Array = scenario.slots[slot].units
			for i in units.size():
				var spawn: Dictionary = units[i]
				if not spawn.has("components"):
					continue
				var file := _source_file(definitions, scenario.id)
				var at := "$.slots.%s.units[%d].components" % [slot, i]
				if not spawn.get("mech", "").is_empty():
					_loadout(db, spawn.mech, spawn.components, file, at, errors)
				else:
					Values.issue(errors, file, at, "components only allowed on mech spawns")


static func _loadout(db: ContentDB, frame_id: String, record: Dictionary, file: String, at: String, errors: Array) -> void:
	var frame: Variant = db.get_def("frame", frame_id)
	var plan: Variant = db.get_def("bodyplan", frame.bodyPlan) if frame != null else null
	if plan == null:
		return
	var slots: Dictionary = {}
	for part in plan.parts:
		for slot in part.slots:
			slots[slot.id] = slot
	var ids := record.keys()
	ids.sort()
	for id in ids:
		var slot: Variant = slots.get(id)
		var component: Variant = db.get_def("component", record[id])
		var path: String = at + "." + id
		if slot == null:
			Values.issue(errors, file, path, "unknown slot %s on %s" % [id, frame.id])
		elif component != null and component.slot != slot.type:
			Values.issue(errors, file, path, "slot type %s does not accept %s (%s)" % [slot.type, component.id, component.slot])


static func _check_monsters(db: ContentDB, definitions: Dictionary, errors: Array, warnings: Array) -> void:
	for person in db.all("person"):
		if person.kind == "human" and person.has("soulGrade"):
			Values.issue(errors, _source_file(definitions, person.id), "$.soulGrade", "soulGrade only allowed on souls")
	for monster in db.all("monster"):
		if not monster.has("partsOverride"):
			continue
		var species: Variant = db.get_def("species", monster.species)
		var plan: Variant = db.get_def("bodyplan", species.bodyPlan) if species != null else null
		if plan == null:
			continue
		var file := _source_file(definitions, monster.id)
		var overrides: Array = monster.partsOverride
		for i in overrides.size():
			var part_id: Variant = overrides[i].get("id")
			if not plan.parts.any(func(part: Dictionary) -> bool: return part.id == part_id):
				Values.issue(errors, file, "$.partsOverride[%d].id" % i,
					"unknown monster part %s" % ("undefined" if part_id == null else part_id))
		var parts: Array = []
		for part in plan.parts:
			var merged: Dictionary = part.duplicate()
			for override in overrides:
				if override.get("id") == part.id:
					merged.merge(override, true)
			parts.append(merged)
		if not parts.any(func(part: Dictionary) -> bool: return "core" in part.functions):
			Values.issue(errors, file, "$.partsOverride", "monster requires a core part")
		var frame: Variant = db.get_def("frame", species.capture.frame)
		var capture: Variant = db.get_def("bodyplan", frame.bodyPlan) if frame != null else null
		_check_capture(parts, overrides, capture, file, errors, warnings)


static func _check_capture(parts: Array, overrides: Array, capture: Variant, file: String, errors: Array, warnings: Array) -> void:
	var hp_differs: Array = []
	for part in parts:
		var part_id: String = part.id
		var index := overrides.find_custom(func(override: Dictionary) -> bool: return override.get("id") == part_id)
		var path := "$.partsOverride" if index < 0 else "$.partsOverride[%d].layers" % index
		if part.layers.is_empty() or part.layers.back().structural != true:
			Values.issue(errors, file, path, "last monster layer must be structural: " + part_id)
		if capture == null:
			continue
		var captured_index: int = capture.parts.find_custom(func(candidate: Dictionary) -> bool: return candidate.id == part_id)
		if captured_index < 0 or capture.parts[captured_index].layers.size() != part.layers.size():
			Values.issue(errors, file, path, "capture layer count differs: " + part_id)
		else:
			var captured: Dictionary = capture.parts[captured_index]
			for i in part.layers.size():
				if part.layers[i].hp != captured.layers[i].hp:
					hp_differs.append(part_id)
					break
	if not hp_differs.is_empty():
		Values.issue(warnings, file, "$.partsOverride", "capture layer HP differs: " + ", ".join(hp_differs))
