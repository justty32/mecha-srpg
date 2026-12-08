extends RefCounted

static func public_files(files: Array) -> Array:
	var hidden: Dictionary = {}
	for file: Dictionary in files:
		var data: Variant = file.get("data")
		if file.pack == "lore" and data is Dictionary and data.get("visibility") == "hidden":
			if data.get("id") is String:
				hidden[data.id] = true
				hidden["lore:" + data.id] = true
	var output: Array = []
	for file: Dictionary in files:
		if file.pack != "lore":
			output.append(file)
			continue
		var value: Variant = strip(file.get("data"), hidden)
		if value != null or not gone(file.get("data"), hidden):
			output.append({"pack": file.pack, "path": file.path, "data": value})
	return output

static func gone(value: Variant, hidden: Dictionary) -> bool:
	if value is String:
		return hidden.has(value)
	if value is Dictionary:
		if value.get("visibility") == "hidden":
			return true
		for key: String in ["faction", "character", "place", "event", "era"]:
			if hidden.has(value.get(key, "")):
				return true
	return false

static func strip(value: Variant, hidden: Dictionary) -> Variant:
	if gone(value, hidden):
		return null
	if value is Array:
		var rows: Array = []
		for item: Variant in value:
			if not gone(item, hidden):
				rows.append(strip(item, hidden))
		return rows
	if not value is Dictionary:
		return value
	var output: Dictionary = {}
	var fields: Dictionary = value.get("fieldVisibility", {}) if value.get("fieldVisibility") is Dictionary else {}
	for key: String in value:
		if fields.get(key) == "hidden" or gone(value[key], hidden):
			continue
		output[key] = strip(value[key], hidden)
	if output.get("fieldVisibility") is Dictionary:
		for key: String in fields:
			if fields[key] == "hidden":
				output.fieldVisibility.erase(key)
		if output.fieldVisibility.is_empty():
			output.erase("fieldVisibility")
	if output.get("body") is String:
		var body: String = output.body
		var regex := RegEx.create_from_string(r"\[\[([^\]|]+)(?:\|([^\]]*))?\]\]|\[([^\]]*)\]\(([^)\s]+)\)")
		var matches := regex.search_all(body)
		matches.reverse()
		for hit: RegExMatch in matches:
			var raw: String = hit.get_string(1) if not hit.get_string(1).is_empty() else hit.get_string(4)
			if hidden.has(raw.strip_edges()):
				var label: String = hit.get_string(2) if not hit.get_string(1).is_empty() else hit.get_string(3)
				body = body.substr(0, hit.get_start()) + label + body.substr(hit.get_end())
		output.body = body
	return output

