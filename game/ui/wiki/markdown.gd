extends RefCounted
const W = preload("res://game/ui/shared/widgets.gd")
const Ast = preload("res://game/ui/wiki/markdown_ast.gd")
const Inline = preload("res://game/ui/wiki/markdown_inline.gd")

static func escape(text: String) -> String:
	return text.replace("[", "[lb]").replace("]", "[rb]").replace("[lb[rb]", "[lb]")

static func resolver(index: RefCounted, pack: String) -> Callable:
	return func(raw: String) -> Variant:
		var target: String = index.resolve(raw, pack)
		if target.is_empty():
			return null
		return {"raw": raw, "target": target, "label": index.entries[target].name, "field": "body"}

static func inline(text: String, index: RefCounted, pack: String, depth: int = 0) -> String:
	return bbcode(Inline.parse(text, resolver(index, pack), depth))

static func bbcode(nodes: Array) -> String:
	var output := ""
	for node: Dictionary in nodes:
		match node.t:
			"text": output += escape(node.v)
			"code": output += "[code]" + escape(node.v) + "[/code]"
			"br": output += "\n"
			"strong": output += "[b]" + bbcode(node.c) + "[/b]"
			"em": output += "[i]" + bbcode(node.c) + "[/i]"
			"link":
				var target: Variant = node.ref.get("target")
				output += "[url=" + str(target) + "]" + bbcode(node.c) + "[/url]" if target != null and not str(target).is_empty() else bbcode(node.c)
			"extlink": output += "[url=external:" + String(node.href).uri_encode() + "]" + bbcode(node.c) + "[/url]"
	return output

static func rich_nodes(parent: Node, nodes: Array, index: RefCounted, navigate: Callable, font_size: int = 18) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for role: String in ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size", "mono_font_size"]:
		label.add_theme_font_size_override(role, font_size)
	label.text = bbcode(nodes)
	label.meta_clicked.connect(func(meta: Variant) -> void:
		if index.entries.has(str(meta)):
			navigate.call({"v": "entry", "key": str(meta)})
		elif str(meta).begins_with("external:"):
			var url: String = str(meta).trim_prefix("external:").uri_decode()
			if RegEx.create_from_string(r"(?i)^https?://[^\s\x00-\x1f]+$").search(url) != null:
				navigate.call({"page": "external", "url": url}))
	parent.add_child(label)
	return label

static func rich(parent: Node, text: String, index: RefCounted, pack: String, navigate: Callable, font_size: int = 18) -> RichTextLabel:
	return rich_nodes(parent, Inline.parse(text, resolver(index, pack)), index, navigate, font_size)

static func cells(line: String) -> Array:
	return Ast.cells(line)

static func render(parent: Node, body: String, index: RefCounted, pack: String, navigate: Callable, depth: int = 0) -> void:
	render_blocks(parent, Ast.parse(body, resolver(index, pack)), index, navigate, depth)

static func render_blocks(parent: Node, nodes: Array, index: RefCounted, navigate: Callable, depth: int = 0) -> void:
	if depth >= 64:
		parent.add_child(W.label(Ast.plain_text(nodes)))
		return
	for node: Dictionary in nodes:
		match node.t:
			"h": rich_nodes(parent, node.c, index, navigate, maxi(18, 28 - mini(5, int(node.level)) * 2))
			"p": rich_nodes(parent, node.c, index, navigate)
			"hr": parent.add_child(HSeparator.new())
			"pre":
				var code: Label = W.label(node.v, 16)
				code.name = "CodeBlock"
				parent.add_child(W.panel(code))
			"quote":
				var box := VBoxContainer.new()
				box.name = "Quote"
				render_blocks(box, node.c, index, navigate, depth + 1)
				parent.add_child(W.panel(box))
			"ul", "ol":
				var list := VBoxContainer.new()
				list.name = "OrderedList" if node.t == "ol" else "UnorderedList"
				parent.add_child(list)
				for item_index: int in node.items.size():
					var row := HBoxContainer.new()
					list.add_child(row)
					var marker: Label = W.label(str(item_index + 1) + "." if node.t == "ol" else "•")
					marker.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
					marker.custom_minimum_size.x = 24
					row.add_child(marker)
					var content := VBoxContainer.new()
					content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
					row.add_child(content)
					render_blocks(content, node.items[item_index], index, navigate, depth + 1)
			"table":
				var table := GridContainer.new()
				table.name = "MarkdownTable"
				table.columns = maxi(1, node.head.size())
				parent.add_child(table)
				var rows: Array = [node.head] + node.rows
				for row_index: int in rows.size():
					for column: int in node.head.size():
						var label: RichTextLabel = rich_nodes(table, rows[row_index][column], index, navigate)
						if row_index == 0:
							label.text = "[b]" + label.text + "[/b]"
						var align: Variant = node.align[column]
						if align in ["center", "right"]:
							label.text = "[" + align + "]" + label.text + "[/" + align + "]"
