extends RefCounted

static func label(text: String, font_size: int = 18) -> Label:
	var node := Label.new()
	node.text = text
	node.add_theme_font_size_override("font_size", font_size)
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return node

static func button(text: String, action: Callable, key: String = "") -> Button:
	var node := Button.new()
	node.text = text if key.is_empty() else "%s  [%s]" % [text, key]
	node.custom_minimum_size.y = 44
	node.focus_mode = Control.FOCUS_ALL
	node.pressed.connect(action)
	return node

static func panel(child: Control) -> PanelContainer:
	var node := PanelContainer.new()
	node.add_child(child)
	return node

static func clear(node: Node) -> void:
	for child: Node in node.get_children():
		node.remove_child(child)
		child.queue_free()
