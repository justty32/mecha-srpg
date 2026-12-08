extends RefCounted
const Markdown = preload("res://game/ui/wiki/markdown_ast.gd")
const Collation = preload("res://game/core/collation/collation.gd")
const Kinds = preload("res://game/ui/wiki/kinds.gd")

const LABELS := {"frame":"機體", "component":"部件", "ability":"能力", "effect":"效果", "bodyplan":"構型", "person":"人物", "soultree":"機魂天賦樹", "terrain":"地形", "map":"地圖", "scenario":"情境", "faction":"勢力", "species":"怪獸族", "monster":"怪獸", "node":"節點", "contract":"契約", "faction-ops":"勢力營運", "market":"市場", "event":"事件", "room":"艙室", "job":"工作", "research":"研究", "route":"航線", "rift":"裂隙", "service":"設施", "encounter":"遭遇", "dialogue":"對話", "character":"人物", "place":"地點", "era":"時代", "registries":"登記表", "rules":"規則常數", "model":"機型", "lineage":"機系譜系", "file":"其他資料"}
const FIELDS := {"nameEn": "英文原名", "etymology": "意涵", "cls": "機體類型", "grade": "等級", "bodyPlan": "構型", "species": "物種", "family": "族", "gradeRange": "等級範圍", "epithet": "二名／稱號", "attrs": "屬性", "baseAttrs": "基礎屬性", "baseAttrsByGrade": "各等級屬性", "pools": "資源池", "parts": "部位與層", "layers": "層", "seats": "座位", "innateAbilities": "固有能力", "costs": "成本", "produces": "產出", "target": "射程與目標", "packets": "傷害包", "effects": "效果", "growth": "成長", "will": "信念", "traits": "特質", "perks": "專長", "relations": "關係", "gameRefs": "遊戲資料", "date": "日期", "from": "起始", "to": "結束", "period": "時代", "era": "時代", "factions": "勢力", "characters": "人物", "places": "地點", "consequences": "後果", "secrets": "傳聞與公開紀錄", "tags": "標籤", "aka": "別名", "mode": "發動方式", "range": "射程", "min": "下限", "max": "上限", "amount": "數量", "hp": "耐久", "initiative": "先攻", "accuracy": "命中修正", "armor": "裝甲", "organ": "器官", "structural": "結構層", "age": "實齡", "activeYears": "開局年資", "kind": "種類", "title": "稱號", "nickname": "小名", "names": "命名表", "naming": "命名慣例", "epithets": "稱號表", "slot": "槽位", "size": "尺寸", "mass": "質量", "origin": "來源", "scope": "作用範圍", "width": "寬度", "height": "高度", "map": "地圖", "faction": "勢力", "place": "地點", "scale": "規模", "sensing": "感知", "strategy": "策略", "initial": "初始值", "regen": "恢復", "pool": "資源池", "owner": "持有者", "type": "類型", "id": "識別碼", "name": "名稱", "capKind": "上限類型", "inverted": "反向", "bands": "區間效果", "onDepleted": "耗盡效果", "founded": "成立", "hq": "總部", "leaders": "領袖", "ideology": "信條", "mechSeries": "衍型機系列", "mercPolicy": "對傭兵", "generosity": "大方度", "reliability": "守約度", "note": "備註", "ancientMech": "藍本古代機", "foundAt": "發現地", "foundDate": "發現時間", "pilot": "駕駛員", "gameRef": "遊戲資料", "doctrine": "研發特色", "born": "生", "died": "歿", "role": "身分", "mech": "座機", "region": "地區", "continent": "大洲", "world": "天體", "status2108": "2108 現況", "breakEffect": "破壞效果", "symmetry": "對稱性", "aiProfile": "AI 策略", "spawner": "繁殖", "child": "子代物種", "cadence": "間隔回合", "tether": "子代存續", "molt": "蛻變", "when": "觸發條件", "duringMoltEffects": "蛻變期間效果", "telegraph": "攻擊預兆", "territorial": "領域擴張", "spreads": "擴張效果", "requireIntact": "須保持完整的功能", "requireBroken": "須破壞的功能", "ability": "能力", "frame": "對應機體", "burden": "負擔", "beliefs": "信念", "threshold": "共鳴門檻", "deeds": "事蹟", "attr": "屬性", "op": "運算", "value": "數值", "part": "部位", "insertAt": "插入位置", "layer": "層", "ablative": "可剝落", "reduce": "減傷", "resist": "抗性", "passThrough": "穿透比例", "maker": "製造勢力", "tier": "價階", "cost": "造價", "exportPolicy": "出口政策", "requires": "前置條件", "month": "月份（開局起算，0 為首月）", "dom": "月內日", "event": "事件", "lineage": "機系譜系", "tideDelta": "漲潮日潮級增減", "setTide": "漲潮日潮級設定", "text": "說明", "periodMonths": "週期（蝕月）", "offsetDays": "相位偏移（日）", "durationDays": "持續日數", "daysPerMonth": "每蝕月日數", "monthsPerYear": "每年蝕月數", "epochMonth": "開局距元年蝕月數", "stageWindow": "潮前／退潮日數"}
const ENUMS := {"ancient":"古代機", "bio":"生物系", "mechanical":"機械系", "activated":"主動", "reaction":"反應", "hostile":"敵對", "neutral":"中立", "allied":"同盟", "ally":"同盟", "friendly":"友好", "tense":"緊張", "thermal":"熱能", "kinetic":"動能", "armor":"裝甲", "organ":"器官"}

static func kind_label(kind: String) -> String:
	return Kinds.label(kind)

static func field_label(field: String) -> String:
	return FIELDS.get(field, field)

static func badge(entry: Dictionary) -> String:
	var text := ""
	if entry.data.get("visibility") == "rumor":
		text += " · 傳聞"
	if entry.kind == "event" and entry.data.get("occurs") == "possible":
		text += " · 可能發生"
	return text

static func search(index: RefCounted, query: String, limit: int = 50) -> Array:
	var needle := query.strip_edges().to_lower()
	if needle.is_empty() or limit <= 0:
		return []
	var results: Array = []
	for entry: Dictionary in index.entries.values():
		var name: String = entry.name.to_lower()
		var candidates: Array = [[entry.name, 800 if name == needle else (700 if name.begins_with(needle) else 600), "name"]]
		for aka: String in entry.aka:
			candidates.append([aka, 500, "aka"])
		candidates.append([entry.data.nameEn if entry.data.get("nameEn") is String else "", 450, "nameEn"])
		candidates.append([entry.id, 400, "id"])
		for tag: String in entry.tags:
			candidates.append([tag, 300, "tag"])
		var body_text: String = entry.search_body if entry.has("search_body") else Markdown.plain_text(Markdown.parse(str(entry.body)))
		candidates.append_array([[entry.summary, 200, "summary"], [entry.data.etymology if entry.data.get("etymology") is String else "", 150, "etymology"], [body_text, 100, "body"]])
		for candidate: Array in candidates:
			var text: String = str(candidate[0])
			var at: int = text.to_lower().find(needle)
			if at >= 0:
				var output: Dictionary = {"key": entry.key, "name": entry.name, "category": entry.category, "score": candidate[1], "field": candidate[2], "snippet": ("…" if at > 30 else "") + text.substr(maxi(0, at - 30), mini(text.length(), at + needle.length() + 30) - maxi(0, at - 30)) + ("…" if at + needle.length() + 30 < text.length() else "")}
				if entry.pack == "lore":
					output["visibility"] = entry.data.get("visibility", "public")
					if entry.kind == "event" and entry.data.get("occurs") == "possible": output["occurs"] = "possible"
				results.append(output)
				break
	Collation.stable_sort(results, func(a: Dictionary, b: Dictionary) -> bool:
		var order: int = int(b.score) - int(a.score)
		if order == 0: order = Collation.zh_hant_compare(a.name, b.name)
		if order == 0: order = Collation.default_compare(a.key, b.key)
		return order < 0)
	return results.slice(0, limit)

static func list_entries(index: RefCounted, category: String, sort_by: String = "name", desc: bool = false, filters: Dictionary = {}) -> Array:
	var result: Array = []
	for entry: Dictionary in index.entries.values():
		if not category.is_empty() and entry.category != category:
			continue
		var include := true
		for field: String in filters:
			if not str(filters[field]).is_empty() and not filters[field] in entry.facets.get(field, []):
				include = false
		if include:
			result.append(entry)
	Collation.stable_sort(result, func(a: Dictionary, b: Dictionary) -> bool:
		var order: int = grade_rank(a) - grade_rank(b) if sort_by == "grade" else (Collation.default_compare(a.id, b.id) if sort_by == "id" else 0)
		if order == 0: order = compare_entries(a, b)
		return order > 0 if desc else order < 0)
	return result

static func compare_entries(a: Dictionary, b: Dictionary) -> int:
	var order: int = Collation.zh_hant_compare(a.name, b.name)
	return Collation.default_compare(a.key, b.key) if order == 0 else order

static func facet_values(index: RefCounted, field: String, values: Array) -> Array:
	var output: Array = values.duplicate()
	Collation.stable_sort(output, func(a: String, b: String) -> bool:
		var order: int = grade_value(a) - grade_value(b) if field == "grade" else 0
		if order == 0: order = Collation.zh_hant_compare(index.entries.get(a, {}).get("name", ENUMS.get(a, a)), index.entries.get(b, {}).get("name", ENUMS.get(b, b)))
		if order == 0: order = Collation.default_compare(a, b)
		return order < 0)
	return output

static func grade_value(value: String) -> int:
	var rank: int = ["D", "C", "B", "A", "S", "SS", "SSS"].find(value)
	return rank if rank >= 0 else 7

static func grade_rank(entry: Dictionary) -> int:
	var best := 7
	for grade: String in entry.facets.get("grade", []):
		var rank: int = ["D", "C", "B", "A", "S", "SS", "SSS"].find(grade)
		if rank >= 0:
			best = mini(best, rank)
	return best

static func date_key(date: String) -> String:
	var exact: RegExMatch = RegEx.create_from_string(r"^(-?\d{1,6})(?:-(\d{1,2}))?(?:-(\d{1,2}))?$").search(date)
	var fallback: RegExMatch = RegEx.create_from_string(r"(?<!\d)-?\d{1,4}(?!\d)").search(date) if exact == null else null
	if exact == null and fallback == null:
		return "2"
	var year: int = int(exact.get_string(1) if exact != null else fallback.get_string())
	return ("0%06d" % (999999 + year) if year < 0 else "1%06d" % year) + ("-%02d-%02d" % [int(exact.get_string(2)), int(exact.get_string(3))] if exact != null else "-00-00")

static func timeline_rows(index: RefCounted, filters: Dictionary = {}) -> Array:
	return index.timeline.filter(func(row: Dictionary) -> bool:
		for field: String in ["era", "tag", "faction"]:
			var value: String = filters.get(field, "")
			if value.is_empty():
				continue
			if field == "era":
				if row.era != value and row.get("era_key", index.resolve(row.era, "lore")) != value:
					return false
			elif field == "tag":
				if not value in row.get("tags", []):
					return false
			else:
				var found := false
				for faction: String in row.get("factions", []):
					if faction == value or index.resolve(faction, "lore") == value:
						found = true
				if not found:
					return false
		return true)

static func relations(index: RefCounted) -> Array:
	var result: Array = []
	var seen: Dictionary = {}
	var factions: Array = index.entries.values().filter(func(entry: Dictionary) -> bool: return entry.kind == "faction")
	Collation.stable_sort(factions, func(a: Dictionary, b: Dictionary) -> bool: return compare_entries(a, b) < 0)
	for entry: Dictionary in factions:
		for ref: Dictionary in entry.refs:
			if ref.field.begins_with("relations") and not ref.rel.is_empty() and index.entries.get(ref.target, {}).get("kind") == "faction":
				var token: String = JSON.stringify([entry.key, ref.target, ref.rel, entry.pack, ref.note])
				if not seen.has(token):
					seen[token] = true
					result.append({"from": entry.key, "to": ref.target, "rel": ref.rel, "note": ref.note, "source": "lore" if entry.pack == "lore" else "game"})
	return result


static func timeline_sections(index: RefCounted, filters: Dictionary = {}) -> Array:
	var groups: Dictionary = {}
	for row: Dictionary in timeline_rows(index, filters):
		var key: String = index.resolve(row.era, "lore")
		if key.is_empty():
			for entry: Dictionary in index.entries.values():
				if entry.pack == "lore" and entry.kind == "era" and entry.name == row.era:
					key = entry.key
		var token: String = key if not key.is_empty() else row.era
		var entry: Dictionary = index.entries.get(key, {})
		if not groups.has(token):
			groups[token] = {"key": key, "label": entry.get("name", row.era), "items": [], "sort": "0" + date_key(str(entry.get("data", {}).get("from", ""))) if not entry.is_empty() else "1"}
		groups[token].items.append(row)
	var sections: Array = groups.values()
	Collation.stable_sort(sections, func(a: Dictionary, b: Dictionary) -> bool: return Collation.default_compare(a.sort, b.sort) < 0)
	return sections
