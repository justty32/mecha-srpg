extends SceneTree

const Ast = preload("res://game/ui/wiki/markdown_ast.gd")
const Inline = preload("res://game/ui/wiki/markdown_inline.gd")
const Support = preload("res://tests/godot/test_support.gd")
var t := Support.new()

static func text(value: String) -> Dictionary:
	return {"t": "text", "v": value}

static func paragraph(value: String) -> Dictionary:
	return {"t": "p", "c": [text(value)]}

func _initialize() -> void:
	var headings: Array = []
	var expected: Array = []
	for level: int in range(1, 7):
		headings.append("#".repeat(level) + " 標題%s" % level)
		expected.append({"t": "h", "level": level, "c": [text("標題%s" % level)]})
	t.eq(Ast.parse("\n".join(headings)), expected, "source heading levels one to six")
	t.eq(Ast.parse("第一行\n第二行\n\n另一段"), [paragraph("第一行 第二行"), paragraph("另一段")], "source paragraph joining")
	t.eq(Ast.parse("甲  \n乙\\\n丙"), [{"t": "p", "c": [text("甲"), {"t": "br"}, text("乙"), {"t": "br"}, text("丙")]}], "source explicit hard breaks")
	t.eq(Ast.parse("\r\n# 標題\r\n\r\n正文\r\n"), [{"t": "h", "level": 1, "c": [text("標題")]}, paragraph("正文")], "source CRLF")
	t.eq(Ast.parse("**粗*斜*粗** __粗__ *斜* _斜_ `**碼**` snake_case snake__case"), [{"t": "p", "c": [
		{"t": "strong", "c": [text("粗"), {"t": "em", "c": [text("斜")]}, text("粗")]}, text(" "),
		{"t": "strong", "c": [text("粗")]}, text(" "), {"t": "em", "c": [text("斜")]}, text(" "),
		{"t": "em", "c": [text("斜")]}, text(" "), {"t": "code", "v": "**碼**"}, text(" snake_case snake__case")]}], "source nested emphasis and word underscores")
	t.eq(Ast.parse("\\*字\\* \\_字\\_ **未閉 [未閉 `未閉"), [paragraph("*字* _字_ **未閉 [未閉 `未閉")], "source escapes and unclosed markers")
	t.eq(Ast.parse("**未閉"), [paragraph("**未閉")], "source unclosed strong")
	t.eq(Ast.parse("[字](未閉"), [paragraph("[字](未閉")], "source unclosed link")
	t.eq(Ast.parse(""), [], "source empty document")
	t.eq(Ast.parse("- 甲\n  - 子甲\n  + 子乙\n* 乙\n+ 丙\n\n1. 一\n    1. 子一\n    2. 子二\n2. 二"), [
		{"t": "ul", "items": [[paragraph("甲"), {"t": "ul", "items": [[paragraph("子甲")], [paragraph("子乙")]]}], [paragraph("乙")], [paragraph("丙")]]},
		{"t": "ol", "items": [[paragraph("一"), {"t": "ol", "items": [[paragraph("子一")], [paragraph("子二")]]}], [paragraph("二")]]}], "source nested unordered and ordered lists")
	t.eq(Ast.parse("- 母\n   1. 子\n\n正文"), [{"t": "ul", "items": [[paragraph("母"), {"t": "ol", "items": [[paragraph("子")]]}]]}, paragraph("正文")], "source three-space continuation")
	links()
	t.eq(Ast.parse("| 名 | 左 | 中 | 右 |\n| --- | :--- | :--: | ---: |\n| **甲** | 一 |\n| 乙 | 二 | 三 | 四 | 多餘 |"), [{
		"t": "table", "head": [[text("名")], [text("左")], [text("中")], [text("右")]], "align": [null, "left", "center", "right"],
		"rows": [[[{"t": "strong", "c": [text("甲")]}], [text("一")], [], []], [[text("乙")], [text("二")], [text("三")], [text("四")]]]}], "source table alignment and normalized columns")
	t.eq(Ast.parse("甲 | 乙\n--- | ---\na\\|b | `c|d`"), [{"t": "table", "head": [[text("甲")], [text("乙")]], "align": [null, null], "rows": [[[text("a|b")], [{"t": "code", "v": "c|d"}]]]}], "source escaped and code pipes")
	t.eq(Ast.parse("> 引文\n>\n> - 子項\n>\n> > 內引\n\n```ts\n  **不解析**\n<script>x</script>\n\n```\n---\n***"), [
		{"t": "quote", "c": [paragraph("引文"), {"t": "ul", "items": [[paragraph("子項")]]}, {"t": "quote", "c": [paragraph("內引")]}]},
		{"t": "pre", "v": "  **不解析**\n<script>x</script>\n"}, {"t": "hr"}, {"t": "hr"}], "source quotes code and rules")
	t.eq(Ast.parse("```\n**未閉圍欄"), [{"t": "pre", "v": "**未閉圍欄"}], "source unclosed code fence")
	var html := '<script>alert(1)</script> <b>粗字</b> <img src=x onerror="alert(2)">'
	t.eq(Ast.parse(html), [paragraph(html)], "source HTML remains literal text")
	var mixed := "# 標題\n\n[甲](faction/a) [[faction/b|乙]] [[faction/c]] [外](https://example.com) [[faction/b]]\n\n- **粗**\n  - *斜*\n\n| 欄 | 值 |\n| --- | --- |\n| 一 | `二` |\n\n> 引用\n\n```\n原樣\n第二行\n```\n---\n尾  \n行"
	t.eq(Ast.plain_text(Ast.parse(mixed)), "標題\n甲 乙 faction/c 外 faction/b\n粗 斜\n欄 值 一 二\n引用\n原樣\n第二行\n尾 行", "source exact plainText search body")
	t.eq(Ast.extract_link_targets(mixed + "\n`[[faction/code]]` [惡](javascript:alert(1)) [甲](faction/a)"), ["faction/b", "faction/c", "faction/code", "faction/a", "javascript:alert(1"], "source target extraction order and legacy parentheses")
	t.eq(Ast.plain_text(Ast.parse("> ".repeat(70) + "尾")), "> ".repeat(6) + "尾", "64 block levels fall back to literal text")
	t.eq(Inline.parse("**尾**", Callable(), 64), [text("**尾**")], "64 inline levels fall back to literal text")
	print("RESULT %s passed %s failed" % [t.passed, t.failed])
	quit(0 if t.failed == 0 else 1)

func links() -> void:
	var ref := {"raw": "faction/moon", "target": "lore:faction/moon", "label": "月面勢力", "field": "body"}
	var seen: Array = []
	var resolve := func(raw: String) -> Variant:
		seen.append(raw)
		return ref if raw == ref.raw else null
	t.eq(Ast.parse("[盟友](faction/moon) [無](missing) [[faction/moon]] [[faction/moon|月]] [[missing]]", resolve), [{"t": "p", "c": [
		{"t": "link", "ref": ref, "c": [text("盟友")]}, text(" 無 "), {"t": "link", "ref": ref, "c": [text("月面勢力")]}, text(" "),
		{"t": "link", "ref": ref, "c": [text("月")]}, text(" missing")]}], "source resolver and unknown target degradation")
	t.eq(seen, [ref.raw, "missing", ref.raw, ref.raw, "missing"], "source resolver call order")
	var raw_ref: Dictionary = ref.duplicate()
	raw_ref.target = null; raw_ref.label = ref.raw
	var labeled: Dictionary = raw_ref.duplicate(); labeled.label = "月"
	t.eq(Ast.parse("[[faction/moon]] [月](faction/moon)"), [{"t": "p", "c": [{"t": "link", "ref": raw_ref, "c": [text(ref.raw)]}, text(" "), {"t": "link", "ref": labeled, "c": [text("月")]}]}], "source default wiki and markdown labels")
	var packed: Dictionary = ref.duplicate(); packed.raw = "base:faction/moon"; packed.target = "base:faction/moon"
	t.eq(Ast.parse("[月](base:faction/moon)", func(raw: String) -> Variant: return packed if raw == packed.raw else null), [{"t": "p", "c": [{"t": "link", "ref": packed, "c": [text("月")]}]}], "source packed id is not blocked scheme")
	var calls: Array = []
	var external: Array = Ast.parse("[甲](http://example.com) [乙](https://example.com/a(b)) [惡](javascript:alert(1)) [資料](data:text/html,evil) [信](mailto:a@b)", func(raw: String) -> Variant:
		calls.append(raw)
		return null)
	t.eq(external, [{"t": "p", "c": [{"t": "extlink", "href": "http://example.com", "c": [text("甲")]}, text(" "), {"t": "extlink", "href": "https://example.com/a(b)", "c": [text("乙")]}, text(" 惡 資料 信")]}], "source only HTTP external links")
	t.eq(calls, [], "blocked and external schemes never reach resolver")
