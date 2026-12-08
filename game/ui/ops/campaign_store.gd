extends RefCounted
var path: String

func _init(file_path: String = "user://campaign-save.json") -> void:
	path = file_path

func save(controller: RefCounted) -> Dictionary:
	var encoded: Dictionary = controller.serialize()
	if not encoded.ok: return encoded
	var requested: Dictionary = controller._execute({"v":"save"})
	if not requested.result.ok: return requested.result
	encoded = controller.serialize()
	if not encoded.ok: return encoded
	var file := FileAccess.open(path,FileAccess.WRITE)
	if file == null: return {"ok":false,"error":"無法存檔："+error_string(FileAccess.get_open_error())}
	file.store_string(encoded.value)
	var error: Error = file.get_error(); file.close()
	return {"ok":true} if error == OK else {"ok":false,"error":"無法存檔："+error_string(error)}

func restore(controller: RefCounted) -> Dictionary:
	if not FileAccess.file_exists(path): return {"ok":false,"error":"沒有存檔"}
	var file := FileAccess.open(path,FileAccess.READ)
	if file == null: return {"ok":false,"error":"無法讀檔："+error_string(FileAccess.get_open_error())}
	var source: String = file.get_as_text(); file.close()
	return controller.import_save(source)
