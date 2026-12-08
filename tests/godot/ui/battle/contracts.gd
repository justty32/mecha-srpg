extends RefCounted

const Native = preload("res://game/sim/session.gd")
const Run = preload("res://game/sim/run.gd")
const Controller = preload("res://game/ui/battle/controller.gd")
const Shortcuts = preload("res://game/ui/battle/shortcuts.gd")

static func run(t: Variant, db: Variant) -> void:
	print("BATTLE_UI BEGIN close contracts")
	var setup: Dictionary = Run.scenario_to_setup(db, "scenario/skirmish-whitegloves", 1, {"rounds": 1})
	t.ok(setup.ok, "close setup")
	if not setup.ok: return
	var sim: Dictionary = setup.value
	sim.setup.map = {"width": 8, "height": 8, "fill": "terrain/plain", "exits": []}
	sim.setup.units = sim.setup.units.filter(func(u: Dictionary) -> bool: return u.id in ["player-2", "enemy-0"])
	for unit: Dictionary in sim.setup.units:
		unit.pos = {"x": 2 if unit.id == "player-2" else 3, "y": 2}
	var created: Dictionary = Native.create_session({"db": db, "sim": sim, "seed": 1, "human": ["player"], "maxSteps": 10000})
	t.ok(created.ok, "close formal session")
	if not created.ok: return
	var native: Variant = created.value
	var built: Dictionary = Controller.create({"session": native, "title": "近接測試"})
	t.ok(built.ok, "borrowed formal session")
	if not built.ok: return
	var c: Variant = built.value
	print("BATTLE_UI BEGIN targeting")
	t.ok(is_same(c.session.inner, native), "embedded exact session identity")
	var initial: Dictionary = c.snapshot()
	t.eq(initial.error, "", "close snapshot has no errors")
	var before: String = str(native.state)
	var target: Dictionary = c.dispatch({"type": "beginAbility", "ability": "ability/reaper-cleave"})
	t.eq(target.mode.kind, "target", "ability enters target mode")
	t.eq(str(native.state), before, "begin/target preview does not change formal state")
	t.ok(target.cells.any(func(cell: Dictionary) -> bool: return cell.x == 3 and cell.y == 2 and cell.get("highlight") == "target"), "visible legal target highlighted")
	var picked: Dictionary = c.dispatch({"type": "clickCell", "x": 3, "y": 2})
	t.eq(picked.mode.kind, "part", "click opens part selector")
	if picked.mode.kind == "part":
		t.eq(c.dispatch({"type": "hoverCell", "x": 0, "y": 0}).partsUnit.id, "enemy-0", "hover preserves aimed unit")
		var count: int = native.commands.size()
		c.dispatch({"type": "pickPart", "n": 999})
		t.eq(native.commands.size(), count, "invalid part never submitted")
		for option: Dictionary in picked.mode.options:
			var command := {"kind": "useAbility", "actor": native.current_actor(), "ability": "ability/reaper-cleave", "target": {"unit": "enemy-0"}}
			if option.part != null: command.target["part"] = option.part
			var preview: Dictionary = native.preview(command)
			if preview.result.ok:
				for event: Dictionary in preview.result.events:
					if event.type in ["Hit", "Miss"] and event.payload.get("target") == "enemy-0":
						t.eq(option.chance, event.payload.chance, "part chance equals formal preview")
						break
			t.ok(not option.protection.is_empty(), "part protection visible")
			t.ok(option.aimNote.contains("誤差圓"), "part geometry notes")
		c.dispatch({"type": "cancel"})
		t.eq(c.mode.kind, "target", "part cancel returns target")
		c.dispatch({"type": "clickCell", "x": 3, "y": 2})
		var first: Dictionary = c.mode.options.filter(func(o: Dictionary) -> bool: return o.enabled)[0]
		var attacked: Dictionary = c.dispatch({"type": "abilitySlot", "n": first.n})
		t.eq(native.commands[count].kind, "useAbility", "number submits ability")
		t.ok(attacked.log.any(func(line: Dictionary) -> bool: return line.text.contains("命中")), "attack Chinese event log")
		t.ok(attacked.fx.items.any(func(item: Dictionary) -> bool: return item.kind == "attack"), "attack presentation")
	var observed: Dictionary = c.units.unit("enemy-0")
	var knowledge: Dictionary = native.state.knowledge.player
	knowledge.lastSeen["enemy-0"] = {"cell": native.state.units["enemy-0"].pos.duplicate(), "round": native.state.round}
	knowledge.visible = []
	var stale: Dictionary = c.units.unit("enemy-0")
	t.eq(stale.parts, observed.parts, "last seen protection retained")
	t.eq(stale.pools + stale.persons + stale.effects, [], "enemy private pools/people/effects masked")
	t.ok(stale.stale, "last seen marked stale")
	var s: Dictionary = c.snapshot()
	s.busy = {"actor": "enemy-0"}
	t.ok(Shortcuts.catalog(s).all(func(o: Dictionary) -> bool: return not o.enabled), "busy blocks shortcuts")
	s.busy = null
	s.confirm = {"action": "endTurn"}
	t.ok(Shortcuts.catalog(s).all(func(o: Dictionary) -> bool: return not o.enabled), "confirmation blocks shortcuts")
	s.commands.append({"id": "move", "action": {"type": "eject"}, "enabled": true})
	t.ok(not Shortcuts.catalog(s).any(func(o: Dictionary) -> bool: return o.action.type == "eject"), "shortcut action allowlist rejects spoof")
	var adapter_reference: WeakRef = weakref(c.session)
	c.close()
	c.close()
	built.clear()
	c = null
	t.eq(adapter_reference.get_ref(), null, "close releases adapter observer cycles")
	print("BATTLE_UI END targeting BEGIN spectate")
	var ai: Dictionary = Native.create_session({"db": db, "sim": sim, "seed": 1, "human": [], "maxSteps": 10000})
	if not ai.ok:
		t.ok(false, "spectate session")
		return
	var watched: Dictionary = Controller.create({"session": ai.value})
	if not watched.ok:
		t.ok(false, "spectate controller")
		return
	var spectator: Variant = watched.value
	var count_before: int = ai.value.commands.size()
	spectator.dispatch({"type": "step"})
	t.eq(ai.value.commands.size(), count_before, "first AI step focuses only")
	spectator.dispatch({"type": "step"})
	t.ok(ai.value.commands.size() > count_before, "second AI step executes formal command")
	var settled: Dictionary = spectator.dispatch({"type": "skip"})
	print("BATTLE_UI END spectate skip BEGIN independent run")
	t.ok(settled.outcome != null, "spectate skip reaches outcome")
	t.eq(settled.fx.items, [], "skip clears presentation")
	var expected: Dictionary = Run.run_battle({"db": db, "sim": sim, "seed": 1, "maxSteps": 10000})
	t.ok(expected.ok, "spectate independent formal run")
	if expected.ok:
		t.eq(ai.value.commands, expected.value.commands, "spectate commands equal run")
		t.eq(ai.value.hash().value, expected.value.hash, "spectate hash equals run")
	spectator.close()
	print("BATTLE_UI END close contracts")
