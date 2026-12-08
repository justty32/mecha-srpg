extends RefCounted

const ContentDB = preload("res://game/content/content_db.gd")
const Run = preload("res://game/sim/run.gd")
const Controller = preload("res://game/ui/battle/controller.gd")
const Feedback = preload("res://tests/godot/ui/battle/parity/feedback.gd")

static func _source_controller(t: Variant, db: Variant, ordinary: bool = false) -> Variant:
	var prepared: Dictionary = Run.scenario_to_setup(db, "scenario/skirmish-whitegloves", 1)
	t.ok(prepared.ok, "original part test setup")
	if not prepared.ok: return null
	var sim: Dictionary = prepared.value
	var own: String = "player-2" if ordinary else "player-0"
	sim.setup.units = sim.setup.units.filter(func(u: Dictionary) -> bool: return u.id in [own, "enemy-0"])
	if ordinary: sim.setup.map = {"width": 8, "height": 8, "fill": "terrain/plain", "exits": []}
	for unit: Dictionary in sim.setup.units:
		unit.pos = {"x": 2, "y": 2} if unit.id == own else ({"x": 3, "y": 2} if ordinary else {"x": 17, "y": 17})
	var built: Dictionary = Controller.create({"db": db, "sim": sim, "seed": 1})
	t.ok(built.ok, "original part test session/controller")
	return built.value if built.ok else null

static func run(t: Variant, db: Variant) -> void:
	var c: Variant = _source_controller(t, db)
	if c == null: return
	var state: Dictionary = c.session.state
	var actor: String = c.session.actor()
	var enemy: Dictionary = state.units["enemy-0"]
	enemy.pos = {"x": state.units[actor].pos.x + 2, "y": state.units[actor].pos.y}
	state.knowledge.player.visible = [enemy.id]
	var abilities: Array = c.session.query.abilities_of(state, actor).filter(func(id: String) -> bool: return c.session.query.ability_def(id).get("partAim", {}).get("allowed", false))
	t.begin("controller/part-preview-and-known-protection")
	t.ok(not abilities.is_empty(), "formal unit has aimed ability")
	if not abilities.is_empty():
		var ability: String = abilities[0]
		var before: String = str(state)
		c.dispatch({"type": "beginAbility", "ability": ability})
		var picked: Dictionary = c.dispatch({"type": "clickCell", "x": enemy.pos.x, "y": enemy.pos.y})
		t.eq(picked.mode.kind, "part", "legal target opens part menu")
		if picked.mode.kind == "part":
			t.eq(picked.partsUnit.id, enemy.id, "parts belong to aimed enemy")
			t.eq(picked.activeUnit, actor, "operator remains original actor")
			t.eq(c.dispatch({"type": "hoverCell", "x": 0, "y": 0}).partsUnit.id, enemy.id, "hover empty cell never switches aimed parts")
			var commands: int = c.session.inner.commands.size()
			c.dispatch({"type": "pickPart", "n": 999})
			t.eq(c.session.inner.commands.size(), commands, "illegal part index never submitted")
			t.eq(c.session.actor(), actor, "illegal choice preserves actor")
			t.ok(picked.mode.options.any(func(o: Dictionary) -> bool: return o.part == null), "ordinary un-aimed entry exists")
			for option: Dictionary in picked.mode.options:
				var command := {"kind": "useAbility", "actor": actor, "ability": ability, "target": {"unit": enemy.id}}
				if option.part != null: command.target["part"] = option.part
				var preview: Dictionary = c.session.preview(command)
				if not preview.result.ok: continue
				var shots: Array = preview.result.events.filter(func(e: Dictionary) -> bool: return e.type in ["Hit", "Miss"] and e.payload.get("target") == enemy.id)
				t.ok(not shots.is_empty(), "formal preview contains shot chance")
				if not shots.is_empty(): t.eq(option.chance, shots[0].payload.chance, "UI chance equals formal shot event")
				t.ok(option.aimNote.contains("露出半徑") and option.aimNote.contains("誤差圓"), "geometry note contains radius/error")
				t.ok(not option.protection.is_empty(), "remaining protection included")
			var ordinary: Dictionary = picked.mode.options.filter(func(o: Dictionary) -> bool: return o.part == null)[0]
			t.ok(ordinary.hitNotes.any(func(note: String) -> bool: return note.contains("不代表全部受傷")), "ordinary possible hit list is not guaranteed damage")
			var part: Dictionary = picked.mode.options.filter(func(o: Dictionary) -> bool: return o.part != null)[0]
			t.ok(part.hitNotes.any(func(note: String) -> bool: return note.contains("主命中")), "aimed part marks primary hit")
			t.eq(str(state), before, "all selection/previews preserve complete formal state and RNG")
			c.units.unit(enemy.id)
			state.knowledge.player.visible = []
			var def: Dictionary = c.session.query.ability_def(ability)
			var stale: Dictionary = c.targeting.part_options(def, enemy.id).filter(func(o: Dictionary) -> bool: return o.part == part.part)[0]
			t.eq(stale.chance, null, "unseen chance unknown")
			t.ok(stale.aimNote.contains("未知"), "unseen aim conditions unknown")
			for item: Dictionary in enemy.parts.values():
				for layer: Dictionary in item.layers: layer.hp = 1
			var later: Dictionary = c.targeting.part_options(def, enemy.id).filter(func(o: Dictionary) -> bool: return o.part == part.part)[0]
			t.eq(later.protection, stale.protection, "unseen live damage does not alter last-known protection")
	t.end()
	c.close()
	for kind: String in ["unit", "part"]: _variant(t, db, kind)
	_ordinary(t, db)

static func _variant(t: Variant, db: Variant, kind: String) -> void:
	t.begin("feedback/13-part-mode-" + kind)
	var definitions: Dictionary = {}
	for category: String in db.counts():
		definitions[category] = {}
		for definition: Dictionary in db.all(category): definitions[category][definition.id] = definition.duplicate(true)
	var id: String = db.get_def("ability", "ability/reaper-cleave").id
	definitions.ability[id].partAim = {"allowed": true, "penalty": 12}
	definitions.ability[id].target.kind = kind
	var content: Dictionary = ContentDB.create_content_db(db.packs, db.registries, db.rules, definitions)
	t.ok(content.ok, "formal content variant factory")
	if not content.ok:
		t.end()
		return
	var c: Variant = Feedback._controller(t, content.value)
	if c == null:
		t.end()
		return
	c.dispatch({"type": "beginAbility", "ability": id})
	var picked: Dictionary = c.dispatch({"type": "clickCell", "x": 3, "y": 2})
	t.eq(picked.mode.kind, "part", "both target kinds permit part selection")
	t.eq(c.dispatch({"type": "cancel"}).mode.kind, "target", "part cancel returns to ability targeting")
	picked = c.dispatch({"type": "clickCell", "x": 3, "y": 2})
	if picked.mode.kind == "part":
		t.eq(picked.mode.options[0].part == null, kind == "unit", "ordinary option only for unit target")
		var choices: Array = picked.mode.options.filter(func(o: Dictionary) -> bool: return o.part != null and o.enabled)
		t.ok(not choices.is_empty(), "at least one legal aimed part")
		if not choices.is_empty():
			var option: Dictionary = choices[0]
			var expected: Dictionary = c.session.inner.part_target_info(c.session.actor(), id, "enemy-0", option.part)
			t.eq(option.chance, expected.chance, "aimed chance equals formal geometry")
			t.ok(option.chance != null and option.chance >= 0 and option.chance <= 100, "chance in valid percent range")
			t.ok(option.aimNote.contains("誤差圓"), "aim error displayed")
			t.ok(not option.label.contains("命中 −12"), "penalty is not fabricated into label")
			c.dispatch({"type": "pickPart" if kind == "unit" else "abilitySlot", "n": option.n})
			var commands: Array = c.session.inner.commands.filter(func(cmd: Dictionary) -> bool: return cmd.kind == "useAbility")
			t.ok(not commands.is_empty(), "part choice recorded real ability command")
			if not commands.is_empty(): t.eq(commands[0].target.part, option.part, "number/click submits exact part")
	c.close()
	t.end()

static func _ordinary(t: Variant, db: Variant) -> void:
	t.begin("controller/target-click-ordinary-shot")
	var c: Variant = _source_controller(t, db, true)
	if c == null:
		t.end()
		return
	t.eq(c.dispatch({"type": "beginAbility", "ability": "ability/reaper-cleave"}).mode.kind, "target", "activated ability enters target mode")
	var target: Array = c.snapshot().cells.filter(func(cell: Dictionary) -> bool: return cell.x == 3 and cell.y == 2)
	t.eq(target[0].get("highlight"), "target", "legal target highlighted")
	var picked: Dictionary = c.dispatch({"type": "clickCell", "x": 3, "y": 2})
	t.eq(picked.mode.kind, "part", "target click opens real part menu state")
	if picked.mode.kind == "part":
		var ordinary: Dictionary = picked.mode.options.filter(func(o: Dictionary) -> bool: return o.part == null)[0]
		t.ok(ordinary.enabled, "ordinary shot enabled")
		var count: int = c.session.inner.commands.size()
		var fired: Dictionary = c.dispatch({"type": "pickPart", "n": ordinary.n})
		t.eq(fired.message, "", "successful ordinary shot has no rejection")
		t.eq(fired.mode.kind, "idle", "successful ordinary shot returns idle")
		t.eq(c.session.inner.commands.size(), count + 1, "one ability command recorded")
		var command: Dictionary = c.session.inner.commands[-1]
		t.eq(command.kind, "useAbility", "recorded ability command kind")
		t.eq(command.target.unit, "enemy-0", "recorded target unit")
		t.eq(command.target.has("part"), false, "ordinary shot omits part rather than null")
		t.ok(fired.log.any(func(line: Dictionary) -> bool: return line.kind in ["hit", "miss"] and line.text.contains("命中")), "original semantic LogKind and Chinese hit/miss text")
		t.ok(fired.commands.all(func(o: Dictionary) -> bool: return o.key.is_empty() or o.tooltip.ends_with("快捷鍵：" + o.key)), "command shortcut tooltip suffix")
	c.close()
	t.end()
