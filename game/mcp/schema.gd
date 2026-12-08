extends RefCounted

static func validate(schema: Dictionary, value: Variant, path: String = "參數") -> Array:
	var errors: Array = []
	if schema.has("anyOf"):
		var accepted := false
		var details: Array = []
		for child: Dictionary in schema.anyOf:
			var found := validate(child, value, path)
			accepted = accepted or found.is_empty()
			details.append("；".join(found))
		if not accepted:
			errors.append("%s：不符合任一允許格式（%s）" % [path, "／".join(details)])
	var kind: String = schema.get("type", "")
	var numeric: bool = (value is int or value is float) and not value is bool
	var valid := true
	match kind:
		"object": valid = value is Dictionary
		"array": valid = value is Array
		"integer": valid = numeric and is_finite(float(value)) and floor(float(value)) == value and abs(float(value)) <= float(9007199254740991)
		"number": valid = numeric and is_finite(float(value))
		"string": valid = value is String
		"boolean": valid = value is bool
	if not valid:
		errors.append("%s：必須是 %s" % [path, kind])
		return errors
	if schema.has("enum") and not schema.enum.any(func(item: Variant) -> bool: return typeof(item) == typeof(value) and item == value or numeric and (item is int or item is float) and not item is bool and item == value):
		var choices: Array = []
		for item: Variant in schema.enum: choices.append(str(item))
		errors.append("%s：必須是 %s 之一" % [path, "、".join(choices)])
	if numeric:
		if schema.has("minimum") and value < schema.minimum: errors.append("%s：不得小於 %s" % [path, schema.minimum])
		if schema.has("maximum") and value > schema.maximum: errors.append("%s：不得大於 %s" % [path, schema.maximum])
	if value is Dictionary:
		for key: String in schema.get("required", []):
			if not value.has(key): errors.append("%s.%s：必填欄位" % [path, key])
		for key: String in value:
			if schema.get("properties", {}).has(key): errors.append_array(validate(schema.properties[key], value[key], path + "." + key))
			elif schema.get("additionalProperties") == false: errors.append("%s.%s：不允許的欄位" % [path, key])
	if value is Array and schema.has("items"):
		for i: int in value.size(): errors.append_array(validate(schema.items, value[i], "%s[%d]" % [path, i]))
	return errors
