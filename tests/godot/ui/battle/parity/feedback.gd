extends RefCounted

const Run = preload("res://game/sim/run.gd")
const Controller = preload("res://game/ui/battle/controller.gd")

static func _controller(t: Variant, db: Variant, ai_first: bool = false, seed: int = 1) -> Variant:
	var prepared: Dictionary = Run.scenario_to_setup(db, "scenario/skirmish-whitegloves", 1)
	t.ok(prepared.ok, "original closeSim setup")
	if not prepared.ok: return null
	var sim: Dictionary = prepared.value
	sim.setup.map = {"width": 20, "height": 20, "fill": "terrain/plain", "exits": []}
	sim.setup.units = sim.setup.units.filter(func(u: Dictionary) -> bool: return u.id in ["player-2", "enemy-0"])
	for unit: Dictionary in sim.setup.units:
		unit.pos = {"x": 2, "y": 2} if unit.id == "player-2" else {"x": 3, "y": 2}
		if ai_first: unit.owner = "enemy" if unit.owner == "player" else "player"
		if ai_first and unit.id == "player-2": unit.pos = {"x": 17, "y": 17}
	var built: Dictionary = Controller.create({"db": db, "sim": sim, "seed": seed, "autoAdvance": false})
	t.ok(built.ok, "original closeController created")
	if not built.ok: return null
	if ai_first: built.value.map_view.set_viewport(Rect2i(0, 0, 5, 5))
	return built.value

static func _reachable(t: Variant, c: Variant) -> Dictionary:
	var choices: Dictionary = c.session.query.reachable(c.session.state, c.session.actor())
	t.ok(not choices.is_empty(), "original reachable has first entry")
	if choices.is_empty(): return {"x": 0, "y": 0}
	var xy: PackedStringArray = str(choices.keys()[0]).split(",")
	return {"x": int(xy[0]), "y": int(xy[1])}

static func _settle(t: Variant, c: Variant) -> Dictionary:
	var snap: Dictionary = c.snapshot()
	var steps: int = 0
	while snap.busy != null and steps < 1000:
		steps += 1
		snap = c.dispatch({"type": "step"})
	t.ok(steps < 1000, "original settle limit")
	return snap

static func run(t: Variant, db: Variant) -> void:
	t.begin("feedback/2-manual-busy-settle")
	var c: Variant = _controller(t, db, true)
	if c != null:
		t.ok(c.snapshot().busy != null, "AI remains busy with autoAdvance false")
		t.eq(c.session.inner.commands.size(), 0, "no automatic commands")
		var after: Dictionary = _settle(t, c)
		t.eq(after.busy, null, "manual stepping clears busy")
		t.eq(after.playerTurn, true, "manual stepping reaches player")
		t.eq(after.selected.id, after.activeUnit, "new active player selected")
		t.ok(after.quickMenu != null, "next action menu available")
		c.close()
	t.end()
	t.begin("feedback/3-focus-before-execute")
	c = _controller(t, db, true)
	if c != null:
		var before: int = c.session.inner.commands.size()
		var actor: String = c.session.actor()
		var first: Dictionary = c.dispatch({"type": "step"})
		var pos: Dictionary = c.session.state.units[actor].pos
		var v: Dictionary = first.viewport
		t.eq(c.session.inner.commands.size(), before, "first step only focuses")
		t.ok(pos.x >= v.x and pos.x < v.x + v.w and pos.y >= v.y and pos.y < v.y + v.h, "actor focused in viewport")
		c.dispatch({"type": "step"})
		t.ok(c.session.inner.commands.size() > before, "second step executes unit")
		c.close()
	t.end()
	t.begin("feedback/4-skip-cancel-confirm-epoch")
	for action: String in ["skip", "cancel", "confirm"]:
		c = _controller(t, db, true)
		if c == null: continue
		var epoch: int = c.snapshot().fx.epoch
		var after: Dictionary = c.dispatch({"type": action})
		t.eq(after.busy, null, action + " clears busy")
		t.eq(after.fx.epoch, epoch + 1, action + " increments epoch once")
		t.eq(after.fx.items, [], action + " clears effects")
		c.close()
	t.end()
	t.begin("feedback/5-move-path-log-focus")
	c = _controller(t, db)
	if c != null:
		var from: Dictionary = c.session.state.units[c.session.actor()].pos.duplicate()
		var before: int = c.snapshot().log.filter(func(line: Dictionary) -> bool: return line.kind == "move").size()
		var to := {"x": 2, "y": 4}
		t.ok(c.session.query.path_to(c.session.state, c.session.actor(), to).size() > 1, "original multi-cell path")
		c.dispatch({"type": "beginMove"})
		var after: Dictionary = c.dispatch({"type": "clickCell", "x": 2, "y": 4})
		var paths: Array = after.fx.items.filter(func(fx: Dictionary) -> bool: return fx.kind == "path")
		t.eq(paths.size(), 1, "single merged move path")
		if not paths.is_empty():
			t.eq(paths[0].group, 0, "path group zero")
			t.eq(paths[0].cells[0], from, "path starts at original cell")
			t.eq(paths[0].cells[-1], to, "path ends at destination")
		var lines: Array = after.log.filter(func(line: Dictionary) -> bool: return line.kind == "move")
		t.eq(lines.size(), before + 1, "single merged move log")
		if not lines.is_empty():
			t.ok(lines[-1].text.contains("移動（2，2）→（2，4）"), "exact Chinese move path")
			t.eq(lines[-1].at, to, "log destination")
			t.eq(c.dispatch({"type": "focusLog", "seq": lines[-1].seq}).cursor, to, "log focuses destination")
		c.close()
	t.end()
	for number: int in [7, 8, 9]: _move(t, db, number)
	_attack(t, db)
	_round(t, db)
	_fixed(t, db)

static func _attack(t: Variant, db: Variant) -> void:
	t.begin("feedback/6-hit-miss-attack-floats")
	var hit: bool = false
	var miss: bool = false
	for seed: int in range(1, 31):
		if hit and miss: break
		var c: Variant = _controller(t, db, false, seed)
		if c == null: continue
		var actor: String = c.session.actor()
		var state: Dictionary = c.session.state
		state.units["enemy-0"].motion = {"dx": 0, "dy": 2}
		for pid: Variant in state.units[actor].seats.values():
			if pid != null and not str(pid).is_empty(): state.persons[pid].attrsBase.accuracy = 20
		var chance: Variant = c.session.inner.part_target_info(actor, "ability/reaper-cleave", "enemy-0").chance
		t.ok(chance != null and chance > 0 and chance < 100, "original motion/low accuracy makes uncertain shot")
		c.dispatch({"type": "beginAbility", "ability": "ability/reaper-cleave"})
		var picked: Dictionary = c.dispatch({"type": "clickCell", "x": 3, "y": 2})
		t.eq(picked.mode.kind, "part", "ordinary uncertain shot opens parts")
		if picked.mode.kind != "part":
			c.close()
			continue
		var ordinary: Dictionary = picked.mode.options.filter(func(option: Dictionary) -> bool: return option.part == null)[0]
		t.ok(ordinary.enabled, "ordinary uncertain shot enabled")
		var count: int = c.session.inner.commands.size()
		var after: Dictionary = c.dispatch({"type": "pickPart", "n": ordinary.n})
		t.eq(c.session.inner.commands.size(), count + 1, "one uncertain shot command")
		var command: Dictionary = c.session.inner.commands[-1]
		t.eq(command.kind, "useAbility", "actual ability command")
		t.eq(command.target.unit, "enemy-0", "actual enemy target")
		t.eq(command.target.has("part"), false, "ordinary omits part")
		t.ok(after.log.any(func(line: Dictionary) -> bool: return line.kind in ["hit", "miss"]), "semantic hit/miss log")
		var attacks: Array = after.fx.items.filter(func(fx: Dictionary) -> bool: return fx.kind == "attack")
		t.ok(not attacks.is_empty(), "attack effect exists")
		if not attacks.is_empty():
			var attack: Dictionary = attacks[0]
			t.eq(attack.from, {"x": 2, "y": 2}, "attack from")
			t.eq(attack.to, {"x": 3, "y": 2}, "attack to")
			if attack.hit:
				hit = true
				var damage: Array = after.fx.items.filter(func(fx: Dictionary) -> bool: return fx.kind == "float" and fx.tone == "damage")
				t.ok(not damage.is_empty(), "hit has damage float")
				if not damage.is_empty(): t.ok(RegEx.create_from_string("\\p{Han}.* −\\d").search(damage[0].text) != null, "Chinese part and negative damage")
			else:
				miss = true
				t.ok(after.fx.items.any(func(fx: Dictionary) -> bool: return fx.kind == "float" and fx.tone == "miss" and fx.text == "未命中"), "miss has exact tone/text")
		c.close()
	t.ok(hit and miss, "source seeds cover both hit and miss")
	t.end()

static func _round(t: Variant, db: Variant) -> void:
	t.begin("feedback/10-confirm-round-count-and-clear")
	var built: Dictionary = Controller.create({"db": db, "scenario": "scenario/skirmish-whitegloves", "seed": 1})
	t.ok(built.ok, "original scenario controller")
	if built.ok:
		var c: Variant = built.value
		var round_before: int = c.session.state.round
		var count: int = c.session.inner.commands.size()
		var first: Dictionary = c.dispatch({"type": "endTurn"})
		t.ok(first.confirm != null and first.confirm.text.contains("還有 4 台未行動"), "original four-unit confirmation")
		t.eq(c.session.inner.commands.size(), count, "first end never submits")
		t.eq(c.dispatch({"type": "zoom", "dir": 1}).confirm, null, "other action clears confirmation")
		t.ok(c.dispatch({"type": "endTurn"}).confirm != null, "end reopens confirmation")
		t.eq(c.dispatch({"type": "endTurn"}).confirm, null, "second end accepts confirmation")
		t.ok(c.session.inner.commands.size() > count, "confirmed end submits")
		var after: Dictionary = _settle(t, c)
		t.ok(after.outcome != null or after.round > round_before, "full round settles")
		t.ok(c.session.inner.commands.filter(func(cmd: Dictionary) -> bool: return c.session.state.units[cmd.actor].owner == "player").all(func(cmd: Dictionary) -> bool: return cmd.kind == "end"), "all friendly commands standby")
		c.close()
	var moved: Variant = _controller(t, db)
	if moved != null:
		var to: Dictionary = _reachable(t, moved)
		moved.dispatch({"type": "clickCell", "x": to.x, "y": to.y})
		t.eq(moved.dispatch({"type": "endTurn"}).confirm, null, "already acted single unit does not ask")
		moved.close()
	t.end()

static func _move(t: Variant, db: Variant, number: int) -> void:
	t.begin("feedback/" + str(number) + "-move-followup")
	var c: Variant = _controller(t, db)
	if c != null:
		var actor: String = c.session.actor()
		if number == 9:
			for ability: String in c.session.query.abilities_of(c.session.state, actor): c.session.state.units[actor].cooldowns[ability] = 99
			var commander: String = c.session.query.commander_of(c.session.state, actor)
			c.session.state.persons[commander].pools.ap.cur = 1
		var to: Dictionary = _reachable(t, c)
		if number == 8:
			var cell: Dictionary = c.snapshot().cells.filter(func(p: Dictionary) -> bool: return p.x == to.x and p.y == to.y)[0]
			t.eq(cell.get("highlight"), "reach", "idle highlights reachable")
		var after: Dictionary = c.dispatch({"type": "clickCell", "x": to.x, "y": to.y})
		if number == 7:
			t.eq(after.selected.id, actor, "successful action retains selection")
			t.eq(after.mode.kind, "idle", "successful move idle")
			t.ok(after.quickMenu != null and after.quickMenu.options.any(func(o: Dictionary) -> bool: return o.id == "standby"), "quick menu has standby")
			if after.quickMenu != null: t.eq(after.quickMenu.at, c.session.state.units[actor].pos, "quick menu anchored at actor")
		elif number == 8:
			t.eq(after.mode.kind, "idle", "direct move ends idle")
			t.eq(c.session.state.units[actor].pos, to, "direct move reaches cell")
			t.eq(c.session.inner.commands[0].kind, "move", "first real command move")
		else:
			t.eq(c.session.inner.commands.slice(0, 2).map(func(cmd: Dictionary) -> String: return cmd.kind), ["move", "end"], "exhaustion automatically ends")
			t.eq(after.message, "行動點用完，自動待機", "exact automatic standby feedback")
			t.ok(after.activeUnit != actor, "automatic standby advances actor")
		c.close()
	t.end()

static func _fixed(t: Variant, db: Variant) -> void:
	t.begin("feedback/11-fixed-command-busy-reasons")
	var c: Variant = _controller(t, db, true)
	if c != null:
		var snap: Dictionary = c.snapshot()
		t.eq(snap.commands.slice(0, 7).map(func(cmd: Dictionary) -> String: return cmd.id), ["move", "standby", "defer", "end", "eject", "retreat", "skip"], "fixed command order")
		for id: String in ["move", "standby", "defer", "eject", "retreat"]:
			var option: Dictionary = snap.commands.filter(func(cmd: Dictionary) -> bool: return cmd.id == id)[0]
			t.eq(option.enabled, false, id + " unavailable while AI")
			t.ok(option.reason.contains("敵方回合中"), id + " reason explicit")
		t.eq(snap.commands.filter(func(cmd: Dictionary) -> bool: return cmd.id == "end")[0].enabled, true, "end remains available")
		t.eq(snap.commands.filter(func(cmd: Dictionary) -> bool: return cmd.id == "skip")[0].key, "Esc", "skip key")
		var epoch: int = snap.fx.epoch
		t.ok(c.dispatch({"type": "endTurn"}).confirm != null, "AI turn end asks confirmation")
		c.dispatch({"type": "endTurn"})
		var after: Dictionary = _settle(t, c)
		t.ok(after.round > snap.round or after.outcome != null, "end advances round or outcome")
		t.eq(after.fx.epoch, epoch, "end does not act as skip")
		c.close()
	t.end()
