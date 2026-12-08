extends RefCounted
const Details = preload("res://game/ui/battle/details.gd")
const Keys = preload("res://game/ui/battle/keys.gd")

static func run(page: Variant) -> void:
	if not page.is_node_ready(): return
	if page.controller == null:
		page.status.text = page.context.get("error", "未提供戰鬥資料")
		return
	if page.ai_flow != null and page.ai_flow.busy_view():
		page.status.text = page.ai_flow.status()
		return
	var s: Dictionary = page.controller.snapshot()
	apply(page, s)
	_after_present(page, s)

static func apply(page: Variant, s: Dictionary) -> void:
	if not page.is_node_ready(): return
	page._updating = true
	page.last_snapshot = s
	page._presentation_rect = Rect2i(s.viewport.x, s.viewport.y, s.viewport.w, s.viewport.h)
	page.header.text = "%s · 第 %s 輪%s" % [s.title, s.round, "／%s" % s.maxRounds if s.maxRounds != null else ""]
	page.mission.text = Details.mission_text(s.mission)
	page.status.text = s.error if not s.error.is_empty() else (s.message if not s.message.is_empty() else ("AI 行動中：%s" % s.busy.name if s.busy != null else "我方行動 · 選取可達格移動或選能力"))
	page._sync_buttons(page.command_column, page.buttons, s.commands)
	page.shortcuts.refresh(s)
	page._sync_buttons(page.quick_column, page.quick_buttons, s.quickMenu.options if s.quickMenu != null else [])
	page.confirm_label.text = s.confirm.text if s.confirm != null else ""
	page.confirm_row.visible = s.confirm != null
	var parts: Array = []
	if s.mode.kind == "part":
		for option: Dictionary in s.mode.options:
			parts.append({"id": str(option.n), "label": "%s. %s\n%s" % [option.n, option.label, Details.part_text(option)], "action": {"type": "pickPart", "n": option.n}, "enabled": option.enabled, "reason": option.reason, "tooltip": Details.part_text(option), "key": str(option.n)})
	page._sync_buttons(page.part_column, page.part_buttons, parts)
	page.unit_details.text = Details.unit_text(s.partsUnit)
	page.inspect.text = "游標 %s,%s · %s\n%s" % [s.inspect.x, s.inspect.y, s.inspect.terrainName, s.inspect.terrainNote]
	if s.inspect.has("feature"): page.inspect.text += "\n地物 %s／%s" % [s.inspect.feature.hp, s.inspect.feature.max]
	for object: Dictionary in s.inspect.objects: page.inspect.text += "\n回收物：" + object.name + " · " + object.note
	if s.inspect.has("exitNote"): page.inspect.text += "\n" + s.inspect.exitNote
	page.outcome.text = s.outcome.text if s.outcome != null else ""
	page.help.visible = s.showHelp; page.help.text = Keys.help_text(page.controller.keymap)
	page.grid.set_map(Vector2i(s.map.width, s.map.height), s.cells)
	page.grid.pan_to(Vector2i(s.viewport.x, s.viewport.y))
	page.effects.present(s.fx, page.animation.selected)
	var lines: Array = []
	for line: Dictionary in s.log:
		lines.append({"id": str(line.seq), "label": line.text, "action": {"type": "focusLog", "seq": line.seq}, "enabled": line.at != null, "reason": "", "tooltip": "聚焦記錄位置", "key": ""})
	page._sync_buttons(page.log_list, page.log_buttons, lines)
	page._updating = false

static func _after_present(page: Variant, s: Dictionary) -> void:
	if s.outcome != null and not page._finished:
		var result: Variant = page.controller.session.inner.result()
		if result is Dictionary and not result.has("error"):
			page._finished = true
			page.battle_finished.emit(result)
	if s.busy != null and page.is_visible_in_tree() and page._timer.is_stopped() and (page.ai_flow == null or page.ai_flow.schedule_allowed()): page._timer.start([0.35, 0.12, 0.001][page.animation.selected])
