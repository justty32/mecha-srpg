extends RefCounted

static func normalize(event: InputEventKey) -> String:
	var code: Key = event.keycode
	var text: String = OS.get_keycode_string(code)
	if code == KEY_SLASH:
		text = "?" if event.shift_pressed else "/"
	elif code == KEY_QUESTION:
		text = "?"
	elif text.length() == 1:
		text = text.to_lower()
	return ("Ctrl+" if event.ctrl_pressed else "") + ("Alt+" if event.alt_pressed else "") + ("Shift+" if event.shift_pressed else "") + text

static func resolve(event: InputEventKey, data: Dictionary) -> String:
	if event.meta_pressed:
		return ""
	var normalized: String = normalize(event)
	for row: Dictionary in data.get("bindings", []):
		if normalized in row.get("keys", []):
			return row.action
	return ""

static func hints(data: Dictionary) -> String:
	var rows: Array = []
	for row: Dictionary in data.get("bindings", []):
		rows.append("／".join(row["keys"]) + "　" + row.label)
	return "　 ·　 ".join(rows)

