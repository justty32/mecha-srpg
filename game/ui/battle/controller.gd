extends RefCounted

const Session = preload("res://game/ui/battle/session.gd")
const Units = preload("res://game/ui/battle/units.gd")
const MapView = preload("res://game/ui/battle/map_view.gd")
const Commands = preload("res://game/ui/battle/commands.gd")
const Targeting = preload("res://game/ui/battle/targeting.gd")
const Presentation = preload("res://game/ui/battle/presentation.gd")
const Snapshot = preload("res://game/ui/battle/snapshot.gd")
const Text = preload("res://game/ui/battle/text.gd")
const Keys = preload("res://game/ui/battle/keys.gd")

var session: Variant
var units: Variant
var map_view: Variant
var commands_view: Variant
var targeting: Variant
var presentation := Presentation.new()
var title: String = "戰術戰鬥"
var selected: Variant
var cursor := {"x": 0, "y": 0}
var mode := {"kind": "idle"}
var message: String = ""
var error: String = ""
var confirmation: Variant
var show_help: bool = false
var focused: Variant
var end_round_for: int = -1
var played: Dictionary = {}
var _reach_key: String = ""
var _reach: Dictionary = {}
var _last_cells: Dictionary = {}
var _last_viewport := Rect2i()
var keymap: Dictionary = {}
var bounded_replay: bool = false

static func create(context: Dictionary) -> Dictionary:
	var session_context: Dictionary = context.duplicate()
	session_context["autoAdvance"] = context.get("autoAdvance", false)
	var built: Dictionary = Session.create(session_context)
	if not built.ok:
		return built
	var c := new()
	c.bounded_replay = context.get("boundedReplay", false)
	c.session = built.value
	c.keymap = context.get("keymap", Keys.default_map()).duplicate(true)
	c.title = context.get("title", "戰術戰鬥")
	var scenario: Variant = c.session.db.get_def("scenario", str(context.get("scenario", "" if context.has("session") else "scenario/skirmish-whitegloves")))
	if scenario != null:
		c.title = scenario.get("name", scenario.id)
	if c.session.state.get("rt", {}).get("noRetreat", false):
		c.title += " · 正面交戰・不可撤離"
	c.units = Units.new(c.session)
	c.map_view = MapView.new(c.session, c.units)
	c.commands_view = Commands.new(c)
	c.targeting = Targeting.new(c)
	c.session.observers.append(c.units.capture_visible)
	c.units.capture_visible()
	c.selected = c.session.actor() if c.session.human() else null
	if c.selected == null:
		for u: Dictionary in c.session.state.units.values():
			if u.owner == c.session.player_slot:
				c.selected = u.id
				break
	if c.selected != null:
		c.cursor = c.session.state.units[c.selected].pos.duplicate()
	c.sync_turn()
	return {"ok": true, "value": c}

func close() -> void:
	session.close()
	commands_view.controller = null
	targeting.c = null

func checked(value: Variant) -> Variant:
	if value is Dictionary and value.get("ok") == false and value.has("error"):
		error = str(value.error)
		return null
	return value

func busy() -> bool:
	return error.is_empty() and session.outcome() == null and not session.human() and session.actor() != null

func turn_key() -> String:
	var seq: int = -1
	for event: Dictionary in session.state.log.events:
		if event.type == "TurnStart" and event.payload.get("unit") == session.actor():
			seq = event.seq
	return "%s:%s:%s" % [session.state.round, session.actor(), seq]

func focus(at: Dictionary, center: bool = false) -> void:
	cursor = at.duplicate()
	var v: Rect2i = map_view.viewport
	if center or not v.grow(-mini(2, mini(v.size.x, v.size.y) / 2)).has_point(Vector2i(at.x, at.y)):
		map_view.set_viewport(Rect2i(Vector2i(at.x, at.y) - v.size / 2, v.size))

func reachable() -> Dictionary:
	if session.actor() == null or not session.human():
		return {}
	var key: String = "%s:%s:%s" % [session.actor(), session.state.round, session.state.log.events.size()]
	if key != _reach_key:
		var value: Variant = checked(session.query.reachable(session.state, session.actor()))
		if value == null:
			return {}
		_reach = value
		_reach_key = key
	return _reach

func sync_turn() -> void:
	while session.human() and end_round_for == session.state.round and error.is_empty():
		var reply: Dictionary = session.submit({"kind": "end", "actor": session.actor()})
		if not reply.ok:
			message = Text.rejection(reply)
			checked(reply)
			break
		presentation.collect(session, true)
	if session.human():
		selected = session.actor()
		mode = {"kind": "idle"}
		focus(session.state.units[selected].pos)

func step() -> void:
	if not busy():
		return
	if focused != session.actor():
		focused = session.actor()
		focus(session.state.units[focused].pos)
		return
	var reply: Variant = session.step_once() if bounded_replay else session.step_ai()
	checked(reply)
	presentation.collect(session)
	focused = null
	if reply == null:
		message = "AI 暫無可推進命令"
	sync_turn()

func skip() -> void:
	var stalled: int = 0
	while busy():
		var before: int = session.inner.commands.size()
		step()
		stalled = stalled + 1 if session.inner.commands.size() == before else 0
		if stalled > 4:
			message = "AI 無法繼續推進"
			break
	presentation.collect(session)
	presentation.clear_fx()

func send(cmd: Dictionary) -> void:
	var key: String = turn_key()
	var reply: Dictionary = session.submit(cmd)
	if not reply.ok:
		checked(reply)
		message = Text.rejection(reply)
		return
	played[key] = true
	selected = cmd.actor
	presentation.collect(session)
	mode = {"kind": "idle"}
	message = ""
	if cmd.kind != "engagePresence" and session.actor() == cmd.actor and session.human():
		var available: Array = commands_view.build().filter(func(o: Dictionary) -> bool: return o.enabled and (o.id == "move" or o.id.begins_with("ability:") or o.id.begins_with("interact:")))
		if available.is_empty() and error.is_empty():
			var ended: Dictionary = session.submit({"kind": "end", "actor": cmd.actor})
			if ended.ok: message = "行動點用完，自動待機"
			else: checked(ended)
			presentation.collect(session)
	sync_turn()

func end_round() -> void:
	if session.outcome() != null:
		return
	var count: int = 0
	for u: Dictionary in session.state.units.values():
		if u.owner == session.player_slot and session.query.is_active(session.state, u.id) == true and u.id not in session.state.get("rt", {}).get("acted", []) and not (u.id == session.actor() and played.has(turn_key())):
			count += 1
	if count > 0 and confirmation == null:
		confirmation = {"action": "endTurn", "text": "還有 %s 台未行動，確定結束？（再按 E 確認）" % count}
		return
	confirmation = null
	end_round_for = session.state.round
	mode = {"kind": "idle"}
	sync_turn()

func dispatch(action: Dictionary) -> Dictionary:
	if action.type == "navigate": return snapshot()
	if not error.is_empty():
		return snapshot()
	message = ""
	var type: String = action.type
	if confirmation != null and confirmation.action == "engagePresence" and (type in ["confirm", "endTurn"] or (type == "engagePresence" and action.target == confirmation.target)):
		var target: String = confirmation.target
		confirmation = null
		send({"kind": "engagePresence", "actor": session.actor(), "target": target})
		return snapshot()
	if type != "endTurn": confirmation = null
	if type == "skip" or (busy() and type in ["cancel", "confirm"]):
		skip()
		return snapshot()
	var actor: Variant = session.actor()
	match type:
		"step": step()
		"endTurn": end_round()
		"beginAbility": targeting.begin(action.ability)
		"clickCell": targeting.click({"x": int(action.x), "y": int(action.y)})
		"confirm": targeting.click(cursor)
		"hoverCell":
			if session.query.in_bounds(session.state, action) == true: cursor = {"x": int(action.x), "y": int(action.y)}
		"cursor": focus({"x": clampi(cursor.x + int(action.dx), 0, session.state.map.width - 1), "y": clampi(cursor.y + int(action.dy), 0, session.state.map.height - 1)})
		"setViewport": map_view.set_viewport(Rect2i(int(action.x), int(action.y), int(action.w), int(action.h)))
		"scroll": map_view.set_viewport(Rect2i(map_view.viewport.position + Vector2i(action.dx, action.dy), map_view.viewport.size))
		"centerActive":
			if actor != null: focus(session.state.units[actor].pos, true)
		"nextUnit":
			var ids: Array = session.state.units.keys().filter(func(id: String) -> bool: return session.state.units[id].owner == session.player_slot and session.query.is_active(session.state, id) == true)
			ids.sort()
			if not ids.is_empty():
				selected = ids[(ids.find(selected) + 1) % ids.size()]
				focus(session.state.units[selected].pos)
				mode = {"kind": "idle"}
		"beginMove":
			if not session.human(): message = "敵方回合中"
			elif reachable().is_empty(): message = "沒有可達格"
			else:
				selected = actor
				mode = {"kind": "move"}
		"cancel":
			mode = {"kind": "target", "ability": mode.ability, "abilityName": mode.abilityName} if mode.kind == "part" else {"kind": "idle"}
			show_help = false
		"pickPart": targeting.pick(action.n)
		"abilitySlot":
			if mode.kind == "part": targeting.pick(action.n)
			elif actor != null:
				var abilities: Variant = checked(session.query.abilities_of(session.state, actor))
				if abilities != null and action.n <= abilities.size(): targeting.begin(abilities[action.n - 1])
				else: message = "此位置沒有能力"
		"standby", "defer", "eject", "retreat":
			if actor != null: send({"kind": "end" if type == "standby" else ("wait" if type == "defer" else type), "actor": actor})
		"interact":
			if actor != null: send({"kind": "interact", "actor": actor, "object": action.object})
		"throwDebris":
			if actor != null: send({"kind": "throwDebris", "actor": actor, "target": action.target})
		"attackFeature":
			if actor != null: send({"kind": "useAbility", "actor": actor, "ability": action.ability, "target": {"cell": action.cell}})
		"engagePresence":
			for option: Dictionary in commands_view.build():
				if option.id == "engagePresence:" + action.target and option.enabled:
					confirmation = {"action": "engagePresence", "target": action.target, "text": "確定迎戰%s？" % Text.unit_name(session.db, session.state, action.target, false)}
		"toggleHelp": show_help = not show_help
		"focusLog":
			for line: Dictionary in presentation.log:
				if line.seq == action.seq and line.at != null: focus(line.at, true)
	return snapshot()

func snapshot() -> Dictionary:
	return Snapshot.build(self)

func key(input: Dictionary) -> Variant:
	var action: Dictionary = Keys.resolve_key(keymap, input)
	return null if action.is_empty() else dispatch(action)
