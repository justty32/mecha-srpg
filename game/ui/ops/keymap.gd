extends RefCounted

static func canonical(value: String) -> String:
	var text: String = value.replace("Arrow","")
	var bits: PackedStringArray = text.split("+")
	var key: String = bits[bits.size()-1].to_lower()
	if key == "esc": key = "escape"
	if value.ends_with("+"): key = "+"
	var prefix: String = ""
	for modifier: String in ["Ctrl","Alt","Shift","Meta"]:
		if modifier in bits: prefix += modifier.to_lower()+"+"
	return prefix+key

static func validate(bindings: Array) -> Array:
	var seen: Dictionary = {}; var errors: Array = []
	for binding: Dictionary in bindings:
		for key: String in binding.keys:
			var id: String = str(binding.get("context","prompt" if str(binding.action).begins_with("choose:") else "room"))+":"+canonical(key)
			if seen.has(id): errors.append("重複快捷鍵："+id)
			seen[id] = true
	return errors

static func merged(world: RefCounted) -> Dictionary:
	var bindings: Array = []
	for map: Dictionary in world.all("keymap"): bindings.append_array(map.bindings)
	var defaults: Dictionary = load("res://game/platform/content_files.gd").read_json("res://assets/ui/ops-keymap.json")
	if not defaults.ok: return defaults
	bindings.append_array(defaults.value.bindings)
	var errors: Array = validate(bindings)
	return {"ok":true,"value":bindings} if errors.is_empty() else {"ok":false,"error":"\n".join(errors)}

static func action_key(a: Dictionary) -> String:
	match a.type:
		"cmd": return "go:"+str(a.cmd.room) if a.cmd.v == "go" else "choose:"+str(a.cmd.choice) if a.cmd.v == "choose" else str(a.cmd.v)
		"tab": return "tab:"+str(a.tab)
		"advance": return "wait" if a.until == "day" else "advance:event"
		"sortieLaunch": return "sortieLaunch:"+str(a.mode)
	return str(a.type)

static func resolve(c: RefCounted, event: InputEventKey) -> Dictionary:
	if not event.pressed or event.echo: return {}
	var key: String = OS.get_keycode_string(event.keycode)
	var mods: String = ("Ctrl+" if event.ctrl_pressed else "")+("Alt+" if event.alt_pressed else "")+("Shift+" if event.shift_pressed else "")+("Meta+" if event.meta_pressed else "")
	var normalized: String = canonical(mods+key)
	var snap: Dictionary = c.snapshot()
	var context: String = "prompt" if not snap.prompt.is_empty() else "overlay" if snap.help or not snap.report.is_empty() else "sortie" if not snap.draft.is_empty() else "map" if snap.tab == "world" else "room"
	for binding: Dictionary in c.bindings:
		if binding.get("context","prompt" if str(binding.action).begins_with("choose:") else "room") != context: continue
		if not binding.keys.any(func(k: String) -> bool: return canonical(k) == normalized): continue
		var action: String = binding.action
		if context == "map": return _map(c,action,snap.world)
		if action in ["cancel","sortieCancel","toggleHelp"]: return {"type":action}
		if context == "prompt":
			for choice: Dictionary in snap.prompt.choices:
				if action == "choose:"+str(choice.n) and not choice.has("disabled"): return {"type":"cmd","cmd":{"v":"choose","choice":choice.n}}
			return {}
		if context == "sortie" and action.begins_with("sortieLaunch:"):
			return {"type":"sortieLaunch","mode":action.get_slice(":",1)} if str(snap.draft.error).is_empty() else {}
		if context != "room": return {}
		if action.begins_with("tab:"): return {"type":"tab","tab":action.get_slice(":",1)}
		if action == "advance:event": return {"type":"advance","until":"event"}
		if action == "wait": return {"type":"advance","until":"day"}
		if action == "sortieOpen": return snap.sortieButton.action.duplicate(true) if str(snap.sortieButton.disabled).is_empty() else {}
		var candidates: Array = []
		if snap.tab == "contracts" and action in ["accept","drop","sail"]:
			for row: Dictionary in snap.rows:
				if row.id == c.ui.contract: candidates = row.buttons
		else:
			for button: Dictionary in snap.roomButtons: candidates.append({"action":{"type":"cmd","cmd":button.cmd},"disabled":button.get("disabled","")})
		for button: Dictionary in candidates:
			if action_key(button.action) == action and str(button.get("disabled","")).is_empty(): return button.action.duplicate(true)
	return {}

static func _map(c: RefCounted, action: String, data: Dictionary) -> Dictionary:
	for button: Dictionary in data.buttons:
		if action_key(button.action) == action: return button.action.duplicate(true) if str(button.disabled).is_empty() else {}
	if action == "mapDockDrift":
		var dock: Dictionary = data.buttons[1]
		var selected: Dictionary = data.buttons[2] if str(dock.disabled) in ["not-at-place","不在地點範圍內","此格沒有可停泊的地點"] else dock
		return selected.action.duplicate(true) if str(selected.disabled).is_empty() else {}
	var kind: String = action.get_slice(":",0); var value: String = action.get_slice(":",1)
	if kind in ["mapMove","mapScroll"]: return {"type":kind,"dx":int(value.get_slice(",",0)),"dy":int(value.get_slice(",",1))}
	if kind in ["mapZoom","mapNext"]: return {"type":kind,"dir":int(value)}
	if action in ["mapMinimap","mapCancel","mapCenter","mapLayers","mapMaps"]: return {"type":action}
	return {}
