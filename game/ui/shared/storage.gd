extends RefCounted

var path: String
var last_error: String = ""

func _init(file_path: String = "user://ui-preferences.json") -> void:
	path = file_path

func read_value() -> Variant:
	last_error = ""
	if not FileAccess.file_exists(path):
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		last_error = "無法讀取檔案：" + error_string(FileAccess.get_open_error())
		return null
	var source: String = file.get_as_text()
	file.close()
	var json := JSON.new()
	var error: Error = json.parse(source)
	if error != OK:
		last_error = "JSON格式錯誤：" + json.get_error_message()
		return null
	return json.data

func write_value(value: Variant) -> bool:
	last_error = ""
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		last_error = "無法儲存檔案：" + error_string(FileAccess.get_open_error())
		return false
	file.store_string(JSON.stringify(value))
	var error: Error = file.get_error()
	file.close()
	if error != OK:
		last_error = "檔案寫入失敗：" + error_string(error)
	return error == OK
