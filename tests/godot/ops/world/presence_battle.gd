extends RefCounted
const Rules = preload("res://game/rules/index.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Fixture = preload("res://tests/godot/ops/world/presence_fixture.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")

static func _protected(t: RefCounted, db: RefCounted) -> bool:
	var prepared := Fixture.create(db)
	if not Fixture.no_error(t, prepared, "presence original battle starts"): return false
	var ctx: Dictionary = prepared.value.ctx
	var query: RefCounted = load("res://game/ai/adapters/rules_adapter.gd").create_rules_query(db)
	var before := Clone.clone_value(ctx.s.units.lord.parts)
	if not Fixture.no_error(t, before, "presence before parts clone"): return false
	t.eq(Rules.current_actor(ctx.s), "p", "presence：不入隊列／不行動、阻格，單體／部位／AoE 與偽造指令均不能傷牠")
	t.eq("lord" in ctx.s.order, false, "presence absent from turn queue")
	t.eq(query.is_active(ctx.s, "lord"), false, "presence query inactive")
	t.eq(Rules.unit_at(ctx, {"x": 2, "y": 1}), "lord", "presence blocks occupied cell")
	for target: Dictionary in [{"unit": "lord"}, {"unit": "lord", "part": "heart"}]:
		var rejected: Variant = Rules.check_ability(ctx, "p", "ability/reaper-cleave", target)
		t.ok(rejected is Dictionary and rejected.get("code") == "bad-target", "presence whole and part targeting rejected")
	t.eq(Rules.try_command(ctx, {"kind": "useAbility", "actor": "p", "ability": "ability/reaper-cleave", "target": {"unit": "lord"}}).ok, false, "forged presence attack rejected")
	t.eq(Rules.try_command(ctx, {"kind": "end", "actor": "lord"}).ok, false, "presence cannot act")
	Rules.try_command(ctx, {"kind": "move", "actor": "p", "path": [{"x": 2, "y": 1}]})
	t.eq(Compare.first_difference(ctx.s.units.p.pos, {"x": 1, "y": 1}), "", "presence blocks movement")
	if not Fixture.no_error(t, Rules.resolve_ability(ctx, "e", "ability/kx-spine-sweep", {"cell": {"x": 2, "y": 1}}), "presence area attack resolves"): return false
	t.eq(Compare.first_difference(ctx.s.units.lord.parts, before.value), "", "presence immune to area damage")
	var forced := Fixture.setup(db)
	if not forced.ok: return false
	forced.value.objectives.append({"kind": "killTarget", "params": {"unit": "lord"}, "for": "player", "onComplete": "win"})
	var invalid: Dictionary = Rules.create_battle(db, forced.value, 1)
	t.ok(not invalid.ok and "在場單位不可" in invalid.get("error", ""), "presence cannot be forced objective target")
	return true

static func _aura(t: RefCounted, db: RefCounted) -> bool:
	var prepared := Fixture.create(db)
	if not Fixture.no_error(t, prepared, "presence aura battle starts"): return false
	var ctx: Dictionary = prepared.value.ctx
	for id: String in ["p", "e"]:
		var effects: Array = ctx.s.units[id].effects.filter(func(effect: Dictionary) -> bool: return effect.effect == "base:effect/kx-tidal-dread")
		t.ok(not effects.is_empty(), "presence：敵我沿用潮懼 -10，wait resumed 不重施；勝負與戰果忽略在場者 " + id)
		if effects.is_empty(): return false
		t.eq(effects[0].source, "lord", "presence aura source")
		var contribs: Array = ctx.s.units[id].contribs.filter(func(c: Dictionary) -> bool: return c.id in effects[0].contribIds)
		t.ok(not contribs.is_empty() and contribs[0].value == -10, "presence aura negative ten")
	var count: int = ctx.s.log.events.filter(func(e: Dictionary) -> bool: return e.type == "EffectApplied").size()
	if not Fixture.no_error(t, Rules.begin_turn(ctx, "p", true), "resume existing turn"): return false
	t.eq(ctx.s.log.events.filter(func(e: Dictionary) -> bool: return e.type == "EffectApplied").size(), count, "resumed turn does not reapply aura")
	Rules.rt(ctx.s).unitStatus["e"] = "dead"
	t.eq(Rules.objective_done(ctx, {"kind": "eliminate", "params": {}, "for": "player", "onComplete": "win"}), true, "elimination ignores presence")
	Rules.rt(ctx.s)["outcome"] = {"winner": "player", "reason": "survive"}
	var result: Variant = Rules.battle_result(ctx)
	if result == null or not Fixture.no_error(t, result, "presence ignored by outcome"): return false
	t.eq(result.units.any(func(unit: Dictionary) -> bool: return unit.id == "lord"), false, "battle result omits unengaged presence")
	t.eq(Fixture.termination_issues(ctx), [], "all original termination invariant checks")
	return true

static func _engage(t: RefCounted, db: RefCounted) -> bool:
	var second := Fixture.create(db)
	if not Fixture.no_error(t, second, "nonengageable fixture"): return false
	t.eq(Rules.try_command(second.value.ctx, {"kind": "engagePresence", "actor": "p", "target": "lord"}).ok, false, "phase two refuses engagement")
	var prepared := Fixture.create(db, true)
	if not Fixture.no_error(t, prepared, "gate engagement fixture"): return false
	var ctx: Dictionary = prepared.value.ctx
	var pools := Clone.clone_value(ctx.s.units.p.pools)
	if not pools.ok: return false
	t.eq(Rules.can_capture(ctx, "lord"), false, "unengaged lord cannot be captured")
	t.eq(Rules.try_command(ctx, {"kind": "engagePresence", "actor": "p", "target": "lord"}).ok, true, "迎戰：拍二拒絕，gate 顯式命令只插隊一次、不扣 AP、不搶目前回合")
	t.eq(Rules.current_actor(ctx.s), "p", "engagement does not steal current turn")
	t.eq(Compare.first_difference(ctx.s.units.p.pools, pools.value), "", "engagement costs no AP")
	t.eq(Rules.rt(ctx.s).unitStatus.lord, "active", "engaged lord becomes active")
	t.eq(ctx.s.order.filter(func(id: String) -> bool: return id == "lord").size(), 1, "engaged lord enters queue once")
	for kind: String in ["killTarget", "capture"]:
		t.ok(Rules.rt(ctx.s).objectives.any(func(o: Dictionary) -> bool: return o.kind == kind and o.params.get("unit") == "lord"), "engagement adds " + kind)
	t.eq(Rules.try_command(ctx, {"kind": "engagePresence", "actor": "p", "target": "lord"}).ok, false, "second engagement rejected")
	t.eq(ctx.s.log.events.filter(func(e: Dictionary) -> bool: return e.type == "PresenceEngaged").size(), 1, "engagement event once")
	t.eq(Rules.can_capture(ctx, "lord"), false, "engagement preserves capture body conditions")
	if not Fixture.no_error(t, Rules.kill_unit(ctx, "lord", "p"), "kill engaged lord"): return false
	for id: String in ["p", "e"]: t.eq(ctx.s.units[id].effects.any(func(e: Dictionary) -> bool: return e.effect == "base:effect/kx-tidal-dread"), false, "death stops aura " + id)
	return true

static func _capture(t: RefCounted, db: RefCounted) -> bool:
	var prepared := Fixture.create(db, true)
	if not Fixture.no_error(t, prepared, "capture original fixture"): return false
	var ctx: Dictionary = prepared.value.ctx
	t.eq(Rules.try_command(ctx, {"kind": "engagePresence", "actor": "p", "target": "lord"}).ok, true, "capture engages lord")
	var species: Dictionary = db.require_def("species", "species/tidespine")
	if not Fixture.no_error(t, species, "original tidespine capture condition"): return false
	var parts: Variant = Rules.part_defs(ctx, "lord")
	if not Fixture.no_error(t, parts, "original tidespine parts"): return false
	for part: Dictionary in parts:
		if not part.functions.any(func(fn: String) -> bool: return fn in species.value.capture.requireBroken): continue
		var state: Dictionary = ctx.s.units.lord.parts[part.id]; state["broken"] = true
		for layer: Dictionary in state.layers: layer["broken"] = true; layer["hp"] = 0
	t.eq(Rules.can_capture(ctx, "lord"), true, "捕捉：保留潮脊原部位條件，首次成功即 runtime 鎖定並停止光環")
	if not Fixture.no_error(t, Rules.capture(ctx, "p", "lord"), "capture lord"): return false
	t.eq(Rules.rt(ctx.s).presences.lord.captureLocked, true, "capture locks runtime")
	t.eq(Rules.can_capture(ctx, "lord"), false, "locked lord cannot be captured again")
	if not Fixture.no_error(t, Rules.capture(ctx, "p", "lord"), "second capture harmless"): return false
	t.eq(ctx.s.log.events.filter(func(e: Dictionary) -> bool: return e.type == "Captured").size(), 1, "capture event once")
	for id: String in ["p", "e"]: t.eq(ctx.s.units[id].effects.any(func(e: Dictionary) -> bool: return e.effect == "base:effect/kx-tidal-dread"), false, "capture stops aura " + id)
	var result: Variant = Rules.battle_result(ctx)
	t.ok(result is Dictionary and not Fixture.failed(result), "capture yields result")
	if not result is Dictionary or Fixture.failed(result): return false
	var captured: Array = result.units.filter(func(unit: Dictionary) -> bool: return unit.id == "lord")
	t.ok(captured.size() == 1 and captured[0].get("monster") == "base:monster/tidespine-chittagong", "captured result preserves named monster")
	return true

static func run(t: RefCounted, db: Variant = null) -> bool:
	if db == null:
		print("OPS_PRESENCE load base")
		var loaded: Dictionary = load("res://game/platform/content_files.gd").load_content_dirs(["res://content/base"])
		t.eq(loaded.errors, [], "presence full original core content")
		if not loaded.errors.is_empty() or loaded.db == null: return false
		db = loaded.db
	for test: Callable in [_protected, _aura, _engage, _capture]:
		if not test.call(t, db): return false
	return load("res://tests/godot/ops/world/presence_save.gd").run(t, db)
