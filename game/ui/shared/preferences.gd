extends RefCounted

signal changed

var scope: String
var _read: Callable
var _write: Callable
var _data: Dictionary = {"battle": {"recent": [], "favorites": []}, "ops": {"recent": [], "favorites": []}}

func _init(selected_scope: String = "battle", reader: Callable = Callable(), writer: Callable = Callable()) -> void:
	scope = selected_scope
	_read = reader
	_write = writer
	var disk: Variant = _read.call() if _read.is_valid() else null
	if disk is Dictionary and disk.get("version") == 1:
		for key: String in ["battle", "ops"]:
			_data[key] = clean(key, disk.get(key))

static func allowed(selected_scope: String, id: String) -> bool:
	if selected_scope == "battle":
		if id in ["move", "standby", "defer", "end"]:
			return true
		return RegEx.create_from_string("^ability:[a-zA-Z0-9_./:-]{1,200}$").search(id) != null
	return id in ["map:center", "map:layers", "map:maps"] or (id.begins_with("tab:") and id.substr(4) in ["ship", "world", "contracts", "roster", "mechs", "ledger", "market", "calendar"])

static func clean(selected_scope: String, value: Variant) -> Dictionary:
	var output: Dictionary = {"recent": [], "favorites": []}
	if not value is Dictionary:
		return output
	for key: String in output:
		var limit: int = 6 if key == "recent" else 8
		var incoming: Variant = value.get(key)
		if not incoming is Array:
			continue
		for id: Variant in incoming:
			if id is String and allowed(selected_scope, id) and id not in output[key] and output[key].size() < limit:
				output[key].append(id)
	return output

func snapshot() -> Dictionary:
	return _data[scope].duplicate(true)

func record(id: String) -> void:
	if not allowed(scope, id):
		return
	var recent: Array = _data[scope].recent
	recent.erase(id)
	recent.push_front(id)
	_data[scope].recent = recent.slice(0, 6)
	_save()

func toggle_pin(id: String) -> String:
	if not allowed(scope, id):
		return "invalid"
	var favorites: Array = _data[scope].favorites
	if id in favorites:
		favorites.erase(id)
		_save()
		return "removed"
	if favorites.size() >= 8:
		return "full"
	favorites.append(id)
	_save()
	return "added"

func _save() -> void:
	var other: String = "ops" if scope == "battle" else "battle"
	var disk: Variant = _read.call() if _read.is_valid() else null
	if disk is Dictionary and disk.get("version") == 1:
		_data[other] = clean(other, disk.get(other))
	var output: Dictionary = _data.duplicate(true)
	output["version"] = 1
	if _write.is_valid():
		_write.call(output)
	changed.emit()
