extends RefCounted
const W = preload("res://game/ui/shared/widgets.gd")

static func build_save(page: Control) -> void:
	page._save_panel = VBoxContainer.new(); page._save_panel.visible = false; page._body.add_child(page._save_panel)
	page._save_panel.add_child(W.label("戰役 JSON 匯入／匯出",24))
	page._save_text = TextEdit.new(); page._save_text.custom_minimum_size.y = 180; page._save_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY; page._save_panel.add_child(page._save_text)
	var actions := HFlowContainer.new(); page._save_panel.add_child(actions)
	actions.add_child(W.button("儲存本機戰役",func() -> void:
		var result: Dictionary = page._store.save(page.controller)
		if result.ok: page.refresh()
		page._message.text = "已存檔" if result.ok else str(result.error)))
	actions.add_child(W.button("讀取本機戰役",func() -> void:
		var result: Dictionary = page._store.restore(page.controller)
		if result.ok: page.refresh()
		page._message.text = "已讀檔" if result.ok else str(result.error)))
	actions.add_child(W.button("匯出到文字框",page._export_save))
	actions.add_child(W.button("匯入文字框",func() -> void:
		var result: Dictionary = page.controller.import_save(page._save_text.text)
		if result.ok: page.refresh()
		page._message.text = "匯入成功" if result.ok else str(result.error)))
	actions.add_child(W.button("關閉",func() -> void: page._save_panel.hide()))

static func update_world(page: Control, data: Dictionary) -> void:
	page._grid.set_map(Vector2i(int(data.width),int(data.height)),data.cells)
	page._grid.region_labels = data.get("regionLabels",[]); page._grid.minimap = data.get("minimap",{}); page._grid.show_minimap = data.get("showMinimap",true)
	if page._world_tools.get_child_count() == 0:
		var maps := OptionButton.new(); maps.clip_text = true; maps.custom_minimum_size = Vector2(160,44)
		for map: Dictionary in data.maps: maps.add_item(map.name); maps.set_item_metadata(maps.item_count-1,map.id)
		maps.item_selected.connect(func(i: int) -> void: page.send({"type":"mapSwitch","id":maps.get_item_metadata(i)})); page._world_tools.add_child(maps)
		for layer: String in data.layers:
			var check := CheckButton.new(); check.text = {"terrain":"地形","blight":"蝕域","places":"地點","actors":"隊伍","path":"航線","region":"區域","fog":"迷霧","sight":"視野","territory":"領地"}[layer]; check.button_pressed = data.layers[layer]
			check.custom_minimum_size.y = 44
			check.visible = page._layers_open
			check.toggled.connect(func(on: bool) -> void: page.send({"type":"mapLayer","layer":layer,"enabled":on})); page._world_tools.add_child(check)
		page._world_tools.add_child(W.button("＋",func() -> void: page._grid.zoom_step(1)))
		page._world_tools.add_child(W.button("－",func() -> void: page._grid.zoom_step(-1)))
		page._world_tools.add_child(W.button("適合視窗",func() -> void: page._grid.fit_map()))
		page._world_tools.add_child(W.button("置中艦隊",func() -> void: page.send({"type":"mapCenter"})))
		page._world_tools.add_child(W.button("全圖導覽",func() -> void: page.send({"type":"mapMinimap"})))
		page._world_tools.add_child(W.button("圖層",func() -> void: page.send({"type":"mapLayers"})))
	if page._grid.origin == Vector2i.ZERO and not page.controller.ui.get("map_centered",false):
		page._grid.pan_to(Vector2i(maxi(0,int(page.controller.ui.map.cursor.x)-8),maxi(0,int(page.controller.ui.map.cursor.y)-5))); page.controller.ui["map_centered"] = true

static func update_detail(page: Control, data: Dictionary, world: bool) -> void:
	var signature: String = str(data)
	if page._detail.get_meta("signature","") == signature: return
	page._detail.set_meta("signature",signature); W.clear(page._detail)
	page._detail.add_child(W.label("航行詳情" if world else str(data.get("title","選擇項目查看詳情")),24))
	page._detail.add_child(W.label("\n".join(data.get("detail",[]) if world else data.get("lines",[]))))
	for value: Dictionary in data.get("buttons",[]):
		var action: Dictionary = value.action
		var b := W.button(str(value.label),func() -> void: page.send(action)); b.clip_text = true; b.disabled = not str(value.get("disabled","")).is_empty(); b.tooltip_text = str(value.label)+" · "+str(value.get("disabled","")); page._detail.add_child(b)
		if b.disabled: page._detail.add_child(W.label(str(value.disabled),14))
	# 窄屏右欄隱藏時，世界操作仍在主區可用。
	if world:
		var row: Dictionary = {"id":"world-detail","title":"航行詳情","lines":data.get("detail",[]),"buttons":data.get("buttons",[])}
		page._list.reconcile([row]); page._scroll.visible = page.size.x < 960

static func open_battle(page: Control) -> void:
	var scene: PackedScene = load("res://scenes/battle/page.tscn")
	if scene == null: page._message.text = "戰鬥畫面無法載入"; return
	page._battle_page = scene.instantiate(); page._battle_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var battle_context: Dictionary = {"session":page.controller.live.session,"db":page.controller.db,"title":page.controller.live.title,"spectate":page.controller.spectate}
	if page._context.has("animation"): battle_context["animation"] = page._context.animation
	page._battle_page.configure(battle_context)
	page._battle_host.add_child(page._battle_page)
	page._return_button = W.button("返回營運（請先完成戰鬥）",page.complete_battle); page._return_button.disabled = true; page._battle_host.add_child(page._return_button)
	page._return_button.tooltip_text = "戰鬥尚未分出勝負，完成後才能登錄戰果。"
	page._battle_page.battle_finished.connect(func(_result: Variant) -> void: page._return_button.disabled = false; page._return_button.text = "登錄戰果並返回營運")
	if page.controller.live.session.outcome() != null: page._return_button.disabled = false; page._return_button.text = "登錄戰果並返回營運"
	page._outer.hide(); page._battle_host.show()
