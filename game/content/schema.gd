extends RefCounted

const Values = preload("res://game/content/value.gd")
const Canonical = preload("res://game/core/canonical_json.gd")


static func _equal(a: Variant, b: Variant) -> bool:
	if Values.number(a) and Values.number(b):
		return a == b
	if typeof(a) != typeof(b):
		return false
	if a is Array:
		if a.size() != b.size():
			return false
		for i in a.size():
			if not _equal(a[i], b[i]):
				return false
		return true
	if a is Dictionary:
		if a.size() != b.size():
			return false
		for key in a:
			if not b.has(key) or not _equal(a[key], b[key]):
				return false
		return true
	return a == b


static func _matches(type: String, value: Variant) -> bool:
	match type:
		"null": return value == null
		"array": return value is Array
		"object": return value is Dictionary
		"integer": return value is int or (value is float and is_finite(value) and floor(value) == value)
		"number": return Values.number(value) and is_finite(value)
		"string": return value is String
		"boolean": return value is bool
	return false


static func _issue(errors: Array, path: String, message: String) -> void:
	errors.append({"path": path, "message": message})


static func _expected(errors: Array, path: String, prefix: String, value: Variant) -> void:
	var encoded := Canonical.canonical_json(value)
	_issue(errors, path, prefix + encoded.value if encoded.ok else encoded.error)


static func _validate(defs: Dictionary, rule: Dictionary, value: Variant, path: String) -> Array:
	var errors: Array = []
	var reference: String = rule.get("$ref", "")
	if not reference.is_empty():
		var name := reference.substr(8) if reference.begins_with("#/$defs/") else ""
		if defs.has(name):
			errors.append_array(_validate(defs, defs[name], value, path))
		else:
			_issue(errors, path, "unknown schema reference " + reference)
	if rule.has("type"):
		var types: Array = rule.type if rule.type is Array else [rule.type]
		if not types.any(func(type: String) -> bool: return _matches(type, value)):
			_issue(errors, path, "expected type " + " | ".join(types))
			return errors
	if rule.has("const") and not _equal(value, rule["const"]):
		_expected(errors, path, "expected constant ", rule["const"])
	if rule.has("enum") and not rule["enum"].any(func(candidate: Variant) -> bool: return _equal(value, candidate)):
		_expected(errors, path, "expected one of ", rule["enum"])
	for keyword in ["oneOf", "anyOf"]:
		if rule.has(keyword):
			_validate_choices(defs, keyword, rule[keyword], value, path, errors)
	if Values.number(value):
		if rule.has("minimum") and value < rule.minimum:
			_issue(errors, path, "must be >= " + Values.number_text(rule.minimum))
		if rule.has("maximum") and value > rule.maximum:
			_issue(errors, path, "must be <= " + Values.number_text(rule.maximum))
	if value is Array:
		if rule.has("minItems") and value.size() < rule.minItems:
			_issue(errors, path, "requires at least %d items" % rule.minItems)
		if rule.has("maxItems") and value.size() > rule.maxItems:
			_issue(errors, path, "allows at most %d items" % rule.maxItems)
		if rule.has("items"):
			for i in value.size():
				errors.append_array(_validate(defs, rule.items, value[i], "%s[%d]" % [path, i]))
	elif value is Dictionary:
		_validate_object(defs, rule, value, path, errors)
	return errors


static func _validate_choices(defs: Dictionary, keyword: String, choices: Array, value: Variant, path: String, errors: Array) -> void:
	var count := 0
	var closest: Variant = null
	for choice in choices:
		var result := _validate(defs, choice, value, path)
		if result.is_empty():
			count += 1
		if closest == null or result.size() < closest.size():
			closest = result
	var one: bool = keyword == "oneOf"
	if count == 0 or (one and count != 1):
		_issue(errors, path, "%s: expected %s matching alternative" % [keyword, "exactly one" if one else "at least one"])
		if count == 0 and closest != null:
			errors.append_array(closest)


static func _validate_object(defs: Dictionary, rule: Dictionary, value: Dictionary, path: String, errors: Array) -> void:
	var properties: Dictionary = rule.get("properties", {})
	var extra: Variant = rule.get("additionalProperties")
	for key in rule.get("required", []):
		if not value.has(key):
			_issue(errors, path + "." + key, "required property missing")
	for key in Values.keys(value):
		var at := "%s.%s" % [path, key]
		if properties.has(key):
			errors.append_array(_validate(defs, properties[key], value[key], at))
		elif extra is bool and not extra:
			_issue(errors, at, "additional property not allowed")
		elif extra is Dictionary:
			errors.append_array(_validate(defs, extra, value[key], at))


static func validate_against(name: String, value: Variant, schema_defs: Dictionary) -> Array:
	var errors := _validate(schema_defs, {"$ref": "#/$defs/" + name}, value, "$")
	if value is Dictionary:
		if name == "ability":
			_check_spread(value.get("partPattern"), errors)
		if name == "bodyplan" and value.get("parts") is Array:
			_check_adjacency(value.get("partAdjacency"), value.parts, errors)
	return errors


static func _check_spread(pattern: Variant, errors: Array) -> void:
	if not pattern is Dictionary or pattern.get("kind") != "spread" or not pattern.get("fractions") is Array:
		return
	var fractions: Array = pattern.fractions
	if not fractions.all(func(item: Variant) -> bool: return _matches("number", item)):
		return
	if not fractions.is_empty() and fractions[0] <= 0:
		_issue(errors, "$.partPattern.fractions[0]", "primary fraction must be positive")
	var total: float = 0.0
	for fraction in fractions:
		total += fraction
	if total > 1.0:
		_issue(errors, "$.partPattern.fractions", "total fractions must not exceed 1")


static func _check_adjacency(adjacency: Variant, parts: Array, errors: Array) -> void:
	if not (adjacency is Dictionary or adjacency is Array):
		return
	var ids: Array = []
	for part in parts:
		if part is Dictionary:
			ids.append(part.get("id"))
	var keys: Array = Values.keys(adjacency) if adjacency is Dictionary else range(adjacency.size())
	for key in keys:
		var from := str(key)
		var at := "$.partAdjacency." + from
		if not ids.has(from):
			_issue(errors, at, "unknown part")
		var neighbors: Variant = adjacency[key]
		if neighbors is Array:
			for i in neighbors.size():
				var self_edge: bool = neighbors[i] is String and neighbors[i] == from
				if self_edge or not ids.has(neighbors[i]):
					_issue(errors, "%s[%d]" % [at, i], "self edge is not allowed" if self_edge else "unknown part")
