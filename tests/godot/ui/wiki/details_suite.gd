extends RefCounted
const M = preload("res://game/ui/wiki/markdown.gd")
const I = preload("res://game/ui/wiki/index.gd")
const Q = preload("res://game/ui/wiki/query.gd")
const Cards = preload("res://game/ui/wiki/cards.gd")

static func run(check: Callable) -> void:
	var index := I.new()
	index.build([{"pack":"lore", "path":"faction/moon.json", "data":{"id":"faction/moon", "name":"月面勢力"}}])
	check.call(M.inline("[[faction/moon]]", index, "lore") == "[url=lore:faction/moon]月面勢力[/url]", "md-wikilink-default-name")
	check.call(M.inline("[月](lore:faction/moon)", index, "lore") == "[url=lore:faction/moon]月[/url]", "md-packed-link")
	check.call(not M.inline("[惡](javascript:alert(1))", index, "lore").contains("[url"), "md-dangerous-scheme")
	check.call(M.inline("[外](https://example.com/a(b))", index, "lore").contains("[url=external:"), "md-external-encoded-signal")
	check.call(M.inline("**粗** *斜* `**碼**` snake_case", index, "lore") == "[b]粗[/b] [i]斜[/i] [code]**碼**[/code] snake_case", "md-inline-format-and-code")
	check.call(M.inline("\\*字\\* **未閉", index, "lore") == "*字* **未閉", "md-escaped-unclosed")
	check.call(M.cells("甲 | 乙") == ["甲", "乙"], "md-table-no-outer-pipe")
	check.call(M.cells("| a\\|b | `c|d` |") == ["a\\|b", "`c|d`"], "md-table-escaped-code-pipe")
	var parent := VBoxContainer.new()
	M.render(parent, "# 標題\n\n正文 <script>x</script> [b]literal[/b]\n\n- 母\n  - 子\n\n| 左 | 右 |\n| :--- | ---: |\n| 一 | 二 |\n\n> 引用\n> > 內引\n\n```\n**原碼**\n```\n---", index, "lore", func(_view: Dictionary) -> void: pass)
	var statistics: Dictionary = {"rich":0, "grid":0, "quote":0, "code":0, "rule":0, "literal":false}
	inspect(parent, statistics)
	check.call(statistics.rich >= 8, "md-blocks-headings-paragraphs-lists")
	check.call(statistics.grid == 1 and statistics.quote == 2 and statistics.code == 1 and statistics.rule == 1, "md-tables-quotes-code-rule")
	check.call(statistics.literal, "md-html-and-bbcode-literal")
	parent.free()
	index.build([
		{"pack":"base", "path":"person/a.json", "data":{"id":"person/a", "name":"駕駛", "kind":"human", "age":35, "activeYears":16}},
		{"pack":"base", "path":"rules/cockpit.json", "data":{"growth":{"daysPerYear":360, "driveHoursPerYear":1000, "agingRate":0.25}}}])
	var card := VBoxContainer.new()
	Cards.render(card, index, index.entries["base:person/a"], func(_view: Dictionary) -> void: pass)
	check.call(dump(card).contains("外貌 23 歲（實齡 35）"), "card-apparent-age-core-rule")
	card.free()
	var keys: Dictionary = preload("res://game/platform/content_files.gd").read_json("res://assets/ui/wiki-keymap.json").value
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = KEY_B
	event.shift_pressed = true
	check.call(preload("res://game/ui/wiki/keys.gd").resolve(event, keys) == "nav:battle", "keys-shift-b-from-asset")
	event.keycode = KEY_SLASH
	check.call(preload("res://game/ui/wiki/keys.gd").resolve(event, keys) == "wiki:help", "keys-shift-question-from-asset")
	index.build([
		{"pack":"base", "path":"species/a.json", "data":{"id":"species/a", "name":"裂爪", "bodyPlan":"bodyplan/a"}},
		{"pack":"base", "path":"bodyplan/a.json", "data":{"id":"bodyplan/a", "parts":[{"name":"物種核心", "layers":[{"hp":70}]}]}},
		{"pack":"base", "path":"monster/a.json", "data":{"id":"monster/a", "species":"species/a", "grade":"B"}}])
	card = VBoxContainer.new()
	Cards.render(card, index, index.entries["base:monster/a"], func(_view: Dictionary) -> void: pass)
	check.call(dump(card).contains("物種 · 部位與層") and dump(card).contains("70"), "card-monster-species-bodyplan-two-level")
	card.free()
	var files: Array = [
		{"pack":"lore", "path":"era/old.json", "data":{"id":"era/old", "name":"舊紀元", "from":"-8900"}},
		{"pack":"lore", "path":"era/new.json", "data":{"id":"era/new", "name":"新紀元", "from":"2037"}},
		{"pack":"lore", "path":"event/a.json", "data":{"id":"event/a", "date":"2037", "period":"era/old"}}]
	index.build(files)
	check.call(index.entries["lore:event/a"].facets.era == ["lore:era/old"], "event-period-facet-resolved")
	check.call(Q.timeline_rows(index, {"era":"lore:era/old"}).size() == 1, "timeline-era-resolved-filter")
	files.append({"pack":"lore", "path":"timeline.json", "data":{"entries":[{"date":"-8900", "era":"新紀元"}, {"date":"2037", "era":"era/old"}, {"date":"2108", "era":"era/missing"}]}})
	index.build(files)
	check.call(Q.timeline_rows(index, {"era":"lore:era/new"}).size() == 1, "timeline-era-name-resolves-before-filter")
	var sections: Array = Q.timeline_sections(index)
	check.call(sections.map(func(section: Dictionary) -> String: return section.label) == ["舊紀元", "新紀元", "era/missing"], "timeline-era-section-from-order")

static func inspect(node: Node, result: Dictionary) -> void:
	if node is RichTextLabel:
		result.rich += 1
		if node.get_parsed_text().contains("<script>x</script> [b]literal[/b]"):
			result.literal = true
	if node is GridContainer:
		result.grid += 1
	if node.name == "Quote":
		result.quote += 1
	if node.name == "CodeBlock":
		result.code += 1
	if node is HSeparator:
		result.rule += 1
	for child: Node in node.get_children():
		inspect(child, result)

static func dump(node: Node) -> String:
	var result: String = node.text if node is Label else ""
	for child: Node in node.get_children():
		result += dump(child)
	return result




