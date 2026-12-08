extends SceneTree

const Support = preload("res://tests/godot/test_support.gd")
const Routes = preload("res://game/ui/routes.gd")
const Codec = preload("res://game/ui/url_codec.gd")
const Web = preload("res://game/ui/web_navigation.gd")
const Shell = preload("res://game/ui/shell.gd")
var t := Support.new()

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_source_routes()
	_initial_queries()
	await _real_wiki_shell()
	print("RESULT %s passed %s failed" % [t.passed, t.failed])
	quit(0 if t.failed == 0 else 1)

func _source_routes() -> void:
	# 原route.test.ts前三個純函式案例，逐原row/分支；第四個controller案另正式fixture。
	for hash: String in ["", "#", "#/", "#/battle", "#/unknown"]:
		t.eq(Routes.parse_hash(hash), {"page": "battle"}, "source parse battle " + hash)
	var rows: Array = [
		["#/ops", {"page": "ops"}],
		["#/wiki", Routes.home()], ["#/wiki/xxx", Routes.home()],
		["#/wiki/c/base%3Aframe?sort=grade&desc=1&grade=A", {"page": "wiki", "view": {"v": "cat", "query": {"category": "base:frame", "sort": "grade", "desc": true, "filters": {"grade": "A"}}}}],
		["#/wiki/e/base%3Aframe%2Fsample", {"page": "wiki", "view": {"v": "entry", "key": "base:frame/sample"}}],
		["#/wiki/s?q=%E6%A9%9F%E7%94%B2", {"page": "wiki", "view": {"v": "search", "q": "機甲"}}],
		["#/wiki/timeline?faction=lore%3Afaction%2Fx&era=lore%3Aera%2Fy&tag=old", {"page": "wiki", "view": {"v": "timeline", "query": {"faction": "lore:faction/x", "era": "lore:era/y", "tag": "old"}}}],
		["#/wiki/relations", {"page": "wiki", "view": {"v": "relations"}}]]
	for row: Array in rows: t.eq(Routes.parse_hash(row[0]), row[1], "source parse " + row[0])
	for hash: String in ["#/battle", "#/ops", "#/wiki", "#/wiki/relations", "#/wiki/timeline", "#/wiki/c/base%3Aframe?sort=grade&desc=1&grade=A&family=ancient", "#/wiki/e/base%3Aframe%2Fsample", "#/wiki/s?q=hello%20world", "#/wiki/timeline?faction=base%3Afaction%2Ftest&era=lore%3Aera%2Fx&tag=old"]:
		t.eq(Routes.format_route(Routes.parse_hash(hash)), hash, "source canonical roundtrip " + hash)
	var route: Dictionary = {"page": "wiki", "view": {"v": "entry", "key": "pack:kind/path/含 空白"}}
	t.eq(Routes.parse_hash(Routes.format_route(route)), route, "source Unicode entry roundtrip")
	t.eq(Routes.format_route(Routes.parse_hash("#/wiki/xxx")), "#/wiki", "source unknown wiki canonical")
	t.eq(Routes.format_route(Routes.parse_hash("")), "#/battle", "source empty canonical")
	var views: Array = [{"v": "home"}, {"v": "entry", "key": "base:frame/sample"}, {"v": "cat", "query": {"category": "base:frame", "sort": "id", "desc": false, "filters": {"tag": "地 月"}}}, {"v": "search", "q": "地月 機甲 + /"}, {"v": "timeline", "query": {"tag": "大事件"}}, {"v": "relations"}]
	for view: Dictionary in views:
		route = {"page": "wiki", "view": view}
		t.eq(Routes.wiki_href(view), Routes.format_route(route), "source wiki href matches route")
		t.eq(Routes.parse_hash(Routes.wiki_href(view)), route, "source wiki href roundtrip")
	for hash: String in ["#/wiki/e/%ZZ", "#/wiki/e/%ED%A0%80", "#/wiki/s?q=%E2%82"]:
		t.eq(Routes.parse_hash(hash), Routes.home(), "source decodeURIComponent failure falls home")
	t.eq(Routes.parse_hash("#/wiki/s?q=a+b&q=ignored").view.q, "a b", "source first duplicate and form plus")
	t.eq(Codec.encode_component("!*'()~"), "!*'()~", "encodeURIComponent unescaped punctuation")

func _initial_queries() -> void:
	t.eq(Routes.initial_context(""), {"seed": 1.0, "scenario": "scenario/skirmish-whitegloves", "spectate": false}, "source browser entry defaults")
	var query: Dictionary = Routes.initial_context("?seed=3&scenario=combined-arms-battlefield&spectate=1&anim=off")
	t.eq(query, {"seed": 3.0, "scenario": "scenario/combined-arms-battlefield", "spectate": true, "animation": 2}, "source user query fields")
	t.eq(Routes.initial_context("?scenario=debug-big&size=160&anim=fast").size, 160.0, "source e2e large map size")
	t.eq(Routes.initial_context("?scenario=debug-big&size=8").size, 121.0, "source large map lower bound")
	t.eq(Routes.initial_context("?seed=0").seed, 1.0, "source Number zero fallback")
	t.eq(Routes.initial_context("?seed=0x10").seed, 16.0, "source JavaScript Number conversion reused")
	t.ok(not Routes.initial_context("?mode=anything").has("mode"), "no invented mode parameter")

func _real_wiki_shell() -> void:
	var initial_hash: String = "#/wiki/e/base%3Aframe%2Fsample"
	var environment: Dictionary = {"search": "?seed=3&anim=off", "hash": initial_hash}
	var writes: Array[String] = []
	var shell := Shell.new()
	shell.context = {"wiki_files": [{"pack": "base", "path": "frames/sample.json", "data": {"id": "frame/sample", "name": "機甲", "bodyPlan": "bodyplan/sample"}}, {"pack": "base", "path": "bodyplans/sample.json", "data": {"id": "bodyplan/sample", "name": "構型", "parts": []}}]}
	# 只注入平台location IO，真shell/wiki Controls與索引照常建立；沒有假的玩法session。
	shell.web_location_reader = func() -> Dictionary: return environment
	root.add_child(shell)
	await process_frame
	t.eq(shell.current_page, "wiki", "user deep URL starts actual wiki page")
	t.eq(shell.pages.keys(), ["wiki"], "direct wiki URL lazily avoids creating battle")
	t.eq(shell.context.seed, 3.0, "user seed forwarded to persistent shell context")
	t.eq(shell.context.animation, 2, "user animation forwarded")
	var page: Variant = shell.pages.wiki
	t.eq(page.view, {"v": "entry", "key": "base:frame/sample"}, "encoded entry key reaches real wiki controller")
	shell._web.writer = func(hash: String) -> void:
		writes.append(hash)
		environment.hash = hash
	var links: Array = []
	_find_links(page.content, links)
	t.ok(not links.is_empty(), "real card cross reference button exists")
	if not links.is_empty():
		links[0].pressed.emit()
		t.eq(page.view.key, "base:bodyplan/sample", "real cross reference signal navigates")
		t.eq(writes[-1], "#/wiki/e/base%3Abodyplan%2Fsample", "wiki route publishes browser history hash")
	var before: int = writes.size()
	environment.hash = initial_hash
	shell._web.poll()
	t.eq(page.view.key, "base:frame/sample", "browser history change restores exact entry")
	t.eq(writes.size(), before, "browser back does not push a duplicate route")
	t.eq(environment.search, "?seed=3&anim=off", "navigation retains user query")
	shell.queue_free()
	await process_frame

func _find_links(node: Node, output: Array) -> void:
	if node is Button and node.get_meta("entry_key", "") == "base:bodyplan/sample": output.append(node)
	for child: Node in node.get_children(): _find_links(child, output)
