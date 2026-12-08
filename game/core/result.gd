extends RefCounted
## Explicit boundary results replace TypeScript exceptions.

static func success(value: Variant) -> Dictionary:
	return {"ok": true, "value": value}

static func failure(message: String, errors: Array = []) -> Dictionary:
	errors.append(message)
	return {"ok": false, "error": message}

static func is_ok(result: Variant) -> bool:
	return result is Dictionary and result.get("ok") == true and result.has("value")
