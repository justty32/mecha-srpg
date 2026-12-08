extends RefCounted

const Files = preload("res://game/platform/content_files.gd")
const Result = preload("res://game/core/result.gd")
const Values = preload("res://game/content/value.gd")
const NumExpr = preload("res://game/core/numexpr.gd")
const NumberText = preload("res://game/core/number_text.gd")
const Grades := ["D", "C", "B", "A", "S"]
const DEFAULT_SOURCE := "wf/workflows/content/numeric-bands.json"


static func read_bands(source: String = DEFAULT_SOURCE) -> Dictionary:
	var loaded := Files.read_json(source)
	if not Result.is_ok(loaded):
		return loaded
	if not loaded.value is Dictionary or not loaded.value.get("rows") is Array:
		return Result.failure(source + " 必須包含 rows 陣列")
	var result: Dictionary = {"source": source, "unchecked": [], "limits": {}}
	for index in range(loaded.value.rows.size()):
		var raw: Variant = loaded.value.rows[index]
		if not raw is Dictionary:
			result.unchecked.append("第 %d 列：格式無法解析" % index)
			continue
		var category: String = str(raw.get("類別", ""))
		var metric: String = str(raw.get("指標", ""))
		var label := "第 %d 列 %s %s" % [index, category, metric]
		var key := _band_key(category, metric)
		if key.is_empty():
			result.unchecked.append(label + "：未對應本次六項量測")
			continue
		var limits: Dictionary = {}
		var prose: String = str(raw.get("建議區間與硬上限", ""))
		for grade in Grades:
			var cell: String = str(raw.get(grade, ""))
			if key == "armorPen":
				var cells := cell.split("／")
				cell = cells[1] if cells.size() > 1 else ""
			var parsed: Variant = _parse_band(key, cell)
			if parsed == null:
				result.unchecked.append("%s %s：無法解析 %s" % [label, grade, cell])
				continue
			var limit: Dictionary = {"range": parsed}
			var hard := _hard_limit(key, grade, prose)
			if hard != null:
				limit["hardMax"] = NumberText.decimal(hard.get_string(1))
			if key == "damage":
				var area := RegEx.create_from_string(r"範圍每目標\s*(\d+(?:\.\d+)?)").search(prose)
				if area != null:
					limit["areaMax"] = NumberText.decimal(area.get_string(1))
			limits[grade] = limit
		result.limits[key] = limits
		if key == "armorPen":
			result.unchecked.append(label + "：只檢查 armorPen，accuracy／crit 未檢查")
		if key == "range":
			result.unchecked.append(label + "：只檢查 rangeMax 聯集，min／次數／地圖大小條件未檢查")
	for key in ["frameHp", "monsterHp", "ap", "damage", "range", "armorPen"]:
		if not result.limits.has(key):
			result.unchecked.append(key + "：缺少可辨識的來源列")
	return Result.success(result)


static func _band_key(category: String, metric: String) -> String:
	if category == "衍型機" and metric == "總層 HP":
		return "frameHp"
	if category == "怪獸" and metric.begins_with("總層 HP"):
		return "monsterHp"
	if category == "能力":
		var prefixes := {"AP 成本": "ap", "單發傷害": "damage", "射程": "range"}
		for prefix in prefixes:
			if metric.begins_with(prefix):
				return prefixes[prefix]
		if metric.contains("armorPen"):
			return "armorPen"
	return ""


static func _parse_band(key: String, cell: String) -> Variant:
	if key != "range":
		return _range(cell)
	var ranges: Array = []
	var suffix := RegEx.create_from_string(r"\s*(近戰|狙擊)$")
	for item in cell.split("／"):
		var parsed: Variant = _range(suffix.sub(item, ""))
		if parsed == null:
			return null
		ranges.append(parsed)
	return [ranges.map(func(item: Array) -> float: return item[0]).min(),
		ranges.map(func(item: Array) -> float: return item[1]).max()]


static func _range(source: String) -> Variant:
	var pattern := RegEx.create_from_string(r"^([+-]?\d+(?:\.\d+)?)(?:\s*[–—-]\s*([+-]?\d+(?:\.\d+)?))?$")
	var matched := pattern.search(source.strip_edges())
	if matched == null:
		return null
	var minimum := NumberText.decimal(matched.get_string(1))
	var maximum := NumberText.decimal(matched.get_string(2)) if matched.get_start(2) >= 0 else minimum
	return [minimum, maximum] if minimum <= maximum else null


static func _hard_limit(key: String, grade: String, prose: String) -> RegExMatch:
	var number := r"(\d+(?:\.\d+)?)"
	if key == "damage":
		return RegEx.create_from_string(r"單體硬上限\s*" + number).search(prose)
	if key == "armorPen":
		return RegEx.create_from_string(r"armorPen[^；]*硬上限\s*" + number).search(prose)
	var matched := RegEx.create_from_string(r"(?:^|[；，])\s*" + grade + r" 硬上限\s*" + number).search(prose)
	return matched if matched != null else RegEx.create_from_string(r"^硬上限\s*" + number).search(prose)


static func scan(db: Variant, unit: Dictionary, abilities: Array, warnings: Array, bands: Dictionary) -> Dictionary:
	var grade: String = unit.grade
	if grade not in Grades:
		return Result.failure("沒有 %s 級基準（僅支援 D／C／B／A／S）" % grade)
	var body: Dictionary = db.require_def("bodyplan", unit.body)
	if not Result.is_ok(body):
		return body
	var hp := 0.0
	for part in body.value.parts:
		var layers: Array = part.layers
		for override in unit.get("partsOverride", []):
			if override.id == part.id:
				layers = override.get("layers", layers)
				break
		for layer in layers:
			hp += layer.hp
	for id in unit.get("loadout", {}).values():
		var component: Dictionary = db.require_def("component", id)
		if not Result.is_ok(component):
			return component
		for addition in component.value.get("layersAdd", []):
			hp += addition.layer.hp
	var findings: Array = []
	if unit.kind == "monster":
		_check(findings, bands, unit.id, grade, "怪獸總層 HP", hp, "monsterHp", false)
	else:
		_check(findings, bands, unit.id, grade, "衍型機總層 HP", hp, "frameHp", false)
	var eval_ctx: Dictionary = {"ref": func(path: String) -> Variant:
		return Grades.find(grade) if path == "self.grade" else Result.failure("動態數值 " + path)}
	for id in abilities:
		var loaded: Dictionary = db.require_def("ability", id)
		if not Result.is_ok(loaded):
			return loaded
		var ability: Dictionary = loaded.value
		var ap: Array = []
		for cost in ability.costs:
			if cost.pool == "ap":
				ap.append(cost.amount)
		var checks: Array = [["AP 成本", ap, "ap"], ["射程", [ability.target.range.max], "range"]]
		if not ability.packets.is_empty():
			checks.append(["單發傷害", ability.packets.map(func(packet: Dictionary) -> Variant: return packet.amount), "damage"])
			checks.append(["armorPen", ability.packets.map(func(packet: Dictionary) -> Variant: return packet.get("armorPen", 0)), "armorPen"])
		for item in checks:
			var values: Array = []
			var error := ""
			for expression in item[1]:
				var evaluated := NumExpr.eval_num(expression, eval_ctx)
				if not Result.is_ok(evaluated):
					error = evaluated.error
					break
				values.append(evaluated.value)
			if not error.is_empty():
				warnings.append("%s %s 未量測：Error: %s" % [id, item[0], error])
				continue
			var value: float = values.max() if item[2] == "armorPen" else values.reduce(func(sum: float, next: float) -> float: return sum + next, 0.0)
			_check(findings, bands, id, grade, item[0], value, item[2],
				item[2] == "damage" and ability.target.kind in ["ball", "line", "cone"])
	return Result.success(findings)


static func _check(findings: Array, bands: Dictionary, owner: String, grade: String, field: String, value: float, key: String, area: bool) -> void:
	var limit: Dictionary = bands.limits.get(key, {}).get(grade, {})
	if limit.is_empty():
		return
	var minimum: float = limit.range[0]
	var maximum: float = limit.range[1]
	if value < minimum or value > maximum:
		var detail := "< %s 級下限 %s" % [grade, Values.number_text(minimum)] if value < minimum else "> %s 級上限 %s" % [grade, Values.number_text(maximum)]
		findings.append({"id": owner, "grade": grade, "field": field, "value": value, "min": minimum, "max": maximum,
			"message": "%s %s %s" % [field, Values.number_text(value), detail]})
	var hard: Variant = limit.get("areaMax", limit.get("hardMax")) if area else limit.get("hardMax")
	if hard != null and value > hard:
		findings.append({"id": owner, "grade": grade, "field": field + " 硬上限", "value": value, "min": 0, "max": hard,
			"message": "%s %s > %s 級%s硬上限 %s" % [field, Values.number_text(value), grade, "範圍每目標" if area else "", Values.number_text(hard)]})
