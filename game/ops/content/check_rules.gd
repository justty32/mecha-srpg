extends RefCounted
const Ctx = preload("res://game/ops/content/check_context.gd")
const GRADES := ["D", "C", "B", "A", "S", "SS", "SSS"]

static func _live_faction(c: RefCounted, id: String) -> bool:
	for f in c.world.all("faction-ops"):
		var d: Variant = c.db.get_def("faction", f.faction)
		if (f.id == id or f.faction == id) and not f.get("lifecycle", {}).get("absorbedBy") and (d == null or "kaiju" not in d.tags): return true
	return false

static func _visit(c: RefCounted, id: String, visiting: Dictionary, visited: Dictionary) -> void:
	if visiting.has(id): c.errors.append("%s.requires: cycle" % id); return
	if visited.has(id): return
	visiting[id] = true; var model: Variant = c.world.get_def("model", id)
	for dep in model.get("requires", []) if model != null else []: _visit(c, dep, visiting, visited)
	visiting.erase(id); visited[id] = true

static func run(c: RefCounted) -> void:
	for lane in c.world.all("lane"):
		c.ref_check(lane.get("a"), "%s.a" % lane.id, "place"); c.ref_check(lane.get("b"), "%s.b" % lane.id, "place")
		if not Ctx.integer(lane.get("days")) or lane.days <= 0: c.errors.append("%s.days: must be positive integer" % lane.id)
	for encounter in c.world.all("encounter"):
		if encounter.has("faction"): c.ref_check(encounter.faction, "%s.faction" % encounter.id, "faction")
		for i in encounter.get("units", []).size():
			var unit: Dictionary = encounter.units[i]; var at: String = "%s.units[%s]" % [encounter.id, i]
			c.ref_check(unit.get("frame"), at + ".frame", "frame")
			if unit.has("core") and not unit.core is bool: c.errors.append(at + ".core: must be boolean")
			if unit.has("crew") and unit.crew not in ["ai", "remote"]: c.errors.append(at + ".crew: must be ai or remote")
			for pilot in unit.get("pilots", []): c.ref_check(pilot, at + ".pilots", "person")
			var frame: Variant = c.db.get_def("frame", unit.get("frame", "")); var body: Variant = c.db.get_def("bodyplan", frame.bodyPlan) if frame != null else null
			for slot_id in unit.get("components", {}):
				var id: String = unit.components[slot_id]; c.ref_check(id, at + ".components." + slot_id, "component")
				var slot: Variant = null; var component: Variant = c.db.get_def("component", id)
				if body != null:
					for p in body.parts:
						for sl in p.slots:
							if sl.id == slot_id: slot = sl; break
				if body != null and slot == null: c.errors.append(at + ".components." + slot_id + ": unknown slot")
				elif slot != null and component != null and slot.type != component.slot: c.errors.append(at + ".components." + slot_id + ": incompatible slot type")
	for contract in c.world.all("contract"):
		for id in contract.get("encounter", []): c.ref_check(id, "%s.encounter" % contract.id, "encounter")
		if not c.world.all("faction-ops").any(func(f: Dictionary) -> bool: return f.scale in contract.get("issuerKinds", [])): c.errors.append("%s.issuerKinds: no matching faction" % contract.id)
	for event in c.world.all("event"):
		if event.get("next"): c.ref_check(event.next, "%s.next" % event.id, "event")
		for choice in event.get("choices", []):
			if choice.get("next"): c.ref_check(choice.next, "%s.choices.next" % event.id, "event")
	for ship in c.world.all("ship"):
		for room in ship.get("rooms", []): c.ref_check(room if "/" in room else "room/%s" % room, "%s.rooms" % ship.id, "room")
	for cal in c.world.all("calendar"):
		if not Ctx.integer(cal.get("daysPerMonth"), true) or cal.daysPerMonth < 1: c.errors.append("%s: invalid calendar period" % cal.id)
		if (cal.get("spring", []) + cal.get("neap", [])).any(func(n: Variant) -> bool: return not Ctx.integer(n) or n < 1 or n > cal.daysPerMonth): c.errors.append("%s: invalid phase day" % cal.id)
		for key in ["monthsPerYear", "epochMonth", "stageWindow"]:
			if cal.has(key) and (not Ctx.integer(cal[key], true) or cal[key] < (1 if key == "monthsPerYear" else 0)): c.errors.append("%s.%s: invalid" % [cal.id, key])
		if cal.has("special"): c.errors.append("%s.special: obsolete, use world/omens/" % cal.id)
	c.errors.append_array(load("res://game/ops/content/check_omens.gd").omen_errors(c.world))
	var rules: Variant = c.world.get_def("action", "action/ops-world")
	for id in rules.get("rules", {}).get("repGate", {}).get("overrides", {}) if rules != null else {}:
		c.ref_check(id, "action/ops-world.rules.repGate.overrides", "model")
		var value: Variant = rules.rules.repGate.overrides[id]
		if not (value is int or value is float) or not is_finite(float(value)) or value < -100 or value > 100: c.errors.append("action/ops-world.rules.repGate.overrides.%s: must be number in -100..100" % id)
	for f in c.world.all("faction-ops"):
		if f.has("presence") and not f.presence is Array: c.errors.append("%s.presence: expected array" % f.id)
		else:
			for id in f.get("presence", []): c.ref_check(id, "%s.presence" % f.id, "place")
	for model in c.world.all("model"):
		c.ref_check(model.get("frame"), "%s.frame" % model.id, "frame")
		var frame: Variant = c.db.get_def("frame", model.get("frame", ""))
		if frame == null or frame.get("cls") != "mechanical": c.errors.append("%s.frame: must be mechanical" % model.id)
		c.ref_check(model.get("lineage"), "%s.lineage" % model.id, "lineage")
		for id in model.get("requires", []): c.ref_check(id, "%s.requires" % model.id, "model")
	var visiting: Dictionary = {}; var visited: Dictionary = {}
	for model in c.world.all("model"): _visit(c, model.id, visiting, visited)
	for lineage in c.world.all("lineage"):
		if lineage.source == "generic": continue
		c.ref_check(lineage.source, "%s.source" % lineage.id, "frame")
		var frame: Variant = c.db.get_def("frame", lineage.source)
		if frame == null or frame.get("cls") != "ancient": c.errors.append("%s.source: must be ancient" % lineage.id)
		if not lineage.get("holder") or not _live_faction(c, lineage.holder): c.errors.append("%s.holder: must be live faction" % lineage.id)
	if not c.world.all("operation").is_empty(): _opening(c)
	for cfg in c.world.all("forces"):
		for shell in cfg.get("shells", []):
			c.ref_check(shell.get("frame"), "%s.frame" % shell.id, "frame")
			var frame: Variant = c.db.get_def("frame", shell.get("frame", ""))
			if frame == null or frame.get("cls") != "ancient": c.errors.append("%s: shell frame must be ancient" % shell.id)
			if shell.holder is Dictionary: c.ref_check(shell.holder.get("ruin"), "%s.holder.ruin" % shell.id, "place")
			elif shell.holder != "player" and not _live_faction(c, shell.holder): c.errors.append("%s.holder: must be live faction" % shell.id)
	for market in c.world.all("market"):
		for list in market.get("lists", []):
			for item in list.get("filters", []):
				if item.filter.get("lineage"): c.ref_check(item.filter.lineage, "%s.filter.lineage" % market.id, "lineage")
				if item.filter.get("maker") and item.filter.maker != "generic" and not _live_faction(c, item.filter.maker): c.errors.append("%s.filter.maker: missing faction" % market.id)
				if item.filter.get("tierMax") not in GRADES: c.errors.append("%s.filter.tierMax: invalid grade" % market.id)
				if list.kind not in ["frame", "component"]: c.errors.append("%s.filter: expected frame or component list" % market.id)

static func _opening(c: RefCounted) -> void:
	for f in c.world.all("faction-ops"):
		var faction: Variant = c.db.get_def("faction", f.faction)
		if faction != null and "kaiju" in faction.tags or f.faction.ends_with("/migrant-crew"): continue
		var pool: Array = c.world.all("model").filter(func(m: Dictionary) -> bool: return (m.generic or m.maker == f.faction or m.maker == f.id) and m.availableFrom.has("month") and m.availableFrom.month <= 0)
		if pool.is_empty(): c.errors.append("%s: empty opening model pool" % f.id)
		var held: Array = []
		for l in c.world.all("lineage"):
			var found: bool = l.source == "generic"
			if not found:
				for cfg in c.world.all("forces"):
					for sh in cfg.shells:
						if not sh.holder is String or sh.holder not in [f.id, f.faction]: continue
						var tagged: bool = l.tags.any(func(t: String) -> bool: return t.begins_with("shell:"))
						if "shell:%s" % sh.id in l.tags if tagged else sh.frame == l.source and c.world.all("lineage").filter(func(other: Dictionary) -> bool: return other.source == l.source).size() == 1: found = true
			if found: held.append(l)
		if not pool.any(func(m: Dictionary) -> bool: return m.role != "captain" and held.any(func(l: Dictionary) -> bool: return l.id == m.lineage)): c.errors.append("%s: no opening model in held lineage" % f.id)
		for u in f.get("roster", []):
			if not u.has("model"): continue
			c.ref_check(u.model, "%s.roster" % f.id, "model")
			if not pool.any(func(m: Dictionary) -> bool: return m.id == u.model): c.errors.append("%s.roster: model unavailable at opening %s" % [f.id, u.model])
			if not Ctx.integer(u.get("count")) or u.count < 0: c.errors.append("%s.roster: invalid count" % f.id)
