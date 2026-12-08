extends VBoxContainer
const W = preload("res://game/ui/shared/widgets.gd")
const Preferences = preload("res://game/ui/shared/preferences.gd")
const Storage = preload("res://game/ui/shared/storage.gd")
signal action_requested(action: Dictionary)
var preferences: RefCounted
var _storage: RefCounted
var _buttons: Dictionary = {}
var _pins: Dictionary = {}
var _heading: Label
var _open: bool = false
var _catalog: HFlowContainer
var _locked: bool = false
var _world_active: bool = false

func _ready() -> void:
	_storage = Storage.new()
	preferences = Preferences.new("ops",_storage.read_value,_storage.write_value)
	add_child(W.button("操作捷徑 · 我的最愛／最近使用",func() -> void: _open = not _open; _catalog.visible = _open; _heading.visible = _open))
	_heading = W.label("",14); _heading.visible = false; add_child(_heading)
	_catalog = HFlowContainer.new(); _catalog.visible = false; add_child(_catalog)
	var tabs: Array = ["ship","world","contracts","roster","mechs","ledger","market","calendar","map:center","map:layers","map:maps"]
	var titles: Array = ["船艙","世界圖","契約","名冊","機體","帳本","市場","蝕曆","置中艦隊","圖層","切圖"]
	for i: int in tabs.size():
		var id: String = str(tabs[i]) if str(tabs[i]).begins_with("map:") else "tab:"+str(tabs[i]); var tab: String = tabs[i]
		var row := HBoxContainer.new(); _catalog.add_child(row)
		var b := W.button(titles[i],func() -> void:
			if not _buttons[id].disabled:
				action_requested.emit({"type":{"map:center":"mapCenter","map:layers":"mapLayers","map:maps":"mapMaps"}[id]} if id.begins_with("map:") else {"type":"tab","tab":tab})
				preferences.record(id); refresh(_locked,_world_active))
		row.add_child(b); _buttons[id] = b
		var pin := W.button("☆",func() -> void: preferences.toggle_pin(id); refresh(_locked,_world_active)); row.add_child(pin); _pins[id] = pin
	refresh(false)

func refresh(locked: bool, world_active: bool = false) -> void:
	if preferences == null: return
	_locked = locked; _world_active = world_active
	var values: Dictionary = preferences.snapshot()
	_heading.text = "最愛 %d / 8 · 最近 %d / 6" % [values.favorites.size(),values.recent.size()]
	for id: String in _buttons:
		_buttons[id].disabled = locked or id.begins_with("map:") and not world_active
		_pins[id].text = "★" if id in values.favorites else "☆"
		_buttons[id].tooltip_text = "我的最愛" if id in values.favorites else "最近使用" if id in values.recent else "切換分頁"
