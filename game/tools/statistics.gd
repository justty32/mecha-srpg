extends RefCounted

static func number(value: Variant) -> bool:
	return (value is int or value is float) and not value is bool and is_finite(float(value))

static func round_one(value: float) -> float: return floor(value * 10 + 0.5) / 10

static func stat(values: Array) -> Dictionary:
	var sorted: Array = values.filter(number)
	sorted.sort()
	var count: int = sorted.size()
	if count == 0: return {"n": 0, "min": null, "p10": null, "median": null, "p90": null, "max": null}
	var percentile: Callable = func(q: float) -> float: return round_one(sorted[clampi(int(ceil(q * count)) - 1, 0, count - 1)])
	return {"n": count, "min": round_one(sorted[0]), "p10": percentile.call(0.1), "median": percentile.call(0.5), "p90": percentile.call(0.9), "max": round_one(sorted[-1])}

static func add(groups: Dictionary, key: String, record: Dictionary) -> void:
	if not groups.has(key): groups[key] = {"n": 0, "f": {}}
	groups[key]["n"] += 1
	for field: String in record:
		if not number(record[field]): continue
		if not groups[key].f.has(field): groups[key].f[field] = []
		groups[key].f[field].append(record[field])

static func finish(groups: Dictionary) -> Dictionary:
	var output: Dictionary = {}
	var keys: Array = groups.keys()
	keys.sort()
	for key: String in keys:
		output[key] = {"n": groups[key].n}
		for field: String in groups[key].f: output[key][field] = stat(groups[key].f[field])
	return output

static func count(groups: Dictionary, key: Variant) -> void:
	var text: String = "undefined" if key == null else "true" if is_same(key, true) else "false" if is_same(key, false) else str(key)
	groups[text] = groups.get(text, 0) + 1

static func sum_numbers(values: Array) -> float:
	var total: float = 0
	for value: Variant in values:
		if number(value): total += value
	return total

static func pool(pools: Array, id: String) -> Dictionary:
	for value: Dictionary in pools:
		if value.id == id: return value
	return {}

static func plan_info(plan: Dictionary) -> Dictionary:
	var result := {"totalHp": 0, "partCount": 0, "layerCount": 0, "structuralHp": 0, "armorHp": 0, "coreParts": 0}
	var resist := {"kinetic": [], "pierce": [], "thermal": [], "acid": [], "energy": []}
	for part: Dictionary in plan.get("parts", []):
		result["partCount"] += 1
		if "core" in part.get("functions", []): result["coreParts"] += 1
		for layer: Dictionary in part.get("layers", []):
			var hp: float = layer.hp if number(layer.get("hp")) else 0
			result["totalHp"] += hp
			result["layerCount"] += 1
			if layer.get("structural") == true: result["structuralHp"] += hp
			if layer.type in ["armor", "shield", "chitin"]: result["armorHp"] += hp
			for key: String in resist: resist[key].append(layer.get("resist", {}).get(key, 0))
	for key: String in resist: result["resist" + key.capitalize() + "Avg"] = sum_numbers(resist[key]) / resist[key].size() if not resist[key].is_empty() else 0
	return result
