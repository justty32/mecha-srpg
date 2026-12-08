extends RefCounted

static func resolve(event: InputEventKey, map: Dictionary = {}) -> Dictionary:
	if not event.pressed or event.echo or event.meta_pressed:
		return {}
	var code: int = event.keycode if event.keycode != 0 else event.physical_keycode
	var key: String = {KEY_UP:"ArrowUp", KEY_DOWN:"ArrowDown", KEY_LEFT:"ArrowLeft", KEY_RIGHT:"ArrowRight", KEY_SPACE:" ", KEY_ESCAPE:"Escape", KEY_ENTER:"Enter", KEY_TAB:"Tab"}.get(code, OS.get_keycode_string(code))
	if event.unicode >= 32 and event.unicode < 0x110000: key = String.chr(event.unicode)
	return resolve_key(default_map() if map.is_empty() else map, {"key": key, "shiftKey": event.shift_pressed, "ctrlKey": event.ctrl_pressed, "altKey": event.alt_pressed})

static func default_map() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/ui/battle-keymap.json"))
	return parsed if parsed is Dictionary else {}

static func normalize_key(input: Dictionary) -> String:
	var key: String = input.get("key", "")
	if key.length() == 1: key = key.to_lower()
	return ("Ctrl+" if input.get("ctrlKey", false) else "") + ("Alt+" if input.get("altKey", false) else "") + ("Shift+" if input.get("shiftKey", false) else "") + key

static func canonical(binding: String) -> String:
	var plus: bool = binding.ends_with("+")
	var parts: PackedStringArray = (binding.left(-1) if plus else binding).split("+")
	var key: String = "+" if plus else parts[-1]
	if not plus: parts.remove_at(parts.size() - 1)
	return normalize_key({"key": key, "ctrlKey": "Ctrl" in parts, "altKey": "Alt" in parts, "shiftKey": "Shift" in parts})

static func parse_action(action: String) -> Dictionary:
	var parts: PackedStringArray = action.split(":")
	if parts.size() > 2: return {}
	var type: String = parts[0]
	var value: String = parts[1] if parts.size() == 2 else ""
	if type == "nav": return {"type": "navigate", "page": value} if value in ["battle", "wiki", "ops"] else {}
	if type in ["cursor", "scroll"]:
		if RegEx.create_from_string("^-?[0-9]+,-?[0-9]+$").search(value) == null: return {}
		var numbers: PackedStringArray = value.split(",")
		return {"type": type, "dx": int(numbers[0]), "dy": int(numbers[1])}
	if type == "abilitySlot": return {"type": type, "n": int(value)} if value.length() == 1 and value in ["1","2","3","4","5","6","7","8","9"] else {}
	if type == "zoom": return {"type": type, "dir": int(value)} if value in ["-1", "0", "1"] else {}
	if parts.size() == 2: return {}
	return {"type": type} if type in ["confirm", "cancel", "nextUnit", "centerActive", "beginMove", "standby", "defer", "skip", "step", "cycleAnim", "endTurn", "eject", "retreat", "toggleHelp"] else {}

static func resolve_key(map: Dictionary, input: Dictionary) -> Dictionary:
	var key: String = normalize_key(input)
	for binding: Dictionary in map.get("bindings", []):
		for candidate: String in binding["keys"]:
			if canonical(candidate) == key: return parse_action(binding.action)
	return {}

static func validate_keymap(map: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	var used: Dictionary = {}
	if map.get("version") != 1: errors.append("不支援的鍵位版本")
	for binding: Dictionary in map.get("bindings", []):
		if parse_action(binding.action).is_empty(): errors.append("未知操作：" + binding.action)
		for key: String in binding["keys"]:
			var normalized: String = canonical(key)
			if used.has(normalized): errors.append("重複快捷鍵：" + normalized)
			used[normalized] = true
	return errors

static func key_label(map: Dictionary, action: String) -> String:
	for binding: Dictionary in map.get("bindings", []):
		if binding.action != action or binding["keys"].is_empty(): continue
		var key: String = binding["keys"][0]
		if key == "+": return "+"
		return canonical(key).replace("Shift+", "⇧").replace("Escape", "Esc").replace("ArrowUp", "↑").replace("ArrowDown", "↓").replace("ArrowLeft", "←").replace("ArrowRight", "→").to_upper()
	return ""

static func help_text(map: Dictionary = {}) -> String:
	if not map.is_empty():
		var lines: Array[String] = []
		for binding: Dictionary in map.get("bindings", []): lines.append("%s：%s" % [binding.label, "／".join(binding["keys"])])
		return "\n".join(lines)
	return "方向鍵：移動游標　Shift＋方向鍵：捲動\nM 移動　1–9 能力／部位　Enter 確認　Esc 取消／跳過\nW 待機　D 延後　E 結束回合（再次確認）　K 跳過\n＋／－ 縮放　0 貼合　C 回到行動單位　Tab 下一我方\nA 動畫切換　Shift＋X 棄機　Shift＋R 撤離　F1 百科"
