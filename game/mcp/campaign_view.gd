extends RefCounted
const Text = preload("res://game/ops/text/index.gd")
const Places = preload("res://game/ops/world/places.gd")
const Move = preload("res://game/ops/world/move.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Fog = preload("res://game/ops/world/fog.gd")
const Age = preload("res://game/core/age.gd")
const Collation = preload("res://game/core/collation/collation.gd")

static func name(context: Dictionary, s: Dictionary, id: String) -> String:
	var named := Text.entity_name(id, s, context.world)
	if not s.roster.names.get(id, []).is_empty(): return named
	var definition: Variant = context.db.get_def("person", s.roster.persons.get(id, {}).get("def", ""))
	if definition != null: return definition.name
	var frame: String = s.mechs.get(id, {}).get("frame", id)
	for kind: String in ["frame", "monster", "species", "component"]:
		definition = context.db.get_def(kind, frame)
		if definition != null:
			if kind == "frame" and s.mechs.has(id) and definition.has("name") and s.mechs.values().filter(func(m: Dictionary) -> bool: return m.frame == frame).size() > 1: return "%s（%s）" % [definition.name,id]
			if kind == "monster" and not definition.has("name"):
				var species: Variant = context.db.get_def("species", definition.species)
				if species != null: return species.get("name", named)
			return definition.get("name", named)
	return named

static func person_name(context: Dictionary, s: Dictionary, id: String) -> String:
	var title := name(context, s, id)
	var matches: int = s.roster.persons.keys().filter(func(pid: String) -> bool: return name(context, s, pid) == title).size()
	return "%s（%s）" % [title,id] if matches > 1 else title

static func prompt(screen: Dictionary) -> Variant:
	if not screen.get("prompt") is Dictionary: return null
	var choices: Array = []
	for c: Dictionary in screen.prompt.choices:
		var row := c.duplicate(true)
		row["cmd"] = {"v": "choose", "choice": c.n}
		choices.append(row)
	return {"text": screen.prompt.text, "choices": choices, "summary": "要先 choose：%s\n%s" % [screen.prompt.text, "\n".join(choices.map(func(c: Dictionary) -> String: return "%s. %s" % [c.n, c.text]))]}

static func mech_info(context: Dictionary, s: Dictionary, id: String) -> Dictionary:
	var mech: Dictionary = s.mechs[id]
	var frame_result: Dictionary = context.db.require_def("frame", mech.frame)
	if not frame_result.ok: return frame_result
	var frame: Dictionary = frame_result.value
	var body_result: Dictionary = context.db.require_def("bodyplan", frame.bodyPlan)
	if not body_result.ok: return body_result
	var body: Dictionary = body_result.value
	var equipment: Array = []
	var loadout: Dictionary = {}
	for part: String in mech.parts:
		for slot: String in mech.parts[part].components:
			var component: Variant = mech.parts[part].components[slot]
			if component == null: continue
			var def: String = component
			for item: Dictionary in s.inventory.components:
				if item.id == component: def = item.def; break
			loadout[slot] = def
			equipment.append({"part": part, "slot": slot, "id": component, "def": def, "name": name(context, s, def)})
	var fresh: Dictionary = preload("res://game/ops/content/instantiate.gd").instantiate_mech(context.db, id, mech.frame, loadout)
	if not fresh.ok: return fresh
	var parts: Array = []
	for part_id: String in mech.parts:
		var p: Dictionary = mech.parts[part_id]
		var part_name: String = part_id
		for definition: Dictionary in body.parts:
			if definition.id == part_id: part_name = definition.name
		var layers: Array = []
		for i: int in p.layers.size():
			var l: Dictionary = p.layers[i]
			var maximum: float = l.get("maxHp", fresh.value.parts.get(part_id, {}).get("layers", [])[i].hp if fresh.ok else 0)
			layers.append({"hp": l.hp, "max": maximum, "percent": floor(l.hp / maximum * 10000 + 0.5) / 100 if maximum > 0 else 0, "broken": l.broken or l.hp <= 0})
		parts.append({"id": part_id, "name": part_name, "broken": p.broken, "layers": layers})
	var pools: Array = []
	for key: String in mech.pools: pools.append({"id": key, "cur": mech.pools[key].cur, "max": mech.pools[key].max})
	return {"id": id, "name": name(context, s, id), "frame": mech.frame, "frameName": frame.name, "pilot": person_name(context, s, mech.seats.pilot) if mech.seats.get("pilot") else "未派駕駛", "seats": mech.seats.duplicate(), "controlMode": mech.controlMode, "dormant": id in s.hangar.dormant, "equipment": equipment, "parts": parts, "pools": pools, "repairs": s.jobs.filter(func(j: Dictionary) -> bool: return j.target == id and j.kind in ["repair", "rebuild"]).duplicate(true)}

static func build(context: Dictionary, id: String, s: Dictionary, events: Array, limit: int = 20, map: bool = false) -> Dictionary:
	var rendered := Text.render(s, events, context.world, context.db, map)
	if not rendered.ok: return rendered
	var screen: Dictionary = rendered.value
	var here := Loc.place_at(s, {"world": context.world}, s.ship.pos)
	if not here.ok: return here
	var ctx := {"db": context.db, "world": context.world}
	var travel: Callable = func(node: String) -> Variant:
		var path: Dictionary = Move.shortest_path(s, ctx, s.ship.pos, node)
		if not path.ok: return null
		return {"days": path.value.days, "fuel": path.value.fuel} if path.value != null else null
	var useful: Array = screen.log.filter(func(row: Dictionary) -> bool: return not row.text.begins_with("未登錄事件："))
	var log: Array = useful.slice(maxi(0, useful.size() - limit)) if limit > 0 else []
	var panels: Dictionary = {}
	for key: String in screen.panels:
		if not screen.panels[key].is_empty(): panels[key] = screen.panels[key]
	var contracts: Array = []
	for c: Dictionary in s.contracts.values():
		if c.status not in ["offered", "active", "stage"]: continue
		contracts.append({"id": c.id, "status": c.status, "template": c.template, "issuer": c.issuer, "target": c.target.place, "total": c.terms.total, "advance": c.terms.advance, "perHead": c.terms.perHead, "deadlineDay": c.deadlineDay, "travel": {"days": 0, "fuel": 0} if c.target.place == here.value else travel.call(c.target.place)})
	if not contracts.is_empty(): panels["contracts"] = contracts
	var hangar: Array = []
	var seen: Array = []
	for mech: Variant in s.hangar.bays + s.hangar.dormant + s.restraint.slots:
		if mech != null and mech not in seen and s.mechs.has(mech):
			seen.append(mech)
			var info := mech_info(context, s, mech)
			if info.get("ok") == false and info.has("error"): return info
			hangar.append(info)
	if not hangar.is_empty(): panels["hangar"] = hangar
	var roster: Array = []
	var people: Array = s.roster.persons.keys()
	people.sort()
	for pid: String in people:
		var p: Dictionary = s.roster.persons[pid]
		var def: Variant = context.db.get_def("person", p.def)
		var growth: Variant = context.db.rules.get("cockpit", {}).get("growth")
		var apparent: Variant = Age.apparent_age(def, p, s.clock.day, growth) if growth != null else null
		var employment: Dictionary = s.roster.employment.get(pid, {})
		roster.append({"id": pid, "name": person_name(context, s, pid), "driveHours": p.get("driveHours", 0), "apparentAge": apparent.value if apparent is Dictionary and apparent.ok else apparent, "realAge": def.age + floor(s.clock.day / growth.daysPerYear) if def.kind == "human" and def.has("age") and growth != null else null, "role": employment.get("role", "未指派"), "wage": employment.get("wage", 0), "owed": employment.get("owed", 0)})
	panels["roster"] = roster
	if map:
		var world_map: Array = []
		var places: Array = Places.all_places(s, ctx)
		for node: Dictionary in places:
			if node.id == here.value: continue
			var route: Variant = travel.call(node.id)
			if route == null: continue
			var row := {"id": node.id, "name": node.name, "kind": node.kind, "map": node.map, "cell": node.at, "blight": s.maps.get(node.map, {}).get("known", {}).get("%s,%s" % [node.at.x, node.at.y], {}).get("blight", {}).get("depth")}
			row.merge(route)
			world_map.append(row)
		world_map.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.days < b.days or a.days == b.days and Collation.default_compare(a.id, b.id) < 0)
		panels["worldMap"] = world_map
	panels["actors"] = []
	var known: Array = Fog.known_actors(s)
	for entry: Dictionary in known:
		var a: Dictionary = entry.actor
		panels.actors.append({"id": a.id, "kind": a.kind, "faction": a.faction, "loc": a.pos.duplicate(true), "str": a.str, "mp": a.mp, "stance": a.stance, "day": entry.day, "age": s.clock.day - entry.day})
	var data := {"id": id, "clock": s.clock.duplicate(), "room": {"id": screen.room.id, "title": screen.room.title, "exits": screen.room.exits}, "panels": panels, "log": log, "logOmitted": useful.size() - log.size(), "pendingTicks": s.pendingTicks}
	var pending: Variant = prompt(screen)
	if pending != null: data.merge({"prompt": pending, "hint": "要先 choose，選項序號從 1 起。"})
	if s.get("pendingEncounter") != null: data["pendingEncounter"] = s.pendingEncounter.duplicate(true)
	if s.get("pendingBattle") != null:
		data["pendingBattle"] = s.pendingBattle.duplicate(true)
		data.pendingBattle["hint"] = "可送 sortie；若 units 為空，請在 sortie.units 提供機甲、seats 與 controlMode。"
	var lines: Array = ["%s｜蝕月 %s 第 %s 天（day=%s）｜%s" % [id, s.clock.month, s.clock.dom, s.clock.day, screen.room.title]]
	lines.append_array(screen.room.desc)
	lines.append("現金 %.2f；債務 %.2f；人數 %s。" % [s.ledger.balances.cash, s.ledger.balances.debt, people.size()])
	for mech: Dictionary in hangar: lines.append(load("res://game/mcp/campaign_details.gd").mech_text(mech))
	if pending != null: lines.push_front(pending.summary)
	for row: Dictionary in log: lines.append("[第 %s 天] %s" % [row.day, row.text])
	return {"ok": true, "value": {"data": data, "summary": "\n".join(lines)}}
