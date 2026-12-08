extends RefCounted

const Inline = preload("res://game/ui/wiki/markdown_inline.gd")
const HEADING := r"^( {0,3})(#{1,6})(?:[ \t]+|$)(.*)$"
const FENCE := r"^ {0,3}(`{3,})[^`]*$"
const RULE := r"^ {0,3}(?:-{3,}|\*{3,})[ \t]*$"
const QUOTE := r"^ {0,3}>[ \t]?"
const ITEM := r"^( *)([-+*]|\d+\.)(?:[ \t]+(.*)|$)"

static func hit(pattern: String, value: String) -> RegExMatch:
	return Inline.regex(pattern).search(value)

static func parse(source: String, resolver: Callable = Callable()) -> Array:
	return blocks(Array(source.replace("\r\n", "\n").replace("\r", "\n").split("\n")), resolver)

static func cells(line: String) -> Array:
	var input: String = line.strip_edges()
	var result: Array = []
	var value := ""
	var code := false
	var i: int = 0
	while i < input.length():
		var ch: String = input[i]
		if ch == "\\" and i + 1 < input.length():
			i += 1
			value += ch + input[i]
		elif ch == "`":
			code = not code
			value += ch
		elif ch == "|" and not code:
			result.append(value.strip_edges())
			value = ""
		else:
			value += ch
		i += 1
	result.append(value.strip_edges())
	if input.begins_with("|"):
		result.pop_front()
	if input.ends_with("|") and not result.is_empty() and result[-1] == "":
		result.pop_back()
	return result

static func alignment(line: String) -> Variant:
	var values: Array = cells(line)
	if not "|" in line or values.is_empty():
		return null
	var result: Array = []
	for value: String in values:
		if hit(r"^:?-{2,}:?$", value) == null:
			return null
		result.append(("center" if value.ends_with(":") else "left") if value.begins_with(":") else ("right" if value.ends_with(":") else null))
	return result

static func starts_block(lines: Array, index: int) -> bool:
	var line: String = lines[index]
	for pattern: String in [HEADING, FENCE, RULE, QUOTE, ITEM]:
		if hit(pattern, line) != null:
			return true
	return "|" in line and alignment(lines[index + 1] if index + 1 < lines.size() else "") != null

static func blocks(lines: Array, resolver: Callable = Callable(), depth: int = 0) -> Array:
	if depth >= 64:
		return [{"t": "p", "c": [{"t": "text", "v": "\n".join(lines)}]}]
	var result: Array = []
	var i: int = 0
	while i < lines.size():
		var line: String = lines[i]
		if line.strip_edges().is_empty():
			i += 1
			continue
		var opening: RegExMatch = hit(FENCE, line)
		if opening != null:
			var content: Array = []
			i += 1
			var closing: String = "^ {0,3}`{%s,}[ \\t]*$" % opening.get_string(1).length()
			while i < lines.size() and hit(closing, lines[i]) == null:
				content.append(lines[i])
				i += 1
			if i < lines.size():
				i += 1
			result.append({"t": "pre", "v": "\n".join(content)})
			continue
		var title: RegExMatch = hit(HEADING, line)
		if title != null:
			result.append({"t": "h", "level": title.get_string(2).length(), "c": Inline.parse(Inline.regex("[ \\t]+#+[ \\t]*$").sub(title.get_string(3), "").strip_edges(), resolver)})
			i += 1
			continue
		if hit(RULE, line) != null:
			result.append({"t": "hr"})
			i += 1
			continue
		if hit(QUOTE, line) != null:
			var content: Array = []
			while i < lines.size() and hit(QUOTE, lines[i]) != null:
				content.append(Inline.regex(QUOTE).sub(lines[i], ""))
				i += 1
			result.append({"t": "quote", "c": blocks(content, resolver, depth + 1)})
			continue
		var first: RegExMatch = hit(ITEM, line)
		if first != null:
			var list: Dictionary = list_block(lines, i, first, resolver, depth)
			result.append(list.block)
			i = list.end
			continue
		var align: Variant = alignment(lines[i + 1] if i + 1 < lines.size() else "") if "|" in line else null
		if align != null:
			var head: Array = cells(line).map(func(value: String) -> Array: return Inline.parse(value, resolver))
			var normalized: Array = []
			for column: int in head.size():
				normalized.append(align[column] if column < align.size() else null)
			var rows: Array = []
			i += 2
			while i < lines.size() and not String(lines[i]).strip_edges().is_empty() and "|" in lines[i] and hit(HEADING, lines[i]) == null and hit(QUOTE, lines[i]) == null and hit(FENCE, lines[i]) == null:
				var values: Array = cells(lines[i])
				var row: Array = []
				for column: int in head.size():
					row.append(Inline.parse(values[column] if column < values.size() else "", resolver))
				rows.append(row)
				i += 1
			result.append({"t": "table", "head": head, "align": normalized, "rows": rows})
			continue
		var paragraph: Array = [line.strip_edges(true, false)]
		i += 1
		while i < lines.size() and not String(lines[i]).strip_edges().is_empty() and not starts_block(lines, i):
			paragraph.append(String(lines[i]).strip_edges(true, false))
			i += 1
		result.append({"t": "p", "c": Inline.parse("\n".join(paragraph).strip_edges(false, true), resolver)})
	return result

static func list_block(lines: Array, start: int, first: RegExMatch, resolver: Callable, depth: int) -> Dictionary:
	var indent: int = first.get_string(1).length()
	var ordered: bool = hit(r"^\d", first.get_string(2)) != null
	var items: Array = []
	var i: int = start
	while i < lines.size():
		var item: RegExMatch = hit(ITEM, lines[i])
		if item == null or item.get_string(1).length() != indent or (hit(r"^\d", item.get_string(2)) != null) != ordered or hit(RULE, lines[i]) != null:
			break
		var content: Array = [item.get_string(3)]
		i += 1
		var continuation_indent: int = -1
		while i < lines.size():
			var next: String = lines[i]
			if next.strip_edges().is_empty():
				var after: int = i + 1
				while after < lines.size() and String(lines[after]).strip_edges().is_empty():
					after += 1
				if after >= lines.size() or hit("^ *", lines[after]).get_string().length() <= indent:
					break
				content.append("")
				i += 1
				continue
			var spaces: int = hit("^ *", next).get_string().length()
			if spaces < indent + 2:
				break
			if continuation_indent < 0:
				continuation_indent = spaces
			content.append(next.substr(mini(spaces, continuation_indent)))
			i += 1
		items.append(blocks(content, resolver, depth + 1))
		while i < lines.size() and String(lines[i]).strip_edges().is_empty():
			i += 1
	return {"block": {"t": "ol" if ordered else "ul", "items": items}, "end": i}

static func inline_text(nodes: Array) -> String:
	var result := ""
	for node: Dictionary in nodes:
		result += str(node.v) if node.has("v") else (inline_text(node.c) if node.has("c") else (" " if node.t == "br" else ""))
	return result

static func block_text(node: Dictionary) -> String:
	match node.t:
		"h", "p": return inline_text(node.c)
		"ul", "ol": return " ".join(node.items.map(func(item: Array) -> String: return " ".join(item.map(block_text))))
		"quote": return " ".join(node.c.map(block_text))
		"pre": return node.v
		"table":
			var values: Array = node.head.duplicate()
			for row: Array in node.rows: values.append_array(row)
			return " ".join(values.map(inline_text))
	return ""

static func plain_text(nodes: Array) -> String:
	return "\n".join(nodes.map(block_text).filter(func(value: String) -> bool: return not value.is_empty()))

static func extract_link_targets(source: String) -> Array:
	var values: Array = []
	for found: RegExMatch in Inline.regex(r"\[\[([^\]|]+)(?:\|[^\]]*)?\]\]").search_all(source):
		var value: String = found.get_string(1).strip_edges()
		if value not in values: values.append(value)
	for found: RegExMatch in Inline.regex(r"\]\(([^)\s]+)\)").search_all(source):
		var value: String = found.get_string(1).strip_edges()
		if hit("(?i)^[a-z][a-z0-9+.-]*://", value) == null and value not in values: values.append(value)
	return values
