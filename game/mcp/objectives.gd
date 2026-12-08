extends RefCounted
const Json = preload("res://game/core/js_json.gd")

static func build(view: Variant) -> Array:
	var s: Dictionary = view.session.state
	var q: Variant = view.session.rules_query
	var objectives: Array = s.rt.objectives.duplicate(true)
	if objectives.is_empty():
		for slot: String in s.factions:
			if slot != "berserk": objectives.append({"kind": "eliminate", "for": slot, "onComplete": "win", "params": {}})
	var result: Array = []
	for objective: Dictionary in objectives:
		var p: Dictionary = objective.params
		var ids: Array = p.get("units", []).filter(func(id: Variant) -> bool: return id is String)
		if p.get("unit") is String and p.unit not in ids: ids.append(p.unit)
		var targets: Array = []
		var names: Array = []
		for id: String in ids:
			var visible: bool = s.units.has(id) and view.known(id)
			var old: Dictionary = view.seen.get(id, {})
			var last: Variant = s.knowledge.get(view.player_slot, {}).get("lastSeen", {}).get(id, {"cell": old.pos, "round": old.seenRound} if not old.is_empty() else null)
			var pos: Variant = s.units[id].pos.duplicate() if visible else last.cell.duplicate() if last != null else null
			var target := {"id": id, "name": view.name_of(id), "pos": pos, "stale": not visible, "seenRound": s.round if visible else last.round if last != null else null}
			targets.append(target)
			names.append("%s〔%s〕%s" % [target.name, id, " (%s,%s)" % [pos.x, pos.y] if visible else "（最後所見 (%s,%s)、第 %s 輪）" % [pos.x, pos.y, target.seenRound] if pos != null else "（位置未知）"])
		var progress: Dictionary = {}
		var text := ""
		match objective.kind:
			"killTarget":
				var remaining: int = ids.filter(func(id: String) -> bool: return s.rt.unitStatus.get(id) != "dead").size()
				progress = {"targets": targets, "remaining": remaining, "total": ids.size()}
				text = "擊殺 %s（剩 %s／%s）" % ["、".join(names), remaining, ids.size()]
			"hold":
				var zone: Array = p.get("zone", [])
				var encoded := Json.stringify(objective)
				var count: Variant = s.rt.get("holdProgress", {}).get(encoded.value if encoded.ok else "", {}).get("count", 0)
				progress = {"current": count, "required": p.rounds, "zone": zone}
				var area := "存活單位"
				if not zone.is_empty():
					var xs: Array = zone.map(func(c: Dictionary) -> Variant: return c.x)
					var ys: Array = zone.map(func(c: Dictionary) -> Variant: return c.y)
					area = "區域 x%s–%s,y%s–%s（%s 格）" % [xs.min(), xs.max(), ys.min(), ys.max(), zone.size()]
				text = "守住%s連續 %s 輪（目前 %s／%s；%s）" % [area, p.rounds, count, p.rounds, "區內有敵方或無本方單位則歸零" if not zone.is_empty() else "無本方存活單位則歸零"]
			"escort", "reachExit":
				var exits: Variant = view.checked(q.exits_for(s, objective["for"]))
				if not view.error.is_empty(): return []
				var arrived: int = 0
				for id: String in ids:
					if s.rt.unitStatus.get(id) == "retreated": arrived += 1; continue
					if not s.units.has(id): continue
					var active: Variant = view.checked(q.is_active(s, id))
					if not view.error.is_empty(): return []
					if not active: continue
					if exits.any(func(c: Dictionary) -> bool: return q.distance(c, s.units[id].pos) == 0): arrived += 1
				progress = {"targets": targets, "arrived": arrived, "total": ids.size(), "exits": exits.duplicate(true)}
				text = "%s %s 到出口（已到 %s／%s；出口 %s 格：%s）" % ["護送" if objective.kind == "escort" else "引導", "、".join(names), arrived, ids.size(), exits.size(), "、".join(exits.map(func(c: Dictionary) -> String: return "(%s,%s)" % [c.x, c.y]))]
			"survive":
				var required: Variant = p.get("rounds", s.rt.get("maxRounds"))
				var remaining: float = maxf(0, float(required if required != null else s.round) - s.round)
				progress = {"current": s.round, "required": required, "remaining": remaining}
				text = "撐過第 %s 輪（剩 %s 輪）" % [required, remaining]
			"capture":
				progress = {"targets": targets, "captured": ids.filter(func(id: String) -> bool: return s.rt.unitStatus.get(id) == "captured" and s.units.get(id, {}).get("owner") == objective["for"]).size()}
				text = "俘虜 " + "、".join(names)
			"eliminate":
				var slots: Array = []
				if p.get("slots") is Array: slots = p.slots.filter(func(slot: Variant) -> bool: return slot is String)
				else:
					for slot: String in s.factions:
						if slot == "berserk": continue
						var hostile: Variant = view.checked(q.hostile_slots(s, objective["for"], slot))
						if not view.error.is_empty(): return []
						if hostile: slots.append(slot)
				progress = {"slots": slots}
				text = "殲滅" + "與".join(slots.map(func(slot: String) -> String: return "我方" if slot == view.player_slot else "%s〔%s〕" % [view.slot_name(slot), slot]))
		var side: String = "我方" if objective["for"] == view.player_slot else "盟軍〔%s〕" % objective["for"] if view.friendly(objective["for"]) else "敵方〔%s〕" % objective["for"]
		result.append({"kind": objective.kind, "for": objective["for"], "onComplete": objective.onComplete, "text": side + {"win":"勝","lose":"敗","continue":"階段目標"}.get(objective.onComplete, objective.onComplete) + "：" + text, "progress": progress})
	return result
