extends RefCounted

const Fixture = preload("res://tests/godot/ui/battle/parity/fixture.gd")
const Text = preload("res://game/ui/battle/text.gd")
const Keys = preload("res://game/ui/battle/keys.gd")

static func run(t: Variant, db: Variant) -> void:
	t.begin("feedback/14-keys-and-layer-label")
	var keymap: Dictionary = Keys.default_map()
	t.eq(Keys.validate_keymap(keymap), [], "original default keymap valid")
	for input: Dictionary in [{"key": "+"}, {"key": "+", "shiftKey": true}, {"key": "="}]:
		t.eq(Keys.resolve_key(keymap, input), {"type": "zoom", "dir": 1}, "plus/equal resolves zoom-in")
	t.eq(Keys.resolve_key(keymap, {"key": "w"}), {"type": "standby"}, "W standby")
	t.eq(Keys.resolve_key(keymap, {"key": "d"}), {"type": "defer"}, "D defer")
	t.eq(Text.label("armor"), "裝甲", "armor type Chinese label")
	t.end()
	var c: Variant = Fixture.controller(t, db)
	if c == null: return
	var state: Dictionary = c.session.state
	var actor: String = c.session.actor()
	t.begin("viewmodel/declared-pool-names")
	var commander: String = c.session.query.commander_of(state, actor)
	var person: Dictionary = db.get_def("person", state.persons[commander].def)
	var ap: Dictionary = person.pools.filter(func(p: Dictionary) -> bool: return p.id == "ap")[0]
	t.eq(c.commands_view.pool_name(actor, "person", "ap"), ap.name, "person pool uses person declaration")
	for pool: Dictionary in c.session.query.pool_decls(state, actor): t.eq(c.commands_view.pool_name(actor, "mech", pool.id), pool.name, "mech pool uses declaration")
	t.eq(c.commands_view.pool_name(actor, "mech", "rune-round"), "符文彈", "special fallback pool has Chinese label")
	var raw_pool := RegEx.create_from_string("\\b(?:ap|charge|fatigue|rune-round|ammo-30)\\b")
	for option: Dictionary in c.commands_view.build():
		if option.id.begins_with("ability:"): t.eq(raw_pool.search(option.tooltip), null, "ability cost never exposes raw pool ID")
	t.end()
	t.begin("viewmodel/movement-class-terrain-note")
	t.eq(["leg", "track", "hover", "flight", "burrow"].map(func(id: String) -> String: return Text.label(id)), ["步行", "履帶", "潮行", "飛行", "掘進"], "all five movement labels")
	var own: Dictionary = c.units.unit(actor)
	var frame: Dictionary = db.get_def("frame", state.units[actor].frame)
	t.eq(own.frameClassName, "生體" if frame.cls == "bio" else ("古代機" if frame.cls == "ancient" else "機械"), "unit class in Chinese")
	t.ok(not own.movementName.is_empty(), "unit movement label present")
	state.map.terrain[0] = "terrain/tide-channel"
	var movement: String = {"步行": "leg", "履帶": "track", "潮行": "hover", "飛行": "flight", "掘進": "burrow"}[own.movementName]
	var cost: Variant = db.get_def("terrain", "terrain/tide-channel").moveCost.get(movement)
	var cell: Dictionary = c.snapshot().cells.filter(func(value: Dictionary) -> bool: return value.x == 0 and value.y == 0)[0]
	var note: String = cell.get("travelNote", "")
	t.ok(note.contains("不可通行") if cost == null else note.contains("成本 %s" % cost), "selected unit sees declared base terrain cost")
	t.ok(note.contains("基礎通行") and note.contains("實際可達格依移動預覽"), "terrain note distinguishes declaration from effective rule preview")
	t.eq(c.map_view.cell(0, 0).get("travelNote"), null, "no selection has no movement-class hint")
	for entry: Array in [["mechanical", "機械"], ["bio", "生體"], ["ancient", "古代機"]]:
		var example: Variant = Fixture.controller(t, db, {"frame_class": entry[0]})
		if example != null:
			t.eq(example.units.unit("subject").frameClassName, entry[1], "official frame class label " + entry[0])
			example.close()
	t.end()
	t.begin("viewmodel/ability-shape-and-effects")
	var shapes := {"ball": "球", "line": "線", "cone": "錐", "self": "自身", "unit": "單體"}
	for kind: String in shapes:
		var choices: Array = db.all("ability").filter(func(a: Dictionary) -> bool: return a.target.kind == kind)
		t.ok(not choices.is_empty(), "formal ability shape " + kind)
		if choices.is_empty(): continue
		var ability: Dictionary = choices[0]
		var description: String = c.commands_view.ability_description(actor, ability)
		t.ok(description.contains("範圍：" + shapes[kind]), "Chinese target shape " + kind)
		for label: String in ["消耗：", "射程：", "傷害（基礎）：", "效果：", "產出：", "冷卻："]:
			t.ok(description.contains(label), "ability description section " + label)
		if ability.target.has("radius"): t.ok(RegEx.create_from_string("半徑 .+ 格").search(description) != null, "declared radius displayed")
	var damaging: Array = db.all("ability").filter(func(a: Dictionary) -> bool: return a.packets.any(func(p: Dictionary) -> bool: return p.amount is int or p.amount is float))
	t.ok(not damaging.is_empty(), "formal constant-damage ability")
	if not damaging.is_empty():
		var packet: Dictionary = damaging[0].packets.filter(func(p: Dictionary) -> bool: return p.amount is int or p.amount is float)[0]
		t.ok(c.commands_view.ability_description(actor, damaging[0]).contains(str(packet.amount)), "constant base damage amount retained")
	var found_effect: bool = false
	for ability: Dictionary in db.all("ability"):
		for trigger: Dictionary in ability.effects:
			for ref: Variant in trigger.apply:
				var effect: Dictionary = db.get_def("effect", ref if ref is String else ref.effect)
				if not effect.get("ui", {}).get("hidden", false):
					t.ok(c.commands_view.ability_description(actor, ability).contains(effect.name), "visible effect name in ability description")
					found_effect = true
					break
			if found_effect: break
		if found_effect: break
	t.ok(found_effect, "formal visible-effect ability fixture")
	t.end()
	c.close()
