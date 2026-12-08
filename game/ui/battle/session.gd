extends RefCounted

const Text = preload("res://game/ui/battle/text.gd")
const Native = preload("res://game/sim/session.gd")
const Run = preload("res://game/sim/run.gd")
const DebugMap = preload("res://game/ui/battle/debug_map.gd")

var inner: Variant
var db: Variant
var player_slot: String = "player"
var owns_inner: bool = false
var auto_advance: bool = true
var state: Dictionary:
	get: return inner.state
var query: Variant:
	get: return inner.rules_query
var batches: Array = []
var observers: Array[Callable] = []
var _unsubscribe: Callable
var _knowledge_unsubscribe: Callable
var _before_visible: Array = []

static func create(context: Dictionary) -> Dictionary:
	var native: Variant = context.get("session")
	if native == null:
		var setup: Dictionary = {"ok": true, "value": context.sim} if context.has("sim") else (DebugMap.setup(context.db, int(context.get("size", 160)), int(context.get("seed", 1))) if context.get("scenario") == "debug-big" else Run.scenario_to_setup(context.db, context.get("scenario", "scenario/skirmish-whitegloves"), context.get("seed", 1)))
		if not setup.ok:
			return setup
		var reply: Dictionary = Native.create_session({"db": context.db, "sim": setup.value, "seed": context.get("seed", 1), "human": [] if context.get("spectate", false) else [context.get("playerSlot", "player")], "maxSteps": 10000000})
		if not reply.ok:
			return reply
		native = reply.value
	var adapter := new()
	adapter.inner = native
	adapter.owns_inner = context.get("session") == null
	adapter.db = native.content_db
	adapter.player_slot = context.get("playerSlot", "player")
	adapter.auto_advance = context.get("autoAdvance", true)
	var knowledge: Variant = native.track_knowledge(adapter.player_slot)
	if knowledge is Dictionary and knowledge.has("error"):
		return knowledge
	adapter._knowledge_unsubscribe = knowledge
	adapter._unsubscribe = native.observe(adapter._observed)
	if adapter.auto_advance:
		var advanced: Variant = adapter.advance_ai()
		if advanced is Dictionary and advanced.get("ok") == false:
			adapter.close()
			return advanced
	return {"ok": true, "value": adapter}

func _observed(step: Dictionary) -> Variant:
	var visible: Array = state.knowledge.get(player_slot, {}).get("visible", []).duplicate()
	for id: String in _before_visible:
		if id not in visible: visible.append(id)
	batches.append({"command": inner.commands[-1], "events": step.events, "visible": visible})
	for callback: Callable in observers:
		callback.call()
	return null

func close() -> void:
	if _unsubscribe.is_valid():
		_unsubscribe.call()
	if _knowledge_unsubscribe.is_valid():
		_knowledge_unsubscribe.call()
	_unsubscribe = Callable()
	_knowledge_unsubscribe = Callable()
	observers.clear()
	if owns_inner and inner != null: inner.close()

func actor() -> Variant:
	return inner.current_actor()

func human() -> bool:
	return inner.is_human_turn() == true

func submit(command: Dictionary) -> Dictionary:
	if outcome() != null: return {"ok": false, "rejection": {"code": "battle-over"}}
	if not human(): return {"ok": false, "rejection": {"code": "not-active"}}
	_before_visible = state.knowledge.get(player_slot, {}).get("visible", []).duplicate()
	for callback: Callable in observers:
		callback.call()
	var reply: Dictionary = inner.submit(command)
	if reply.ok and auto_advance:
		var advanced: Variant = advance_ai()
		if advanced is Dictionary and advanced.get("ok") == false: return advanced
	return reply

func step_once() -> Variant:
	_before_visible = state.knowledge.get(player_slot, {}).get("visible", []).duplicate()
	for callback: Callable in observers:
		callback.call()
	return inner.step_ai()

func step_ai() -> Variant:
	var active: Variant = actor()
	if outcome() != null or human() or active == null: return {"actor": null, "events": []}
	var key: String = _turn_key()
	var from: int = state.log.events.size()
	var progressed: bool = false
	var retried: bool = false
	while true:
		var reply: Variant = step_once()
		if reply is Dictionary and reply.get("ok") == false: return reply
		if reply == null:
			if progressed or retried: break
			retried = true
			continue
		progressed = true
		if outcome() != null or _turn_key() != key: break
	return {"actor": active, "events": state.log.events.slice(from)}

func _turn_key() -> String:
	var active: Variant = actor()
	var seq: int = -1
	for event: Dictionary in state.log.events:
		if event.type == "TurnStart" and event.payload.get("unit") == active: seq = event.seq
	return str(active) + ":" + str(seq)

func advance_ai(max_steps: Variant = 10000) -> Variant:
	if not (max_steps is int or max_steps is float) or not is_finite(float(max_steps)) or max_steps < 0 or max_steps > 9007199254740991 or floor(float(max_steps)) != max_steps:
		return {"ok": false, "error": "maxSteps 必須是非負整數"}
	var before: int = inner.commands.size()
	var retried: bool = false
	while outcome() == null and not human() and actor() != null and inner.commands.size() - before < max_steps:
		var reply: Variant = step_once()
		if reply is Dictionary and reply.get("ok") == false: return reply
		if reply != null: retried = false
		elif retried: break
		else: retried = true
	return inner.commands.size() - before

func outcome() -> Variant:
	return inner.outcome()

func preview(command: Dictionary) -> Dictionary:
	return inner.preview(command)
