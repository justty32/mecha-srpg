extends RefCounted

const Keys = preload("res://game/ui/battle/keys.gd")

static func run(t: Variant) -> void:
	var map: Dictionary = Keys.default_map()
	t.eq(Keys.validate_keymap(map), [], "default portable keymap valid")
	t.eq(Keys.normalize_key({"key": "X", "shiftKey": true, "altKey": true, "ctrlKey": true}), "Ctrl+Alt+Shift+x", "modifier canonical order")
	t.eq(Keys.normalize_key({"key": "ArrowUp", "shiftKey": true}), "Shift+ArrowUp", "arrow canonical")
	for input: Dictionary in [{"key": "+"}, {"key": "+", "shiftKey": true}, {"key": "="}]:
		t.eq(Keys.resolve_key(map, input), {"type": "zoom", "dir": 1}, "all plus aliases")
	t.eq(Keys.resolve_key(map, {"key": "e"}), {"type": "endTurn"}, "E key")
	t.eq(Keys.resolve_key(map, {"key": "1"}), {"type": "abilitySlot", "n": 1}, "number key")
	t.eq(Keys.resolve_key(map, {"key": "ArrowUp", "shiftKey": true}), {"type": "scroll", "dx": 0, "dy": -10}, "shift arrow scroll")
	t.eq(Keys.resolve_key(map, {"key": "Escape"}), {"type": "cancel"}, "escape cancel")
	t.eq(Keys.resolve_key(map, {"key": "F12"}), {}, "unbound null action")
	t.eq(Keys.key_label(map, "endTurn"), "E", "E label")
	var bad: Dictionary = map.duplicate(true)
	bad.bindings.append({"action": "nonsense", "keys": ["E"], "label": "錯誤"})
	t.eq(Keys.validate_keymap(bad).size(), 2, "validator detects unknown and duplicate (negative input)")
	t.eq(Keys.parse_action("cursor:NaN,1"), {}, "reject NaN vector")
	t.eq(Keys.parse_action("abilitySlot:10"), {}, "reject invalid slot")
	t.eq(Keys.parse_action("endTurn:ignored"), {}, "reject extra action data")
	t.eq(Keys.parse_action("zoom:2"), {}, "reject invalid zoom")
	t.eq(Keys.resolve_key(map, {"key": "F1"}), {"type": "navigate", "page": "wiki"}, "wiki navigation")
	t.eq(Keys.resolve_key(map, {"key": "w"}), {"type": "standby"}, "W standby")
	t.eq(Keys.resolve_key(map, {"key": "w", "shiftKey": true}), {"type": "navigate", "page": "wiki"}, "shift W wiki")
