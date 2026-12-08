extends RefCounted

const Fixture = preload("res://tests/godot/ui/battle/parity/fixture.gd")
const Controller = preload("res://game/ui/battle/controller.gd")
const Parts = preload("res://tests/godot/ui/battle/parity/parts.gd")

static func run(t: Variant, db: Variant) -> void:
	var c: Variant = Parts._source_controller(t, db)
	if c == null: return
	var s: Dictionary = c.session.state
	var actor: String = c.session.actor()
	t.begin("controller/feature-attack-and-rejected-recovery")
	var at := {"x": s.units[actor].pos.x + 1, "y": s.units[actor].pos.y}
	s.map.terrain[int(at.y) * int(s.map.width) + int(at.x)] = "terrain/ruin-wall"
	s.map.featureHp["%s,%s" % [at.x, at.y]] = 60
	c.dispatch({"type": "beginAbility", "ability": "ability/mx-head-vulcan"})
	var fired: Dictionary = c.dispatch({"type": "clickCell", "x": at.x, "y": at.y})
	t.eq(fired.message, "", "feature attack succeeds without rejection")
	t.ok(s.map.featureHp["%s,%s" % [at.x, at.y]] < 60, "formal feature HP damaged")
	var attacks: Array = c.session.inner.commands.filter(func(cmd: Dictionary) -> bool: return cmd.kind == "useAbility")
	t.ok(not attacks.is_empty(), "ability command recorded")
	if not attacks.is_empty(): t.eq(attacks[-1].target, {"cell": at}, "feature targeted by cell without part confirmation")
	var before: String = str(s)
	var denied: Dictionary = c.dispatch({"type": "interact", "object": "missing-object"})
	t.ok(not denied.message.is_empty(), "missing object rejected visibly")
	t.eq(str(s), before, "rejected recovery leaves whole state unchanged")
	t.end()
	c.close()
	c = Parts._source_controller(t, db)
	if c == null: return
	s = c.session.state
	actor = c.session.actor()
	t.begin("controller/object-yield-and-range")
	s.map.objects = [{"id": "scrap-ui", "name": "測試殘骸", "kind": "wreck", "at": {"x": 19, "y": 19}, "salvage": {"metal": 2}}]
	var inspected: Dictionary = c.dispatch({"type": "hoverCell", "x": 19, "y": 19})
	t.ok(inspected.inspect.objects[0].note.contains("metal +2"), "public object yield readable")
	var option: Dictionary = Fixture.option(c, "interact:scrap-ui")
	t.eq(option.enabled, false, "distant recovery disabled")
	t.ok(option.reason.contains("射程"), "distant recovery explains range")
	t.ok(option.tooltip.contains("AP 1"), "recovery action point cost shown")
	t.end()
	c.close()
	c = Parts._source_controller(t, db)
	if c == null: return
	s = c.session.state
	actor = c.session.actor()
	t.begin("controller/resupply-state-and-disappearance")
	var unit: Dictionary = s.units[actor]
	s.map.objects = [{"id": "supply-ui", "name": "流光匣", "kind": "pickup", "at": unit.pos.duplicate(), "effects": ["effect/battlefield-resupply"]}]
	unit.pools.charge.cur = unit.pools.charge.max
	before = str(s)
	denied = c.dispatch({"type": "interact", "object": "supply-ui"})
	t.ok(not denied.message.is_empty(), "full charge rejects resupply")
	t.eq(str(s), before, "rejected full pool does not spend AP or mutate anything")
	unit.pools.charge.cur = 10
	var recovered: Dictionary = c.dispatch({"type": "interact", "object": "supply-ui"})
	t.eq(recovered.message, "", "needed supply succeeds")
	t.eq(unit.pools.charge.cur, 30, "formal resupply amount")
	var cells: Array = recovered.cells.filter(func(cell: Dictionary) -> bool: return cell.x == unit.pos.x and cell.y == unit.pos.y)
	t.eq(cells[0].objects.size(), 0, "recovered marker disappears")
	t.eq(recovered.commands.any(func(cmd: Dictionary) -> bool: return cmd.id == "interact:supply-ui"), false, "recovered action disappears")
	before = str(s)
	c.dispatch({"type": "interact", "object": "supply-ui"})
	t.eq(str(s), before, "duplicate recovery cannot change state")
	t.end()
	c.close()
	t.begin("controller/official-support-fire-one-click")
	var official: Dictionary = Controller.create({"db": db, "scenario": "scenario/playable-battlefield", "seed": 1})
	t.ok(official.ok, "official battlefield creates")
	if official.ok:
		c = official.value
		s = c.session.state
		actor = c.session.actor()
		var commander: String = c.session.query.commander_of(s, actor)
		var ap: Variant = s.persons[commander].pools.ap.cur
		var ability: Dictionary = db.get_def("ability", "ability/battlefield-support")
		t.ok(ability.id in c.session.query.abilities_of(s, actor), "formal operator has support fire")
		t.eq(c.dispatch({"type": "beginAbility", "ability": ability.id}).mode.kind, "target", "normal support targeting")
		var count: int = c.session.inner.commands.size()
		var reply: Dictionary = c.dispatch({"type": "clickCell", "x": 4, "y": 3})
		t.eq(reply.mode.kind, "idle", "one click completes feature attack")
		t.eq(reply.message, "", "support attack has no rejection")
		t.eq(s.map.featureHp["4,3"], 40, "formal wall HP after support fire")
		t.eq(s.persons[commander].pools.ap.cur, ap - 2, "formal support AP cost")
		t.eq(c.session.inner.commands.size(), count + 1, "no second confirmation command")
		c.close()
	t.end()
