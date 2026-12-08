extends RefCounted

const ESCAPABLE := "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~\n"
static var _regexes: Dictionary = {}

var source: String
var resolver: Callable

static func parse(text: String, resolve: Callable = Callable(), depth: int = 0) -> Array:
	if depth >= 64:
		return [{"t": "text", "v": text}]
	var parser := new()
	parser.source = text
	parser.resolver = resolve
	return parser.scan(0, "", depth).c

static func matches(pattern: String, value: String) -> bool:
	return regex(pattern).search(value) != null

static func regex(pattern: String) -> RegEx:
	if not _regexes.has(pattern):
		_regexes[pattern] = RegEx.create_from_string(pattern)
	return _regexes[pattern]

static func append_text(nodes: Array, text: String) -> void:
	if text.is_empty():
		return
	if not nodes.is_empty() and nodes[-1].t == "text":
		nodes[-1].v += text
	else:
		nodes.append({"t": "text", "v": text})

func character(index: int, fallback: String = "") -> String:
	return source.substr(index, 1) if index >= 0 and index < source.length() else fallback

func scan(start: int, stop: String = "", level: int = 0) -> Dictionary:
	var nodes: Array = []
	var i: int = start
	while i < source.length():
		var previous: String = character(i - 1, " ")
		if not stop.is_empty() and source.substr(i).begins_with(stop) and not matches(r"\s", previous) and not (stop[0] == "_" and matches(r"[\p{L}\p{N}_]", previous) and matches(r"[\p{L}\p{N}_]", character(i + stop.length()))):
			return {"c": nodes, "end": i + stop.length(), "closed": true}
		var ch: String = character(i)
		if ch == "\\" and i + 1 < source.length() and ESCAPABLE.contains(character(i + 1)):
			if character(i + 1) == "\n":
				nodes.append({"t": "br"})
			else:
				append_text(nodes, character(i + 1))
			i += 2
			continue
		if ch == "\n":
			if not nodes.is_empty() and nodes[-1].t == "text" and matches(" {2,}$", nodes[-1].v):
				nodes[-1].v = regex(" +$").sub(nodes[-1].v, "")
				nodes.append({"t": "br"})
			else:
				append_text(nodes, " ")
			i += 1
			continue
		if ch == "`":
			var end: int = source.find("`", i + 1)
			if end >= 0:
				nodes.append({"t": "code", "v": source.substr(i + 1, end - i - 1)})
				i = end + 1
				continue
		if ch == "[":
			var link: Dictionary = read_link(i)
			if link.has("raw"):
				var raw: String = link.raw
				var label: Variant = link.label
				var external: bool = matches("(?i)^https?://", raw)
				var packed: bool = matches(r"^[a-z][a-z0-9-]*:[a-z][a-z0-9-]*/[a-z0-9][a-z0-9._-]*$", raw) and not matches("(?i)^(javascript|data|vbscript):", raw)
				var blocked: bool = matches("(?i)^[a-z][a-z0-9+.-]*:", raw) and not packed
				if external:
					nodes.append({"t": "extlink", "href": raw, "c": parse(raw if label == null else label, resolver, level + 1)})
				elif blocked:
					append_text(nodes, raw if label == null else label)
				else:
					var ref: Variant = resolver.call(raw) if resolver.is_valid() else {"raw": raw, "target": null, "label": raw if label == null else label, "field": "body"}
					if ref != null:
						nodes.append({"t": "link", "ref": ref, "c": parse(ref.label if label == null else label, resolver, level + 1)})
					else:
						append_text(nodes, raw if label == null else label)
				i = link.end
				continue
		if ch in ["*", "_"] and level < 64:
			var marker: String = ch + ch if character(i + 1) == ch else ch
			var next: String = character(i + marker.length())
			if not next.is_empty() and not matches(r"\s", next) and not (ch == "_" and matches(r"[\p{L}\p{N}_]", character(i - 1)) and matches(r"[\p{L}\p{N}_]", next)):
				var nested: Dictionary = scan(i + marker.length(), marker, level + 1)
				if nested.closed:
					nodes.append({"t": "strong" if marker.length() == 2 else "em", "c": nested.c})
					i = nested.end
					continue
			append_text(nodes, marker)
			i += marker.length()
			continue
		append_text(nodes, ch)
		i += 1
	return {"c": nodes, "end": i, "closed": false}

func read_link(index: int) -> Dictionary:
	if source.substr(index).begins_with("[["):
		var end: int = source.find("]]", index + 2)
		if end >= 0:
			var value: String = source.substr(index + 2, end - index - 2)
			var bar: int = value.find("|")
			return {"raw": (value if bar < 0 else value.substr(0, bar)).strip_edges(), "label": null if bar < 0 else value.substr(bar + 1), "end": end + 2}
	else:
		var close: int = index + 1
		while close < source.length():
			if character(close) == "\\":
				close += 1
			elif character(close) == "]":
				break
			close += 1
		if character(close + 1) == "(":
			var balance: int = 1
			var cursor: int = close + 2
			while cursor < source.length():
				if character(cursor) == "\\":
					cursor += 1
				elif character(cursor) == "(":
					balance += 1
				elif character(cursor) == ")":
					balance -= 1
					if balance == 0:
						break
				cursor += 1
			if balance == 0:
				return {"raw": source.substr(close + 2, cursor - close - 2).strip_edges(), "label": source.substr(index + 1, close - index - 1), "end": cursor + 1}
	return {}
