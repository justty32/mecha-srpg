extends RefCounted
const Json = preload("res://game/core/js_json.gd")
const Text = preload("res://game/ui/battle/text.gd")
const Objectives = preload("res://game/mcp/objectives.gd")
const MapView = preload("res://game/mcp/battle_map.gd")
const Collation = preload("res://game/core/collation/collation.gd")
var session: Variant
var player_slot: String
var spectate: bool
var seen: Dictionary = {}
var gone: Dictionary = {}
var events: Array = []
var unsubscribe: Callable
var error: String = ""

static func display(value: Variant) -> Variant:
	if value is float or value is int: return floor(float(value) * 10 + 0.5) / 10 if is_finite(float(value)) else value
	if value is Array: return value.map(display)
	if value is Dictionary:
		var out: Dictionary = {}
		for key: String in value: out[key] = display(value[key])
		return out
	return value

static func pool_text(all: Dictionary) -> String:
	var parts: Array = []
	for key: String in all:
		var pool: Dictionary = all[key]
		parts.append("%s %s/%s" % [key, display(pool.cur), display(pool.max) if is_finite(float(pool.max)) else "∞"])
	return " ".join(parts)

func _init(s: Variant, slot: String, watching: bool) -> void:
	session = s
	player_slot = slot
	spectate = watching
	var tracked: Variant = session.track_knowledge(slot)
	if tracked is Callable: unsubscribe = tracked
	else: error = tracked.get("error", "knowledge subscription failed")
	capture()
	collect(session.state.log.events, visible())

func close() -> void:
	if unsubscribe.is_valid(): unsubscribe.call()
	unsubscribe = Callable()
	session = null

func visible() -> Array: return session.state.knowledge.get(player_slot, {}).get("visible", [])
func checked(value: Variant) -> Variant:
	if value is Dictionary and value.get("ok") == false and value.has("error"):
		if error.is_empty(): error = str(value.error)
		return null
	return value

func friendly(slot: String) -> bool:
	var hostile: Variant = checked(session.rules_query.hostile_slots(session.state, player_slot, slot))
	return not hostile if error.is_empty() else false
func known(id: String) -> bool: return spectate or session.state.units.has(id) and friendly(session.state.units[id].owner) or id in visible()

func slot_name(slot: String) -> String:
	if slot == player_slot: return "我方"
	var faction: Variant = session.content_db.get_def("faction", session.state.factions.get(slot, {}).get("faction", ""))
	return faction.get("name", slot) if faction != null else slot

func content_name(kind: String, id: String) -> String:
	var definition: Variant = session.content_db.get_def(kind, id)
	return definition.get("name", id.get_file()) if definition != null else id.get_file()

func name_of(id: String) -> String:
	var u: Dictionary = session.state.units.get(id, {})
	if u.is_empty(): return id
	if spectate or friendly(u.owner) or session.state.get("rt", {}).get("monsters", {}).has(id): return Text.unit_name(session.content_db, session.state, id, true)
	var body: Variant = session.content_db.get_def("frame", u.frame)
	if body == null: body = session.content_db.get_def("species", u.frame)
	return body.get("name", id) if body != null else id

func live_unit(id: String) -> Dictionary:
	var s: Dictionary = session.state
	var q: Variant = session.rules_query
	var u: Dictionary = s.units[id]
	var own: bool = spectate or friendly(u.owner)
	if not error.is_empty(): return {}
	var parts: Array = []
	var hp: float = 0
	var maximum: float = 0
	var part_definitions: Variant = checked(q.part_defs(s, id))
	if not error.is_empty(): return {}
	for p: Dictionary in part_definitions:
		var layers: Array = []
		var defs: Variant = checked(q.layer_defs(s, id, p.id))
		if not error.is_empty(): return {}
		for i: int in defs.size():
			var l: Dictionary = u.parts[p.id].layers[i]
			var limit: float = l.get("maxHp", defs[i].hp)
			var registry: Dictionary = session.content_db.registries.get("layer-types", {}).get(defs[i].type, {})
			layers.append({"type": registry.get("name", Text.label(defs[i].type)), "hp": l.hp, "max": limit, "broken": l.broken})
			hp += l.hp
			maximum += limit
		parts.append({"id": p.id, "name": p.name, "broken": u.parts[p.id].broken, "layers": layers})
	var status: String = s.rt.unitStatus.get(id, "active")
	var controls := {"pilot":"駕駛控制","soul":"機魂控制","shared":"共同控制","contested":"爭奪控制","none":"無人控制","disabled":"失能","berserk":"失控","instinct":"本能","scripted":"無人（普通開）"}
	var data := {"id": id, "name": name_of(id), "owner": u.owner, "pos": u.pos.duplicate(), "seenRound": s.round, "status": "機體損毀" if status == "dead" else Text.label(status), "control": controls.get(u.controlMode, u.controlMode) if own else "未知", "hpPercent": floor(100 * hp / maximum + 0.5) if maximum else 0, "parts": parts}
	if own:
		data["pools"] = u.pools.duplicate(true)
		data["effects"] = []
		for e: Dictionary in u.effects:
			var def: Variant = session.content_db.get_def("effect", e.effect)
			if def != null and not def.ui.get("hidden", false): data.effects.append({"name": content_name("effect", e.effect), "stacks": e.stacks, "remaining": e.remaining})
		data["persons"] = []
		for pid: Variant in u.seats.values():
			if pid == null or not s.persons.has(pid): continue
			var p: Dictionary = s.persons[pid]
			data.persons.append({"id": p.id, "name": session.content_db.get_def("person", p.def).name, "morale": {"steady":"穩定","shaken":"動搖","breaking":"崩潰邊緣","fleeing":"潰逃"}.get(p.morale, p.morale), "pools": p.pools.duplicate(true)})
	return display(data)

func capture() -> void:
	for id: String in session.state.units:
		if known(id): seen[id] = live_unit(id)
		if not error.is_empty(): return

func track(operation: Callable) -> Variant:
	capture()
	if not error.is_empty(): return {"ok": false, "error": error}
	var previous := visible().duplicate()
	var from: int = session.state.log.events.size()
	var value: Variant = operation.call()
	capture()
	if not error.is_empty(): return {"ok": false, "error": error}
	for id: String in visible():
		if id not in previous: previous.append(id)
	collect(session.state.log.events.slice(from), previous)
	if not error.is_empty(): return {"ok": false, "error": error}
	return value

func collect(batch: Array, allowed: Array) -> void:
	var s: Dictionary = session.state
	for event: Dictionary in batch:
		var hidden := false
		for value: Variant in event.payload.values():
			if not value is String: continue
			var id: Variant = value if s.units.has(value) else s.persons.get(value, {}).get("seat", {}).get("mech")
			if id != null and not spectate and not friendly(s.units[id].owner) and id not in allowed: hidden = true
		if hidden: continue
		var p: Dictionary = event.payload
		var left: String = {"UnitDied":"陣亡","Retreated":"已撤離","Captured":"被俘"}.get(event.type, "")
		if not left.is_empty() and p.get("unit") is String: gone[p.unit] = {"status": left, "round": event.round}
		var effect: Variant = session.content_db.get_def("effect", str(p.get("effect", "")))
		if effect != null and effect.ui.get("hidden", false): continue
		var shown: Dictionary = event.duplicate()
		shown["payload"] = display(event.payload)
		var text: String = Text.event_text(session.content_db, s, shown, player_slot)
		if event.type == "BattleEnd" and p.get("winner") is String: text = "戰鬥結束，%s獲勝%s" % [slot_name(p.winner), "——對方判斷戰況不利，撤離戰場" if p.get("reason") == "repelled" or p.get("detail") == "repelled" else ""]
		if event.type in ["Hit", "Miss"] and p.has("chance"): text += "（命中 %s%%）" % display(p.chance)
		var ids: Array = []
		for value: Variant in p.values():
			if value is String and (s.units.has(value) or s.persons.has(value)) and value not in ids: ids.append(value)
		if not text.is_empty(): events.append({"seq": event.seq, "round": event.round, "text": text + ("〔%s〕" % ",".join(ids) if not ids.is_empty() else "")})

func status() -> Dictionary:
	var actor: Variant = checked(session.current_actor())
	if not error.is_empty(): return {}
	var outcome: Variant = checked(session.outcome())
	if not error.is_empty(): return {}
	var human: Variant = checked(session.is_human_turn())
	if not error.is_empty(): return {}
	var hashed: Dictionary = session.hash()
	checked(hashed)
	if not error.is_empty(): return {}
	return {"round": session.state.round, "rounds": session.state.rt.get("maxRounds"), "current": {"id": actor, "name": name_of(actor) if known(actor) else "未發現的敵方單位", "playerTurn": human} if actor != null else null, "outcome": outcome, "hash": hashed.value}

func units(detail: String = "brief") -> Array:
	var result: Array = []
	var s: Dictionary = session.state
	var ids: Array = s.units.keys()
	ids.sort()
	for id: String in ids:
		var own: bool = friendly(s.units[id].owner)
		if not error.is_empty(): return []
		if gone.has(id) and not own: continue
		var old: Dictionary = seen.get(id, {})
		var current := known(id)
		if not error.is_empty(): return []
		var last: Variant = s.knowledge.get(player_slot, {}).get("lastSeen", {}).get(id, {"cell": old.pos, "round": old.seenRound} if not old.is_empty() else null)
		if not current and last == null: continue
		var snapshot: Dictionary = live_unit(id) if current else old
		if not error.is_empty(): return []
		var data: Dictionary = snapshot.duplicate(true) if detail == "full" else {}
		data.merge({"id": id, "name": name_of(id), "owner": s.units[id].owner, "pos": s.units[id].pos.duplicate() if current else last.cell.duplicate(), "stale": not current, "seenRound": s.round if current else last.round, "hpPercent": snapshot.get("hpPercent"), "status": snapshot.get("status", "未知")}, true)
		var summary := "%s %s (%s,%s) %s %s HP %s%%" % [id,data.name,data.pos.x,data.pos.y,data.status,snapshot.get("control","未知"),data.hpPercent if data.hpPercent != null else "?"]
		if not snapshot.get("pools", {}).is_empty(): summary += " " + pool_text(snapshot.pools)
		if not snapshot.get("persons", []).is_empty(): summary += "｜" + "；".join(snapshot.persons.map(func(p: Dictionary) -> String: return "%s %s %s" % [p.name,p.morale,pool_text(p.pools)]))
		if not current: summary += "【最後所見第 %s 輪】" % last.round
		data["summary"] = summary
		result.append(data)
	return result

func departed() -> Array:
	var result: Array = []
	var ids: Array = gone.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return Collation.default_compare(a, b) < 0)
	for id: String in ids:
		if session.state.units.has(id) and not friendly(session.state.units[id].owner): result.append({"id": id, "name": name_of(id), "status": gone[id].status, "round": gone[id].round})
	return result

func objectives() -> Array: return Objectives.build(self)
func map_view(window: Dictionary = {}) -> Dictionary: return MapView.build(self, window)
func globals() -> Dictionary:
	var result: Dictionary = {}
	var raw: Dictionary = session.state.rt.get("globals", {})
	if raw.has("light"): result["light"] = display(raw.light)
	if raw.has("tide"):
		var evaluated: Dictionary = preload("res://game/core/numexpr.gd").eval_num(raw.tide, {"ref": func(_key: String) -> Variant: return session.state.round})
		if evaluated.ok: result["tide"] = display(evaluated.value)
	return result
