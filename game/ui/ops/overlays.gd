extends VBoxContainer
const W = preload("res://game/ui/shared/widgets.gd")
signal action_requested(action: Dictionary)
var _signature: String = ""
var naming: LineEdit

func refresh(snapshot: Dictionary) -> void:
	var signature: String = str([snapshot.get("prompt",{}),snapshot.get("draft",{}),snapshot.get("report",{}),snapshot.get("help",false)])
	if signature == _signature: return
	var focus: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var focus_id: String = str(focus.get_meta("focus_id","")) if focus != null and is_ancestor_of(focus) else ""
	_signature = signature; W.clear(self); naming = null
	var prompt: Dictionary = snapshot.get("prompt",{})
	var draft: Dictionary = snapshot.get("draft",{})
	var report: Dictionary = snapshot.get("report",{})
	visible = not prompt.is_empty() or not draft.is_empty() or not report.is_empty() or snapshot.get("help",false)
	if not prompt.is_empty():
		add_child(W.label(str(prompt.text),24))
		for choice: Dictionary in prompt.choices:
			var n: int = int(choice.n)
			var b := W.button("%d · %s" % [n,choice.text],func() -> void: action_requested.emit({"type":"cmd","cmd":{"v":"choose","choice":n}}))
			b.disabled = choice.has("disabled"); b.tooltip_text = str(choice.get("disabled","")); add_child(b)
		if prompt.get("naming",false):
			naming = LineEdit.new(); naming.placeholder_text = "請輸入名字"; naming.max_length = 40; naming.set_meta("focus_id","name"); naming.custom_minimum_size.y = 44; add_child(naming)
			naming.text_submitted.connect(func(_value: String) -> void: _submit_name())
			add_child(W.button("送出名字",_submit_name))
	elif not draft.is_empty():
		add_child(W.label("出戰編成",28))
		if not str(draft.error).is_empty(): add_child(W.label(str(draft.error)))
		for unit: Dictionary in draft.units:
			var id: String = unit.id
			var row := HFlowContainer.new(); add_child(row)
			var toggle := CheckButton.new(); toggle.text = str(unit.name); toggle.clip_text = true; toggle.custom_minimum_size.x = 160; toggle.button_pressed = unit.included; toggle.custom_minimum_size.y = 44; row.add_child(toggle)
			toggle.set_meta("focus_id",id+":included")
			toggle.disabled = not unit.get("enabled",true); toggle.tooltip_text = unit.get("reason","")
			toggle.toggled.connect(func(_on: bool) -> void: action_requested.emit({"type":"sortieToggle","mech":id}))
			var ai := CheckButton.new(); ai.text = "AI駕駛"; ai.custom_minimum_size.y = 44; ai.button_pressed = unit.ai; ai.disabled = not unit.included; row.add_child(ai)
			ai.set_meta("focus_id",id+":ai")
			ai.toggled.connect(func(on: bool) -> void: action_requested.emit({"type":"sortieAi","mech":id,"enabled":on}))
			for seat: Dictionary in unit.seats:
				var select := OptionButton.new(); select.clip_text = true; select.custom_minimum_size = Vector2(180,44); select.add_item(str(seat.id)+"：空位"); select.set_item_metadata(0,null)
				for person: Dictionary in seat.options:
					select.add_item(str(person.name)); select.set_item_metadata(select.item_count-1,person.id)
					if person.id == seat.person: select.select(select.item_count-1)
				select.disabled = not unit.included; row.add_child(select)
				select.set_meta("focus_id",id+":"+str(seat.id))
				var seat_id: String = seat.id
				select.item_selected.connect(func(index: int) -> void: action_requested.emit({"type":"sortieSeat","mech":id,"seat":seat_id,"person":select.get_item_metadata(index)}))
		var buttons := HFlowContainer.new(); add_child(buttons)
		for mode: String in ["command","auto"]:
			var b := W.button("親自指揮" if mode == "command" else "自動結算",func() -> void: action_requested.emit({"type":"sortieLaunch","mode":mode}))
			b.disabled = not str(draft.error).is_empty(); buttons.add_child(b)
		buttons.add_child(W.button("取消編成",func() -> void: action_requested.emit({"type":"sortieCancel"})))
	elif not report.is_empty():
		add_child(W.label(str(report.title),28)); add_child(W.label("%s · %s 回合" % [report.winnerText,report.rounds]))
		add_child(W.label("\n".join(report.lines)))
		add_child(W.button("返回艦隊",func() -> void: action_requested.emit({"type":"dismissReport"})))
	else:
		add_child(W.label("操作說明",28)); add_child(W.label("H 船艙 · G 世界圖 · C 契約 · R 名冊 · K 機體\nN 帳本 · T 市場 · Y 蝕曆 · E 到下個事件 · B 編成\n世界圖：方向鍵移動，Enter航向，滑輪縮放，拖曳平移。\n事件：數字選項。編成：Enter指揮、A自動、Esc取消。"))
		add_child(W.button("關閉",func() -> void: action_requested.emit({"type":"cancel"})))
	if not focus_id.is_empty():
		for node: Node in find_children("*","",true,false):
			if node is Control and str(node.get_meta("focus_id","")) == focus_id:
				if node is BaseButton and node.disabled: continue
				(node as Control).grab_focus(); break

func _submit_name() -> void:
	if naming != null and not naming.text.strip_edges().is_empty(): action_requested.emit({"type":"nameSubmit","name":naming.text.strip_edges()})
