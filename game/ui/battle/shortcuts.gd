extends VBoxContainer

const Preferences = preload("res://game/ui/shared/preferences.gd")
const Storage = preload("res://game/ui/shared/storage.gd")
const Widgets = preload("res://game/ui/shared/widgets.gd")

signal activated(action: Dictionary)
var storage: Variant
var store: Variant
var snapshot: Dictionary = {}
var rows: Dictionary = {}
var status: Label
var snapshot_provider: Callable

func _ready() -> void:
	storage = Storage.new()
	store = Preferences.new("battle", storage.read_value, storage.write_value)
	status = Widgets.label("", 14)
	add_child(status)

static func catalog(s: Dictionary) -> Array:
	var out: Array = []
	var blocked: bool = s.busy != null or s.confirm != null or s.showHelp or s.mode.kind == "part"
	for option: Dictionary in s.commands:
		var id: String = option.id
		var action: Dictionary = option.action
		if not Preferences.allowed("battle", id): continue
		var valid: bool = (id == "move" and action.type == "beginMove") or (id == "standby" and action.type == "standby") or (id == "defer" and action.type == "defer") or (id == "end" and action.type == "endTurn") or (id.begins_with("ability:") and action.type == "beginAbility" and id == "ability:" + action.ability)
		if not valid: continue
		var entry: Dictionary = option.duplicate(true)
		if blocked:
			entry.enabled = false
			entry.reason = "先完成目前操作或關閉說明"
		out.append(entry)
	return out

func record(action: Dictionary) -> void:
	var options: Array = catalog(snapshot)
	if action.type == "abilitySlot":
		options = options.filter(func(o: Dictionary) -> bool: return o.action.type == "beginAbility")
		if action.n > 0 and action.n <= options.size() and options[action.n - 1].enabled: store.record(options[action.n - 1].id)
		return
	for option: Dictionary in options:
		if option.enabled and option.action == action:
			store.record(option.id)
			return

func refresh(s: Dictionary) -> void:
	if store == null: return
	snapshot = s
	var options: Array = catalog(s)
	var live: Dictionary = {}
	for option: Dictionary in options: live[option.id] = option
	var preferences: Dictionary = store.snapshot()
	var ids: Array = preferences.favorites + preferences.recent
	for option: Dictionary in options:
		if option.id not in ids: ids.append(option.id)
	var active: Dictionary = {}
	for id: String in ids:
		if active.has(id): continue
		active[id] = true
		if not rows.has(id):
			var row := HBoxContainer.new()
			var button := Widgets.button("", _activate.bind(id))
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var pin := Widgets.button("☆", _pin.bind(id))
			row.add_child(button)
			row.add_child(pin)
			add_child(row)
			rows[id] = {"row": row, "button": button, "pin": pin}
		var option: Dictionary = live.get(id, {"label": id, "enabled": false, "reason": "目前無此操作"})
		rows[id].row.visible = true
		rows[id].button.text = option.label + (" · 最近" if id in preferences.recent else "")
		rows[id].button.disabled = not option.enabled
		rows[id].button.tooltip_text = option.reason
		rows[id].pin.text = "★" if id in preferences.favorites else "☆"
	for id: String in rows: rows[id].row.visible = active.has(id)
	status.text = storage.last_error

func _activate(id: String) -> void:
	var current: Dictionary = snapshot_provider.call() if snapshot_provider.is_valid() else snapshot
	for option: Dictionary in catalog(current):
		if option.id == id and option.enabled:
			activated.emit(option.action)
			return

func _pin(id: String) -> void:
	var reply: String = store.toggle_pin(id)
	refresh(snapshot)
	if reply == "full": status.text = "我的最愛已滿 8 項，請先取消其他釘選。"
