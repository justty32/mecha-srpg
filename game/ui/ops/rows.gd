extends VBoxContainer
const W = preload("res://game/ui/shared/widgets.gd")
signal action_requested(action: Dictionary)
var cards: Dictionary = {}
var _signatures: Dictionary = {}
var _history: Button
var _history_open: bool = false
var _selected_history: String = ""
var _history_count: int = 0

func _ready() -> void:
	_history = W.button("已結束",func() -> void:
		var focus: Control = get_viewport().gui_get_focus_owner()
		var restore: bool = false
		_history_open = not _history_open
		_history.text = "已結束（%d）· %s" % [_history_count,"收合" if _history_open else "展開"]
		for panel: PanelContainer in cards.values():
			if panel.get_meta("history",false):
				if focus != null and panel.is_ancestor_of(focus) and not _history_open: restore = true
				panel.visible = _history_open
		if restore: _history.grab_focus())
	add_child(_history)

func reconcile(values: Array) -> void:
	var alive: Dictionary = {}
	var history_count: int = values.filter(func(r: Dictionary) -> bool: return r.get("history",false)).size()
	_history_count = history_count
	if _history != null: _history.visible = history_count > 0; _history.text = "已結束（%d）· %s" % [history_count,"收合" if _history_open else "展開"]
	for i: int in values.size():
		var row: Dictionary = values[i]; var id: String = str(row.id)
		alive[id] = true
		if not cards.has(id):
			var card := VBoxContainer.new()
			card.add_theme_constant_override("separation",8)
			var heading := W.button(str(row.title),func() -> void: action_requested.emit({"type":"select","id":id}))
			heading.clip_text = true; heading.tooltip_text = str(row.title)
			heading.name = "Heading"; card.add_child(heading)
			var body := W.label(""); body.name = "Body"; card.add_child(body)
			var actions := HFlowContainer.new(); actions.name = "Actions"; card.add_child(actions)
			var reason := W.label("",14); reason.name = "Reason"; reason.modulate = Color("edbd68"); card.add_child(reason)
			var panel := W.panel(card); panel.name = "Row_"+str(cards.size()); panel.set_meta("id",id)
			add_child(panel); cards[id] = panel
		move_child(cards[id],i+1 if _history != null else i)
		var panel: PanelContainer = cards[id]
		panel.set_meta("history",row.get("history",false))
		if row.get("history",false) and row.get("selected",false) and _selected_history != id: _history_open = true; _selected_history = id
		panel.visible = not row.get("history",false) or _history_open
		var card: VBoxContainer = panel.get_child(0)
		(card.get_node("Heading") as Button).text = str(row.title)
		(card.get_node("Heading") as Button).modulate = Color("66d6db") if row.get("selected",false) else Color.WHITE
		(card.get_node("Body") as Label).text = str(row.title)+"\n"+"\n".join(row.get("lines",[]))
		var reasons: Array = []
		for b: Dictionary in row.get("buttons",[]):
			var why: String = str(b.get("disabled",""))
			if not why.is_empty() and not why in reasons: reasons.append(why)
		(card.get_node("Reason") as Label).text = "不可操作原因 · "+"、".join(reasons) if not reasons.is_empty() else ""
		var signature: String = str(row.get("buttons",[]))
		if _signatures.get(id) != signature:
			_signatures[id] = signature
			var actions: HFlowContainer = card.get_node("Actions")
			# 焦點不在按鈕時才換操作列，標題/閱讀列保持同一節點。
			var focus: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
			var restore: String = str(focus.get_meta("action_id","")) if focus != null and actions.is_ancestor_of(focus) else ""
			W.clear(actions)
			for value: Dictionary in row.get("buttons",[]):
				var action: Dictionary = value.get("action",{"type":"cmd","cmd":value.get("cmd",{})})
				var b := W.button(str(value.label),func() -> void: action_requested.emit(action.duplicate(true)))
				b.clip_text = true; b.custom_minimum_size.x = 160
				b.set_meta("action_id",str(value.id)); b.tooltip_text = str(value.label)+(" · "+str(value.get("disabled","")) if not str(value.get("disabled","")).is_empty() else "")
				b.disabled = not str(value.get("disabled","")).is_empty(); actions.add_child(b)
				if str(value.id) == restore and not b.disabled: b.grab_focus()
	for id: String in cards.keys():
		if not alive.has(id):
			var panel: PanelContainer = cards[id]
			var focus: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
			if focus != null and panel.is_ancestor_of(focus) and not values.is_empty():
				var fallback: PanelContainer = cards[str(values[0].id)]
				(fallback.get_child(0).get_node("Heading") as Button).grab_focus()
			remove_child(panel); panel.queue_free(); cards.erase(id); _signatures.erase(id)
	if _history != null: _history.text = "已結束（%d）· %s" % [_history_count,"收合" if _history_open else "展開"]
