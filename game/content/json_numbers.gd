extends RefCounted

const PREFIX := "\u0001binary64:"
const Rounding = preload("res://game/content/json_number_rounding.gd")
const TOKEN := r"""("(?:[^"\\]++|\\.)*+")|(-?(?:0|[1-9][0-9]*+)(?:\.[0-9]++)?(?:[eE][+-]?[0-9]++)?)"""


# 以原始數字字面校正binary64。字串token完整略過，不改文字欄位與物件鍵。
static func restore(source: String, parser: JSON) -> Dictionary:
	var tokens := RegEx.create_from_string(TOKEN).search_all(source)
	var replacements: Array = []
	var numbers: Dictionary = {}
	var pieces := PackedStringArray()
	var prefix := PREFIX
	while _contains_prefix(parser.data, prefix):
		prefix += ":"
	var offset := 0
	for token in tokens:
		var number := token.get_string(2)
		if number.is_empty():
			continue
		if not numbers.has(number):
			var corrected := Rounding.correct(number, number.to_float())
			if not corrected.ok:
				return corrected
			numbers[number] = corrected.value
		var start := token.get_start(2)
		pieces.append(source.substr(offset, start - offset))
		pieces.append(JSON.stringify(prefix + str(replacements.size())))
		replacements.append(numbers[number])
		offset = token.get_end(2)
	if replacements.is_empty():
		return {"ok": true, "value": parser.data}
	pieces.append(source.substr(offset))
	if parser.parse("".join(pieces)) != OK:
		return {"ok": false, "error": "SyntaxError: %s (line %d)" % [parser.get_error_message(), parser.get_error_line()]}
	return {"ok": true, "value": _restore(parser.data, prefix, replacements)}


static func _contains_prefix(value: Variant, prefix: String) -> bool:
	if value is String:
		return value.begins_with(prefix)
	if value is Array or value is Dictionary:
		var children: Array = value if value is Array else value.values()
		for child in children:
			if _contains_prefix(child, prefix):
				return true
	return false


static func _restore(value: Variant, prefix: String, replacements: Array) -> Variant:
	if value is String and value.begins_with(prefix):
		return replacements[value.substr(prefix.length()).to_int()]
	if value is Array:
		for i in value.size():
			value[i] = _restore(value[i], prefix, replacements)
	elif value is Dictionary:
		for key in value:
			value[key] = _restore(value[key], prefix, replacements)
	return value
