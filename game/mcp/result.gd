extends RefCounted
const Json = preload("res://game/core/js_json.gd")

static func success(summary: String, data: Dictionary) -> Dictionary:
	var encoded := Json.stringify(data)
	if not encoded.ok: return failure(encoded.error)
	return {"content": [{"type": "text", "text": summary}, {"type": "text", "text": encoded.value}], "structuredContent": data}

static func failure(message: String, data: Variant = null) -> Dictionary:
	var output: Dictionary = {"content": [{"type": "text", "text": message}], "isError": true}
	if data is Dictionary:
		var encoded := Json.stringify(data)
		if encoded.ok:
			output.content.append({"type": "text", "text": encoded.value})
			output["structuredContent"] = data
	return output
