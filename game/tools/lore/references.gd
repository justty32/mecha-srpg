extends RefCounted

static func check(c: Variant, rec: Dictionary, kind: String, where: String) -> void:
	match kind:
		"faction": _faction(c, rec, where)
		"character":
			if c.value(rec, "faction") != null: c.ref(c.value(rec, "faction"), "faction", where + ".faction")
			_relations(c, rec, where, "character", "character")
			c.ref_array(c.value(rec, "events"), "event", where + ".events")
			if rec.has("kind") and not rec.kind in ["human", "soul", "other"]: c.errors.append("%s.kind: %s 不在枚舉內" % [where, c.text(rec.kind)])
		"event":
			if rec.has("occurs") and not c.same(rec.occurs, "possible"): c.errors.append("%s.occurs: %s 應為 possible" % [where, c.quoted(rec.occurs)])
			if not c.date(c.value(rec, "date")): c.errors.append("%s.date: %s 不是 YYYY／YYYY-MM／YYYY-MM-DD" % [where, c.text(c.value(rec, "date"))])
			c.ref(c.value(rec, "period"), "era", where + ".period")
			for pair: Array in [["factions", "faction"], ["characters", "character"], ["places", "place"]]: c.ref_array(c.value(rec, pair[0]), pair[1], where + "." + pair[0])
			if not c.string_array(c.value(rec, "consequences")): c.errors.append(where + ".consequences: 應為字串陣列")
		"place":
			c.ref_array(c.value(rec, "factions"), "faction", where + ".factions")
			if rec.has("world") and not rec.world in ["earth", "moon", "orbit"]: c.errors.append("%s.world: %s 不在枚舉內" % [where, c.text(rec.world)])
			if not c.value(rec, "continent") in c.CONTINENTS: c.errors.append("%s.continent: %s 不在枚舉內" % [where, c.text(c.value(rec, "continent"))])

static func _relations(c: Variant, rec: Dictionary, where: String, field: String, kind: String) -> void:
	if not rec.get("relations") is Array: c.errors.append(where + ".relations: 應為陣列"); return
	for i: int in range(rec.relations.size()):
		var rel: Variant = rec.relations[i]
		var w := "%s.relations[%s]" % [where, i]
		c.ref(c.value(rel, field), kind, w)
		if c.same(c.value(rel, field), c.value(rec, "id")): c.errors.append(w + ": 指向自己")
		if kind == "faction":
			if not c.value(rel, "stance") in ["同盟", "友好", "中立", "緊張", "敵對"]: c.errors.append("%s.stance: %s 不在枚舉內" % [w, c.text(c.value(rel, "stance"))])
			if not c.value(rel, "note") is String: c.errors.append(w + ".note: 缺")
		elif not c.value(rel, "relation") is String or not c.value(rel, "note") is String: c.errors.append(w + ": 缺 relation／note")
		c.visibility(c.value(rel, "visibility"), w)

static func _faction(c: Variant, rec: Dictionary, where: String) -> void:
	if not c.value(rec, "type") in ["大勢力", "小勢力", "獵團", "企業", "宗教", "軍事", "其他"]: c.errors.append("%s.type: %s 不在枚舉內" % [where, c.text(c.value(rec, "type"))])
	c.ref_array(c.value(rec, "leaders"), "character", where + ".leaders")
	_relations(c, rec, where, "faction", "faction")
	if rec.has("places"): c.ref_array(rec.places, "place", where + ".places")
	if rec.has("ancientMech"):
		var a: Variant = rec.ancientMech
		if not (a is Dictionary or a is Array): c.errors.append(where + ".ancientMech: 應為物件")
		else:
			for k: String in ["name", "foundDate", "doctrine"]:
				if not c.value(a, k) is String: c.errors.append(where + ".ancientMech." + k + ": 缺或非字串")
			c.ref(c.value(a, "foundAt"), "place", where + ".ancientMech.foundAt")
			if a is Dictionary and a.has("pilot") and a.pilot != null: c.ref(a.pilot, "character", where + ".ancientMech.pilot")
			if a is Dictionary and a.has("gameRef") and a.gameRef != null and not c.game_ref(a.gameRef): c.errors.append(where + ".ancientMech.gameRef 格式")
			c.visibility(c.value(a, "visibility"), where + ".ancientMech")
	if rec.has("mechSeries") and not c.string_array(rec.mechSeries): c.errors.append(where + ".mechSeries: 應為字串陣列")
	if rec.has("mercPolicy"):
		for k: String in ["generosity", "reliability"]:
			var v: Variant = c.value(rec.mercPolicy, k)
			if not (v is int or v is float) or v < 1 or v > 5: c.errors.append(where + ".mercPolicy." + k + ": 應為 1–5")
		if not c.value(rec.mercPolicy, "note") is String: c.errors.append(where + ".mercPolicy.note: 缺")
	if c.same(c.value(rec, "type"), "大勢力"):
		for heading: String in ["## 軍事組織與作戰風格", "## 對傭兵：態度與補給", "## 藍本古代機與研發路線", "## 外交"]:
			if not c.text(c.value(rec, "body")).contains(heading): c.warns.append("%s: 大勢力 body 缺小節「%s」" % [where, heading])
