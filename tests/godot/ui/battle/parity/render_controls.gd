extends RefCounted

const Fixture = preload("res://tests/godot/ui/battle/parity/presentation_fixture.gd")
const Page = preload("res://scenes/battle/page.tscn")
const Renderer = preload("res://game/ui/battle/page_refresh.gd")
const Reaper = preload("res://game/ui/shared/job_reaper.gd")

static func run(t: Variant, db: Variant, tree: SceneTree) -> void:
	var page: Variant = Page.instantiate()
	page.configure({"db": db, "scenario": "scenario/skirmish-whitegloves", "seed": 1})
	tree.root.add_child(page)
	await tree.process_frame
	await tree.process_frame
	page._timer.stop()
	var actions: Array = []
	page.action_sink = func(action: Dictionary) -> void: actions.append(action.duplicate(true))
	var before: Dictionary = page.controller.session.inner.hash()
	var count: int = page.controller.session.inner.commands.size()
	_commands(t, page)
	_unknown(t, page)
	_log(t, page)
	_outcome(t, page)
	_help(t, page)
	_parts(t, page)
	t.eq(page.controller.session.inner.hash(), before, "fixture guard: pure presentation preserves formal event hash")
	t.eq(page.controller.session.inner.commands.size(), count, "fixture guard: pure presentation sends no formal command")
	page.dispose()
	page.queue_free()
	await tree.process_frame
	await Reaper.ensure(tree).wait_until_drained()

static func _apply(page: Variant, snapshot: Dictionary) -> void:
	Renderer.apply(page, Fixture.native_fields(snapshot))

static func _commands(t: Variant, page: Variant) -> void:
	t.begin("render/command-key-active-disabled-tooltip")
	_apply(page, Fixture.snapshot())
	var move: Button = page.buttons.move
	var ability: Button = page.buttons["ability:test:beam"]
	t.ok(move.text.contains("M"), "source move binding visible")
	t.eq(move.button_pressed, true, "source active state visible on real toggle Button")
	t.eq(move.disabled, false, "source move enabled")
	t.eq(ability.disabled, true, "source unaffordable ability disabled")
	t.ok(ability.tooltip_text.contains("能源不足"), "source disabled reason included in tooltip")
	t.eq(ability.get_tooltip(), ability.tooltip_text, "native standard tooltip returns the same registered text")
	t.end()

static func _unknown(t: Variant, page: Variant) -> void:
	t.begin("render/unknown-part-and-operator-morale")
	_apply(page, Fixture.snapshot())
	var parts: String = RegEx.create_from_string("\\s+").sub(page.unit_details.text.replace("／", " / "), " ", true)
	t.ok(RegEx.create_from_string("core ？ / 40").search(parts) != null, "source unknown core HP remains question mark")
	var visible_text: String = _text(page)
	t.ok(RegEx.create_from_string("主駕：林霧.*士氣 穩定").search(visible_text.replace("\n", " ")) != null, "source operator name, role and morale displayed")
	t.end()

static func _log(t: Variant, page: Variant) -> void:
	t.begin("render/log-order-kind-visible-tone")
	_apply(page, Fixture.snapshot())
	var lines: Array = page.log_list.get_children().filter(func(node: Node) -> bool: return node is Button and node.visible)
	t.eq(lines.size(), 2, "source two visible log rows")
	if lines.size() >= 2:
		t.eq(page.last_snapshot.log[0].kind, "turn", "source first semantic kind retained")
		t.eq(page.last_snapshot.log[1].kind, "damage", "source second semantic kind retained")
		t.eq(lines[1].text, "蒼鷹受到傷害", "new damage line below first turn line")
		var turn_color: Color = lines[0].get_theme_color("font_disabled_color" if lines[0].disabled else "font_color")
		var damage_color: Color = lines[1].get_theme_color("font_disabled_color" if lines[1].disabled else "font_color")
		t.ok(turn_color != damage_color, "source data-kind changes visible turn/damage tone; metadata alone insufficient")
	t.end()

static func _outcome(t: Variant, page: Variant) -> void:
	t.begin("render/outcome-hidden-and-visible-text")
	var snapshot: Dictionary = Fixture.snapshot()
	_apply(page, snapshot)
	t.eq(page.outcome.visible, false, "source no-outcome panel hidden")
	snapshot.outcome = {"winner": "player", "reason": "victory", "text": "我方勝利"}
	_apply(page, snapshot)
	t.eq(page.outcome.visible, true, "source outcome panel visible")
	t.eq(page.outcome.text, "我方勝利", "source supplied outcome text shown")
	t.end()

static func _help(t: Variant, page: Variant) -> void:
	t.begin("render/help-snapshot-key-hints")
	var snapshot: Dictionary = Fixture.snapshot()
	_apply(page, snapshot)
	t.eq(page.help.visible, false, "source help initially hidden")
	snapshot.showHelp = true
	_apply(page, snapshot)
	t.eq(page.help.visible, true, "source help enabled")
	t.ok(page.help.text.contains("結束回合"), "source key hint label shown")
	t.ok(RegEx.create_from_string("結束回合[^\n]*\\be\\b").search(page.help.text) != null, "source keyHints supplied lowercase e retained")
	t.end()

static func _parts(t: Variant, page: Variant) -> void:
	t.begin("render/part-picker-preview-details")
	var snapshot: Dictionary = Fixture.snapshot()
	snapshot.mode = {"kind": "part", "ability": "ability/test", "abilityName": "測試射擊", "target": "target", "options": [
		{"n": 1, "part": null, "label": "普通射擊（不指定部位）", "enabled": true, "chance": 100, "protection": [], "functions": [], "consequences": ["依命中位置決定後果"], "aimNote": "距離 1 · 誤差圓 0"},
		{"n": 2, "part": "arm", "label": "左臂", "enabled": true, "chance": 62.345, "protection": [{"type": "外甲", "hp": 12, "max": 30, "broken": false, "structural": false}], "functions": ["武器掛載"], "consequences": ["失去能力：機砲"], "aimNote": "露出半徑 0.5 · 遮蔽 20%", "defenseNote": "命中後盾擋承傷：左臂 · 剩餘 2 次", "hitNotes": ["主命中左臂 · 總傷份額 70%", "可波及車體（需打穿前部位）", "盾擋僅保護主片"]},
		{"n": 3, "part": "leg", "label": "右腿", "enabled": false, "reason": "未觀測", "chance": null, "protection": [{"type": "結構", "hp": null, "max": 40, "broken": false, "structural": true}], "functions": [], "consequences": ["未知"], "aimNote": "目前瞄準條件未知"}]}
	_apply(page, snapshot)
	t.ok(page.part_column.is_visible_in_tree() and page.part_buttons.size() == 3, "source part picker exists in sidebar")
	t.ok(not page.grid.is_ancestor_of(page.part_column), "source picker never inside battlefield")
	if not page.part_buttons.has("1") or not page.part_buttons.has("2") or not page.part_buttons.has("3"):
		t.ok(false, "all source picker entries exist")
	else:
		t.ok(page.part_buttons["1"].text.contains("100% 必中"), "source certain shot label")
		var arm: String = page.part_buttons["2"].text.replace("／", "/")
		for pattern: String in ["62\\.3% 命中", "外甲 12/30", "失去能力：機砲", "露出半徑 0\\.5", "命中後盾擋承傷.*剩餘 2 次", "主命中左臂.*70%", "需打穿前部位"]:
			t.ok(RegEx.create_from_string(pattern).search(arm.replace("\n", " ")) != null, "source aimed-part detail " + pattern)
		t.ok(page.part_buttons["3"].text.replace("／", "/").contains("結構 ？/40"), "source unknown protection")
	t.end()

static func _text(node: Node) -> String:
	var result: String = ""
	if node is Label and node.is_visible_in_tree(): result += node.text + "\n"
	for child: Node in node.get_children(): result += _text(child)
	return result
