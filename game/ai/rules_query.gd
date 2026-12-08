extends RefCounted
## RulesQuery 方法由 adapter 或測試替身實作；查詢失敗與規則拒絕分開。

const Collation = preload("res://game/core/collation/collation.gd")


static func uses_native_adapter(q: Variant) -> bool:
	if not q is Object:
		return false
	var script: Variant = q.get_script()
	return script != null and script.resource_path == "res://game/ai/adapters/rules_adapter.gd"


static func failed(value: Variant) -> bool:
	return value is Dictionary and value.get("ok") == false and value.has("error")


static func keys(data: Dictionary) -> Array:
	var result := data.keys()
	result.sort_custom(utf16_less)
	return result


static func utf16_less(a: String, b: String) -> bool:
	var aa := a.to_utf16_buffer()
	var bb := b.to_utf16_buffer()
	for i: int in range(0, mini(aa.size(), bb.size()), 2):
		var x := aa.decode_u16(i)
		var y := bb.decode_u16(i)
		if x != y:
			return x < y
	return aa.size() < bb.size()


static func locale_less(a: String, b: String) -> bool:
	return Collation.default_compare(a, b) < 0


static func stable_sort(items: Array, less: Callable) -> void:
	Collation.stable_sort(items, less)


static func cell_from_key(key: String) -> Dictionary:
	var parts := key.split(",")
	return {"x": int(parts[0]), "y": int(parts[1])}


static func unit(state: Dictionary, id: Variant) -> Dictionary:
	return state.units.get(id, {})


static func person(state: Dictionary, id: Variant) -> Dictionary:
	return state.persons.get(id, {})


static func runtime(state: Dictionary) -> Dictionary:
	return state.get("rt", {})


static func status(state: Dictionary, id: String) -> Variant:
	return runtime(state).get("unitStatus", {}).get(id)


static func mobile_candidates(q: Variant, view: Dictionary, actor: String, allow: Callable = Callable()) -> Variant:
	var reachable: Variant = q.reachable(view, actor)
	if failed(reachable):
		return reachable
	var result: Array = []
	for key: String in keys(reachable):
		var cell := cell_from_key(key)
		if allow.is_valid() and not allow.call(cell):
			continue
		var path: Variant = q.path_to(view, actor, cell)
		if failed(path):
			return path
		if path != null:
			result.append({"cmd": {"kind": "move", "actor": actor, "path": path}})
	return result
