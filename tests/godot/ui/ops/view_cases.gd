extends RefCounted

static func run(t: SceneTree) -> void:
	var rows: VBoxContainer = load("res://game/ui/ops/rows.gd").new(); t.root.add_child(rows)
	var values: Array = [{"id":"a","title":"這是一段驗證長中文自動換行的正式契約閱讀標題","lines":["第2日到期"],"buttons":[]},{"id":"h","title":"歷史契約","lines":["已過期"],"buttons":[],"history":true}]
	rows.reconcile(values); await t.process_frame
	var heading: Button = rows.cards.a.get_child(0).get_node("Heading"); heading.grab_focus()
	values[0].lines = ["第3日到期"]; rows.reconcile(values)
	t.check(rows.cards.a.get_child(0).get_node("Heading") == heading and heading.has_focus(),"view row update retains node and focus")
	t.check(not rows.cards.h.visible,"view history initially collapsed")
	rows._history.pressed.emit(); t.check(rows.cards.h.visible,"view native history Button expands")
	var old: Button = rows.cards.h.get_child(0).get_node("Heading"); old.grab_focus()
	rows._history.pressed.emit(); t.check(rows._history.has_focus(),"view collapsing history restores visible focus")
	rows._history.pressed.emit(); old.grab_focus(); rows.reconcile([values[0]])
	t.check(heading.has_focus(),"view removed row chooses visible fallback")
	rows.queue_free(); await t.process_frame
	var overlay: VBoxContainer = load("res://game/ui/ops/overlays.gd").new(); t.root.add_child(overlay)
	var actions: Array = []; overlay.action_requested.connect(func(a: Dictionary) -> void: actions.append(a))
	var snapshot: Dictionary = {"prompt":{"text":"命名事件","choices":[{"n":1,"text":"保留名稱"},{"n":2,"text":"不可用","disabled":"現金不足"}],"naming":true},"draft":{},"report":{},"help":false}
	overlay.refresh(snapshot)
	t.check(overlay.get_child(2).disabled and overlay.get_child(2).tooltip_text == "現金不足","view prompt disabled choice preserves reason")
	overlay.naming.text = " 白鴉 "; overlay.naming.text_submitted.emit(overlay.naming.text)
	t.check(actions == [{"type":"nameSubmit","name":"白鴉"}],"view naming native Enter signal trims and dispatches")
	var input: LineEdit = overlay.naming; input.grab_focus(); input.caret_column = 2; overlay.refresh(snapshot)
	t.check(overlay.naming == input and input.has_focus() and input.caret_column == 2,"view unchanged prompt retains edit node and caret")
	overlay.queue_free(); await t.process_frame
