extends RefCounted

const Ai = preload("res://game/ai/index.gd")
const Agent = preload("res://game/ai/agent.gd")
const Policy = preload("res://game/ai/policy.gd")
const Score = preload("res://game/ai/score.gd")
const Support = preload("res://game/ai/support.gd")
const Adapter = preload("res://game/ai/adapters/rules_adapter.gd")
const Rules = preload("res://game/rules/index.gd")
const CoreQuery = preload("res://game/ai/rules_query.gd")
const Db = preload("res://game/content/content_db.gd")
const Ids = preload("res://game/core/ids.gd")
const Result = preload("res://game/core/result.gd")
const Query = preload("res://tests/godot/ai/effects_query.gd")
const Oracle = preload("res://tests/godot/ai/oracle.gd")

static func run(t: RefCounted) -> bool:
	var loaded := Oracle.load_base()
	t.eq(loaded.errors, [], "AI 效果原始內容")
	if not loaded.errors.is_empty():
		return false
	var fixture := Oracle.read("effects")
	if not Result.is_ok(fixture):
		t.eq(fixture.get("error"), "", "AI 效果 oracle")
		return false
	var base: Variant = loaded.db
	var defs: Dictionary = {}
	for kind: String in Ids.CONTENT_KINDS:
		defs[kind] = {}
		for def: Dictionary in base.all(kind):
			defs[kind][def.id] = def
	var fixtures: Array = fixture.value
	var bounds := _bounds(fixtures.size())
	t.ok(not bounds.is_empty(), "AI effects 有效自然案例切片")
	if bounds.is_empty():
		return false
	print("AI_EFFECTS selection=", bounds, " total=", fixtures.size())
	for index: int in range(bounds[0], bounds[1]):
		var started := Time.get_ticks_usec()
		var failures: int = t.failed
		print("AI_EFFECTS BEGIN index=", index, " name=", fixtures[index].name)
		_case(t, defs, base, fixtures[index])
		print("AI_EFFECTS END index=", index, " failed=", t.failed - failures, " elapsed_us=", Time.get_ticks_usec() - started)
	if not "--ai-effects-skip-tail" in OS.get_cmdline_user_args():
		print("AI_EFFECTS TAIL begin")
		_no_part_aim(t, defs, base, fixtures)
		_support_reentry(t, defs, base, fixtures)
		_relief_rejections(t, base, fixtures)
		print("AI_EFFECTS TAIL end")
	return true


static func _bounds(total: int) -> Array:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--ai-effects-cases="):
			var parts := arg.trim_prefix("--ai-effects-cases=").split(":")
			if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
				return []
			var first := int(parts[0])
			var stop := int(parts[1])
			return [first, stop] if first >= 0 and first <= stop and stop <= total else []
	return [0, total]


static func _case(t: RefCounted, defs: Dictionary, base: Variant, item: Dictionary) -> void:
	var patched := defs.duplicate()
	for patch: Dictionary in item.patches:
		if is_same(patched[patch.kind], defs[patch.kind]):
			patched[patch.kind] = defs[patch.kind].duplicate()
		patched[patch.kind][patch.value.id] = patch.value
	var created := Db.create_content_db(base.packs, base.registries, base.rules, patched)
	if not Result.is_ok(created):
		t.eq(created.get("error"), "", "AI effects DB factory")
		return
	var db: Db = created.value
	var q := Query.new(db)
	q.actor_abilities = item.abilities
	var ctx := Oracle.copy(t, item.initial)
	var before := Oracle.copy(t, item.initial)
	if ctx.is_empty() or before.is_empty():
		return
	var label := "%s [戰鬥 RNG %s / %s，AI RNG %s / %s]" % [item.name, ctx.view.rng, before.view.rng, ctx.rng, before.rng]
	ctx["q"] = q
	var agent := Agent.create_agent("a", "tactical")
	var policy := Ai.get_policy("tactical")
	var candidates: Variant = policy.propose.call(ctx, agent)
	if not Oracle.equal(t, candidates, item.scored.map(func(row: Dictionary) -> Dictionary: return row.c), label + " 候選"):
		return
	var scored: Array = []
	for candidate: Dictionary in candidates:
		scored.append({"c": candidate, "score": Score.score_candidate(ctx, agent, candidate)})
	Oracle.equal(t, scored, item.scored, label + " 全部分數")
	for sample: Dictionary in item.samples:
		Oracle.equal(t, Score.score_candidate(ctx, agent, sample.candidate), sample.score, label + " 指定候選分數")
		Oracle.equal(t, Score.preview_outcome(q, ctx.view, sample.candidate.cmd, sample.candidate.get("move")), sample.preview, label + " 指定候選預覽")
	ctx.erase("q")
	Oracle.equal(t, ctx, before, label + " 完整輸入與亂數維持")
	var choice: Variant = Policy.select_candidate(ctx.rng, scored, 1)
	Oracle.equal(t, {"choice": choice, "scored": scored}, {"choice": item.choice, "scored": item.scored}, label + " 選擇與候選引用")


static func _fixture(fixtures: Array, label: String) -> Dictionary:
	for item: Dictionary in fixtures:
		if item.name == label:
			return item
	return {}


static func _no_part_aim(t: RefCounted, defs: Dictionary, base: Variant, fixtures: Array) -> void:
	var item := _fixture(fixtures, "aim-geometry-false")
	if item.is_empty():
		t.ok(false, "無 partAim 測試資料")
		return
	var patched := defs.duplicate()
	for patch: Dictionary in item.patches:
		patched[patch.kind] = defs[patch.kind].duplicate()
		patched[patch.kind][patch.value.id] = patch.value.duplicate(true)
	patched.ability["base:ability/aim-test"].erase("partAim")
	var created := Db.create_content_db(base.packs, base.registries, base.rules, patched)
	if not Result.is_ok(created):
		t.eq(created.get("error"), "", "AI aim DB factory")
		return
	var q := Query.new(created.value)
	q.actor_abilities = item.abilities
	q.allow_any = true
	var ctx := Oracle.copy(t, item.initial)
	if ctx.is_empty():
		return
	ctx["q"] = q
	var candidates: Variant = Ai.get_policy("tactical").propose.call(ctx, Agent.create_agent("a", "tactical"))
	t.ok(candidates is Array and candidates.any(func(c: Dictionary) -> bool: return c.cmd.kind == "useAbility"), "無 partAim 能力仍提出不瞄候選")
	if candidates is Array:
		t.ok(candidates.all(func(c: Dictionary) -> bool: return not c.cmd.get("target", {}).has("part")), "即使合法性放行也不提出未授權瞄準")


static func _support_reentry(t: RefCounted, defs: Dictionary, base: Variant, fixtures: Array) -> void:
	var guard := "base:ability/kx-shield-raise"
	var copy := "base:ability/support-copy"
	var item := _fixture(fixtures, "defense-threat-" + guard + "-false")
	if item.is_empty():
		t.ok(false, "Wait 支援測試資料")
		return
	var patched := defs.duplicate()
	patched["ability"] = defs.ability.duplicate()
	patched["frame"] = defs.frame.duplicate()
	patched.ability[copy] = defs.ability[guard].merged({"id": copy, "cooldown": 0}, true)
	for patch: Dictionary in item.patches:
		var altered: Dictionary = patch.value.duplicate(true)
		altered["innateAbilities"] = [guard, copy]
		patched.frame[altered.id] = altered
	var created := Db.create_content_db(base.packs, base.registries, base.rules, patched)
	if not Result.is_ok(created):
		t.eq(created.get("error"), "", "AI effects DB factory")
		return
	var db: Db = created.value
	var q := Query.new(db)
	q.actor_abilities = [guard, copy]
	var env := Oracle.copy(t, item.initial)
	if env.is_empty():
		return
	env["q"] = q
	var exec := Adapter.create_rules_exec(db)
	env["exec"] = func(s: Dictionary, cmd: Dictionary) -> Dictionary:
		var result: Dictionary = exec.call(s, cmd)
		if result.ok and cmd.kind == "useAbility":
			env.params["waitScore"] = 100
		return result
	var agent := Agent.create_agent("a", "tactical")
	var commands: Variant = Agent.take_turn(env, agent, {"maxActions": 2})
	if not commands is Array:
		t.eq(commands, [], "支援 Wait 回合正常")
		return
	var casts: Array = commands.filter(func(cmd: Dictionary) -> bool: return cmd.kind == "useAbility")
	t.ok(not casts.is_empty(), "受威脅選支援")
	t.ok(commands.any(func(cmd: Dictionary) -> bool: return cmd.kind == "wait"), "同輪 Wait 重入")
	if casts.is_empty():
		return
	var ability: String = casts[0].ability
	var s: Dictionary = env.s
	s.rt["active"] = "a"
	env.params["waitScore"] = 0
	var remembered: Dictionary = agent.memory.supportUsed.duplicate(true)
	Support.remember_support(agent, s.round, ability)
	Oracle.equal(t, agent.memory.supportUsed, remembered, "同輪支援記憶冪等")
	var candidates: Variant = Ai.get_policy("tactical").propose.call(env, agent)
	t.ok(candidates is Array and candidates.all(func(c: Dictionary) -> bool:
		return c.cmd.kind != "useAbility" or c.cmd.ability != ability), "重入不重提已用支援")
	var target := {"cmd": {"kind": "useAbility", "actor": "a", "ability": copy, "target": {"unit": "a"}}}
	t.eq(Score.score_candidate(env, agent, target), -INF, "refresh 同效果沒有價值")
	var effects: Array = s.units.a.effects.filter(func(effect: Dictionary) -> bool:
		return "bulwark" in effect.effect or "shield" in effect.effect)
	if effects.is_empty():
		t.ok(false, "支援應在單位留下效果")
		return
	var removed: Variant = Rules.remove_effect({"db": db, "s": s}, effects[0].uid, "test-expire")
	if CoreQuery.failed(removed):
		t.eq(removed.get("error"), "", "支援效果過期")
		return
	s["round"] += 1
	s.persons.pa.pools.ap["cur"] = 8
	var score: Variant = Score.score_candidate(env, agent, target)
	t.ok(not CoreQuery.failed(score) and score > 0, "效果過期且進入下輪可再施放支援")


static func _relief_rejections(t: RefCounted, db: Variant, fixtures: Array) -> void:
	var ability := "base:ability/m2-relieve-ally"
	var item := _fixture(fixtures, "relief-high")
	if item.is_empty():
		t.ok(false, "卸燼拒絕測試資料")
		return
	var defs: Dictionary = {}
	for kind: String in Ids.CONTENT_KINDS:
		defs[kind] = {}
		for def: Dictionary in db.all(kind):
			defs[kind][def.id] = def
	for patch: Dictionary in item.patches:
		defs[patch.kind][patch.value.id] = patch.value
	var created := Db.create_content_db(db.packs, db.registries, db.rules, defs)
	if not Result.is_ok(created):
		t.eq(created.get("error"), "", "AI relief DB factory")
		return
	var q := Query.new(created.value)
	q.actor_abilities = item.abilities
	var s := Oracle.copy(t, item.initial.s)
	if s.is_empty():
		return
	s.units.c["pos"] = {"x": 12, "y": 3}
	var far: Variant = q.check_ability(s, "a", ability, {"unit": "c"})
	t.ok(far is Dictionary and far.has("code") and not CoreQuery.failed(far), "卸燼超射程明確拒絕")
	s.units.c["pos"] = {"x": 3, "y": 3}
	s.persons.pa.pools.ap["cur"] = 2
	var ap: Variant = q.check_ability(s, "a", ability, {"unit": "c"})
	t.ok(ap is Dictionary and ap.has("code") and not CoreQuery.failed(ap), "卸燼 AP 不足明確拒絕")
	var frame: Dictionary = db.require_def("frame", "frame/cn-yoke-i")
	if not Result.is_ok(frame):
		t.eq(frame.get("error"), "", "卸燼來源機型")
		return
	var setup := {"id": "broken-support", "map": {"width": 5, "height": 5, "fill": "terrain/plain", "exits": []},
		"objectives": [], "units": [
			{"id": "a", "owner": "player", "frame": "frame/cn-yoke-i", "components": frame.value.defaultLoadout,
				"pos": {"x": 1, "y": 1}, "persons": [{"id": "p", "def": "person/ren-kasai", "seat": "pilot"}]},
			{"id": "b", "owner": "enemy", "frame": "frame/bulwark-i", "pos": {"x": 4, "y": 4}}]}
	var made: Variant = Rules.create_battle(db, setup, 1)
	if not Result.is_ok(made):
		t.eq(made.get("error"), "", "卸燼毀損來源情境")
		return
	var real := Adapter.create_rules_query(db)
	var available: Variant = real.abilities_of(made.value, "a")
	t.ok(available is Array and ability in available, "部件完好提供卸燼")
	for part: Dictionary in made.value.units.a.parts.values():
		part["broken"] = true
	var broken: Variant = real.abilities_of(made.value, "a")
	t.ok(broken is Array and not ability in broken, "移除毀損部件提供的卸燼")
