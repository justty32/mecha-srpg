extends RefCounted

const Ai = preload("res://game/ai/index.gd")
const Agent = preload("res://game/ai/agent.gd")
const Search = preload("res://game/ai/search.gd")
const Score = preload("res://game/ai/score.gd")
const Strategy = preload("res://game/ai/strategy.gd")
const Danger = preload("res://game/ai/danger.gd")
const Policy = preload("res://game/ai/policy.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")
const Oracle = preload("res://tests/godot/ai/oracle.gd")
const Query = preload("res://game/ai/rules_query.gd")
const Files = preload("res://game/platform/content_files.gd")
const Stub = preload("res://tests/godot/ai/stub_rules.gd")
const Result = preload("res://game/core/result.gd")

const RIFLE := "stub:ability/rifle"

static func run(t: RefCounted) -> bool:
	var data := Oracle.read("turns")
	var defs := Files.read_json("res://tests/godot/fixtures/ai/abilities.json")
	if not Result.is_ok(data) or not Result.is_ok(defs):
		return false
	var q := Stub.new(defs.value)
	var state: Dictionary = data.value[0].before
	_flee(t, _context(q, state))
	_engage(t, q, state)
	_leash_and_berserk(t, q, state)
	_eject(t, _context(q, state))
	_mixed(t, q, state)
	_third_party(t, q, state)
	return true


static func _context(q: Variant, state: Dictionary) -> Dictionary:
	var s := state.duplicate(true)
	s.map["width"] = 40
	s.map["height"] = 3
	s.units.a["pos"] = {"x": 1, "y": 1}
	s.units.b["pos"] = {"x": 4, "y": 1}
	s.units.mate["pos"] = {"x": 2, "y": 1}
	s.units.a["controlMode"] = "pilot"
	s.units.b["controlMode"] = "pilot"
	s.stub.units.a["abilities"] = [RIFLE]
	s.stub.units.b["abilities"] = []
	s.stub.units.a["perception"] = 40
	s.rt["exits"] = [{"x": 0, "y": 1}]
	var ctx := {"q": q, "s": s, "slot": "blue", "params": {"band": 1, "maxMoves": 1}, "danger": {}, "assignment": null, "rng": s.rng.duplicate(),
		"exec": q.exec}
	_refresh(ctx)
	return ctx


static func _refresh(ctx: Dictionary) -> void:
	ctx["know"] = Knowledge.update_knowledge(ctx.q, ctx.s, ctx.slot, Knowledge.empty_knowledge())
	ctx["view"] = Knowledge.masked_state(ctx.q, ctx.s, ctx.slot, ctx.know)


static func _flee(t: RefCounted, ctx: Dictionary) -> void:
	var s: Dictionary = ctx.s
	for id: String in ["b", "mate"]:
		s.units.erase(id)
	var agent := Agent.create_agent("a", "flee")
	s.units.a["pos"] = {"x": 33, "y": 1}
	s.units.a.pools.ap["cur"] = 3
	ctx.params["fleeExitDistance"] = 1
	_refresh(ctx)
	var commands: Variant = Agent.take_turn(ctx, agent)
	if commands is Array:
		t.eq(commands.filter(func(cmd: Dictionary) -> bool: return cmd.kind == "move").size(), 1, "遠出口仍選一步")
		t.eq(s.units.a.pos.x, 30, "遠 33 格朝出口")
	else:
		t.ok(false, "遠出口回合應完成")
	s.units.a["pos"] = {"x": 33, "y": 1}
	ctx.params = {"fleeExitDistance": 0, "dangerK": 1}
	ctx["danger"] = {"33,1": 5, "32,1": 2}
	_refresh(ctx)
	var flee := Ai.get_policy("flee")
	var move := {"cmd": {"kind": "move", "actor": "a", "path": [{"x": 32, "y": 1}]}}
	t.eq(flee.score.call(ctx, agent, move), 3, "相對危險評分")
	s.units.a["pos"] = {"x": 0, "y": 1}
	s.rt["exits"] = []
	s.rt["exitsBySlot"] = {"blue": [{"x": 9, "y": 1}], "red": [{"x": 0, "y": 1}]}
	ctx["slot"] = "red"
	ctx["view"] = s.duplicate(true)
	for x: int in [0, 9]:
		ctx.view.units.a.pos["x"] = x
		var exits: Variant = flee.propose.call(ctx, agent)
		t.ok(exits is Array and exits.any(func(c: Dictionary) -> bool: return c.cmd.kind == "retreat") == (x == 9), "撤退用 actor.owner 出口，與 ctx.slot 不同")
	ctx["slot"] = "blue"
	ctx.params["fleeRetreat"] = 77
	for id: String in ["flee", "tactical"]:
		var policy := Ai.get_policy(id)
		for mode: String in ["empty-slot", "no-retreat", "legacy"]:
			s.rt.erase("exitsBySlot")
			s.rt["noRetreat"] = mode == "no-retreat"
			if mode == "empty-slot":
				s.rt["exitsBySlot"] = {"blue": []}
			_refresh(ctx)
			var candidates: Variant = policy.propose.call(ctx, Agent.create_agent("a", id))
			if candidates is Array:
				t.eq(candidates.any(func(c: Dictionary) -> bool: return c.cmd.kind == "retreat"), mode == "legacy", id + " " + mode)
			else:
				t.ok(false, id + " " + mode + " 合法候選")
			if id == "flee":
				t.eq(policy.score.call(ctx, agent, {"cmd": {"kind": "retreat", "actor": "a"}}), 77 if mode == "legacy" else -INF, "逃離分數與出口限制")


static func _engage(t: RefCounted, q: Variant, initial: Dictionary) -> void:
	var ctx := _context(q, initial)
	var s: Dictionary = ctx.s
	s.units.erase("mate")
	s.units.b["pos"] = {"x": 7, "y": 1}
	s.units.a.pools.ap["cur"] = 6
	_refresh(ctx)
	var commands: Variant = Agent.take_turn(ctx, Agent.create_agent("a", "tactical"))
	if commands is Array:
		t.ok(commands.any(func(cmd: Dictionary) -> bool: return cmd.kind == "useAbility"), "保留移動後射擊 AP")
	else:
		t.ok(false, "保留射擊 AP 回合完成")
	ctx = _context(q, initial)
	ctx.s.units.erase("mate")
	ctx.s.units.b["pos"] = {"x": 12, "y": 1}
	_refresh(ctx)
	commands = Agent.take_turn(ctx, Agent.create_agent("a", "tactical"))
	if commands is Array and not commands.is_empty():
		t.eq(commands[0].kind, "move", "仍無法進射程先前進")
	else:
		t.ok(false, "超射程回合應先移動")
	var old: Dictionary = q.abilities[RIFLE]
	var low := old.merged({"packets": [{"type": "physical", "amount": 1}], "ai": {"tactics": {"attack": 0.01}}}, true)
	q.abilities[RIFLE] = low
	ctx = _context(q, initial)
	ctx.s.units.erase("mate")
	ctx.params["maxMoves"] = 0
	ctx.params["objMoves"] = 0
	_refresh(ctx)
	var shot := {"cmd": {"kind": "useAbility", "actor": "a", "ability": RIFLE, "target": {"unit": "b"}}}
	var value: Variant = Score.score_candidate(ctx, Agent.create_agent("a", "tactical"), shot)
	t.ok(not Query.failed(value) and value > 0 and value < 0.01, "攻擊分數低於 End 但大於零")
	commands = Agent.take_turn(ctx, Agent.create_agent("a", "tactical"))
	if commands is Array and not commands.is_empty():
		t.eq(commands[0].kind, "useAbility", "不到 0.01 的有效攻擊優先 End")
	else:
		t.ok(false, "微小收益回合完成")
	q.abilities[RIFLE] = old


static func _leash_and_berserk(t: RefCounted, q: Variant, initial: Dictionary) -> void:
	var ctx := _context(q, initial)
	ctx.s.units.a["pos"] = {"x": 10, "y": 1}
	ctx.s.units.mate["pos"] = {"x": 9, "y": 1}
	ctx.s.units.b["pos"] = {"x": 17, "y": 1}
	ctx.s.units.a.pools.ap["cur"] = 6
	ctx.s.stub.units.a["abilities"] = []
	ctx.s.stub.units.mate["tags"] = ["spawner"]
	ctx.params["leash"] = 3
	ctx.params["objMoves"] = 0
	_refresh(ctx)
	var commands: Variant = Agent.take_turn(ctx, Agent.create_agent("a", "swarm"))
	t.ok(commands is Array and commands.any(func(cmd: Dictionary) -> bool: return cmd.kind == "move"), "母體範圍在截斷前過濾")
	t.ok(ctx.s.units.a.pos.x > 10 and q.distance(ctx.s.units.a.pos, ctx.s.units.mate.pos) <= 3, "範圍內追敵")
	for visible: bool in [true, false]:
		ctx = _context(q, initial)
		ctx.s.units.b["pos"] = {"x": 10, "y": 1}
		ctx.s.stub.units.a["abilities"] = ["stub:ability/claw"]
		ctx.s.stub.units.a["perception"] = 20 if visible else 2
		ctx.s.stub.units.mate["perception"] = 2
		ctx.s.rt["deployZones"] = {"red": [{"x": 12, "y": 1}]}
		_refresh(ctx)
		ctx["searchEnabled"] = true
		var agent := Agent.create_agent("a", "berserk")
		agent.memory["search"] = Search.build_search_route(ctx, agent)
		var rows: Array = []
		var policy := Ai.get_policy("berserk")
		var candidates: Variant = policy.propose.call(ctx, agent)
		if candidates is Array:
			for candidate: Dictionary in candidates:
				rows.append({"c": candidate, "score": policy.score.call(ctx, agent, candidate)})
		var selected: Variant = Policy.select_candidate(ctx.rng, rows, 1)
		t.ok(selected is Dictionary and selected.get("cmd", {}).get("kind") == "move", "失控不得友傷時可追敵")
		if selected is Dictionary and selected.get("cmd", {}).get("kind") == "move":
			t.ok(selected.cmd.path.back().x > 1, "不被鄰接友方困住")


static func _eject(t: RefCounted, ctx: Dictionary) -> void:
	var policy := Ai.get_policy("tactical")
	var agent := Agent.create_agent("a", "tactical")
	for id: Variant in [null, "pilot"]:
		ctx.view.rt.commander["a"] = id
		var candidates: Variant = policy.propose.call(ctx, agent)
		if candidates is Array:
			t.eq(candidates.filter(func(c: Dictionary) -> bool: return c.cmd.kind == "eject").size(), int(id != null), "只在有人指令權提出 eject")
		else:
			t.ok(false, "eject 候選查詢")


static func _mixed(t: RefCounted, q: Variant, initial: Dictionary) -> void:
	var s: Dictionary = initial.duplicate(true)
	var prototype: Dictionary = s.units.a.duplicate(true)
	var metadata: Dictionary = s.stub.units.a.duplicate(true)
	s["units"] = {}
	s["order"] = []
	s["round"] = 0
	s.rt["unitStatus"] = {}
	s.rt["commander"] = {}
	s.map["width"] = 8
	s.map["height"] = 7
	s.rt["exits"] = [{"x": 0, "y": 3}, {"x": 7, "y": 3}]
	for slot: String in ["blue", "red"]:
		for i: int in 3:
			var id := "%s%d" % [slot, i]
			var pos := {"x": 1 if slot == "blue" else 6, "y": i * 2 + 1}
			s.units[id] = prototype.duplicate(true).merged({"id": id, "owner": slot, "pos": pos, "controlMode": "pilot"}, true)
			s.units[id].pools.ap["max"] = 3
			s.rt.unitStatus[id] = "active"
			s.stub.units[id] = metadata.merged({"perception": 12, "abilities": ["stub:ability/claw", RIFLE], "tags": ["spawner"] if i == 0 else []}, true)
			s.order.append(id)
	var policies := {"blue0": "tactical", "blue1": "berserk", "blue2": "swarm", "red0": "sentinel", "red1": "flee", "red2": "scripted"}
	var memory := {"blue2": {"parent": "blue0"}, "red2": {"script": [{"kind": "wait", "actor": "red2"}]}}
	var agents := [Ai.create_faction_ai({"slot": "blue", "seed": 79, "unitPolicies": policies, "memory": memory}),
		Ai.create_faction_ai({"slot": "red", "seed": 79, "unitPolicies": policies, "memory": memory})]
	var commands: Array = []
	for i: int in 10:
		q.start_round(s)
		for ai: Dictionary in agents:
			t.eq(Ai.start_round(ai, q, s), null, "混合策略輪規劃")
		for id: String in Query.keys(s.units):
			if not q.is_active(s, id):
				continue
			var ai: Dictionary = agents[0] if s.units[id].owner == "blue" else agents[1]
			var from: int = s.log.events.size()
			var emitted: Variant = Ai.run_unit_turn(ai, q, s, id, q.exec)
			if not emitted is Array:
				t.ok(false, "混合策略每台可執行")
				return
			commands.append_array(emitted)
			var opponent: Dictionary = agents[1] if s.units[id].owner == "blue" else agents[0]
			t.eq(Ai.observe_events(opponent, q, s, s.log.events.slice(from)), null, "混合策略觀察")
	t.eq(s.round, 10, "混合策略十輪")
	t.ok(commands.any(func(cmd: Dictionary) -> bool: return cmd.actor == "red2" and cmd.kind == "wait"), "混合策略腳本執行 wait")


static func _third_party(t: RefCounted, q: Variant, initial: Dictionary) -> void:
	var choices: Array = []
	for swapped: bool in [false, true]:
		var ctx := _context(q, initial)
		var s: Dictionary = ctx.s
		s.units.a["owner"] = "third"
		s.units.b["owner"] = "enemy" if swapped else "ally"
		s.units.mate["owner"] = "ally" if swapped else "enemy"
		s.units.b["pos"] = {"x": 3, "y": 1}
		s.units.mate["pos"] = {"x": 5, "y": 1}
		s.stub.units.b["abilities"] = [RIFLE]
		s.stub.units.mate["abilities"] = [RIFLE]
		ctx["slot"] = "third"
		ctx.params = {"maxMoves": 0, "objMoves": 0, "focusBonus": 3, "band": 1}
		_refresh(ctx)
		var plans: Variant = Strategy.create_default_strategy().round_plan(ctx)
		ctx["assignment"] = plans[0]
		t.eq(ctx.assignment.target, "b", "第三方按最近選集火，不依盟敵字樣")
		var policy := Ai.get_policy("tactical")
		var agent := Agent.create_agent("a", "tactical")
		var rows: Array = []
		for candidate: Dictionary in policy.propose.call(ctx, agent):
			if candidate.cmd.kind == "useAbility":
				rows.append({"c": candidate, "score": policy.score.call(ctx, agent, candidate)})
		var choice: Variant = Policy.select_candidate(ctx.rng, rows, 1)
		choices.append({"target": ctx.assignment.target, "rows": rows, "choice": choice})
	Oracle.equal(t, choices[0], choices[1], "換陣營標籤不改目標與所有評分")
	var allied := _context(q, initial)
	allied.s.stub.units.mate["abilities"] = [RIFLE]
	allied.s.stub.units.b["abilities"] = [RIFLE]
	allied.s.units.mate["owner"] = "green"
	allied.s.units.b["owner"] = "enemy"
	q.slots = func(_s: Dictionary, a: String, b: String) -> bool: return a != b and (a == "enemy" or b == "enemy")
	_refresh(allied)
	t.eq(Score.force_ratio(q, allied.s, allied.view, "blue"), 2, "同盟計入友軍兵力")
	t.eq(Strategy.create_default_strategy().round_plan(allied)[0].target, "b", "分配只攻敵軍")
	allied.view.units.erase("b")
	allied["know"] = Knowledge.empty_knowledge()
	t.eq(Danger.danger_map(q, allied.view, "blue", allied.know), {}, "同盟不貢獻危險")
	t.eq(Strategy.create_default_strategy().round_plan(allied)[0].get("target"), null, "不分派同盟")
	q.slots = Callable()
