extends RefCounted

static func check(c: Variant, timeline: Variant) -> int:
	if timeline == null: return 0
	if not c.same(c.value(timeline, "contract"), "lore-timeline/1"): c.errors.append("timeline.json: contract 應為 lore-timeline/1")
	if not timeline.get("entries") is Array: c.errors.append("timeline.json: entries 應為陣列"); return 0
	var previous := -INF
	var covered: Array = []
	for i: int in range(timeline.entries.size()):
		var entry: Variant = timeline.entries[i]
		var w := "timeline.json.entries[%s]" % i
		for key: String in ["date", "title", "summary", "era", "factions", "tags"]:
			if not entry is Dictionary or not entry.has(key): c.errors.append(w + ": 缺 " + key)
		if entry is Dictionary and entry.get("event") != null: covered.append(entry.event)
		if not c.date(c.value(entry, "date")): c.errors.append("%s.date: %s 格式錯" % [w, c.text(c.value(entry, "date"))]); continue
		if not entry.date is String: c.errors.append(w + ".date: 應為字串"); continue
		var date_text: String = c.text(entry.date)
		var negative := date_text.begins_with("-")
		var parts := date_text.trim_prefix("-").split("-")
		var key := int(parts[0]) * (-1 if negative else 1) * 10000 + (int(parts[1]) * 100 if parts.size() > 1 else 0) + (int(parts[2]) if parts.size() > 2 else 0)
		if key < previous: c.errors.append("%s: 日期 %s 未排序" % [w, date_text])
		previous = key
		c.ref(c.value(entry, "era"), "era", w + ".era")
		if entry.has("event") and entry.event != null: c.ref(entry.event, "event", w + ".event")
		if entry.has("factions"): c.ref_array(entry.factions, "faction", w + ".factions")
		if entry.has("tags") and not c.string_array(entry.tags): c.errors.append(w + ".tags: 應為字串陣列")
		c.visibility(c.value(entry, "visibility"), w)
		if key > 21089999 and not "rumor" in entry.get("tags", []): c.errors.append(w + ": 2108 之後的條目須帶 tag rumor")
	for doc: Dictionary in c.docs:
		if doc.kind == "event" and not c.same(c.value(doc.rec, "occurs"), "possible") and not covered.any(func(id: Variant) -> bool: return c.same(id, c.value(doc.rec, "id"))): c.warns.append(doc.file + ": 未出現在 timeline")
	return timeline.entries.size()
