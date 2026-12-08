extends RefCounted

const WorldDB = preload("res://game/ops/content/worlddb.gd")
const Shared = preload("res://game/ops/crew/shared.gd")
const Workqueue = preload("res://game/ops/crew/workqueue.gd")
const Wages = preload("res://game/ops/crew/wages.gd")
const Debt = preload("res://game/ops/crew/debt.gd")
const Names = preload("res://game/ops/crew/names.gd")
const Hangar = preload("res://game/ops/crew/hangar.gd")
const Recruit = preload("res://game/ops/crew/recruit.gd")
const Research = preload("res://game/ops/crew/research.gd")
const FiniteCases = preload("res://tests/godot/ops/crew/finite_cases.gd")

static func run(t: RefCounted) -> bool:
	var s: Dictionary = {"clock": {"day": 1, "phase": "neap"}, "calendar": "calendar/absent", "roster": {"persons": {}, "employment": {}}, "jobs": [], "ledger": {"balances": {"cash": 10, "debt": 20}}}
	var ctx: Dictionary = {"world": WorldDB.new()}
	var before: Dictionary = s.duplicate(true)
	t.eq(Workqueue.cmd_queue(s, ctx, {"job": {"kind": "bad", "target": "x"}}), {"ok": false, "error": "invalid-job"}, "queue rejects unknown kind")
	t.eq(Workqueue.cmd_queue(s, ctx, {"job": {"kind": "repair", "target": "x", "priority": INF}}), {"ok": false, "error": "invalid-priority"}, "queue rejects infinite priority")
	t.eq(Workqueue.cmd_reorder(s, ctx, {"job": "absent", "priority": 1}), {"ok": false, "error": "unknown-job"}, "reorder unknown job")
	t.eq(Names.cmd_wake(s, ctx, {"shell": "absent", "by": "absent"}), {"ok": false, "error": "not-spring-night"}, "wake rejects before data lookup")
	t.eq(Hangar.cmd_assign(s, ctx, {"person": "absent"}), {"ok": false, "error": "unknown-person"}, "assign unknown person")
	t.eq(Recruit.cmd_hire(s, ctx, {"candidate": "absent"}), {"ok": false, "error": "unknown-candidate"}, "hire query does not allocate crew")
	t.eq(Recruit.cmd_fire(s, ctx, {"person": "absent"}), {"ok": false, "error": "unknown-person"}, "fire unknown person")
	t.eq(Wages.cmd_pay(s, ctx, {"account": "absent", "amount": 1}), {"ok": false, "error": "unknown-account"}, "pay unknown account")
	t.eq(Wages.cmd_pay(s, ctx, {"account": "debt", "amount": INF}), {"ok": false, "error": "invalid-amount"}, "pay rejects infinity")
	t.eq(Wages.cmd_pay(s, ctx, {"account": "debt", "amount": "1"}), {"ok": false, "error": "invalid-amount"}, "pay preserves Number.isFinite string rejection")
	t.eq(Wages.cmd_pay(s, ctx, {"account": "debt", "amount": true}), {"ok": false, "error": "invalid-amount"}, "pay preserves Number.isFinite boolean rejection")
	t.eq(Wages.cmd_pay(s, ctx, {"account": "debt", "amount": 15}), {"ok": false, "error": "insufficient-cash"}, "pay insufficient cash")
	t.eq(Debt.cmd_borrow(s, ctx, {"amount": 1}), {"ok": false, "error": "credit-locked"}, "credit guard")
	t.eq(Shared.rules(ctx), {"ok": false, "error": "missing service: service/crew"}, "crew rules preserves require error")
	t.eq(Shared.month_days(s, ctx), {"ok": false, "error": "missing calendar: calendar/absent"}, "calendar error propagates")
	t.eq(s, before, "all rejected crew queries preserve full state")
	var naming: Dictionary = {"mechs": {"m": {}}, "roster": {"persons": {"p": {}}}}
	t.eq(Names.apply_name(naming, {}, "m", "p", String.chr(160) + String.chr(65279)), {"ok": false, "error": "empty-name"}, "name trims JS Unicode whitespace")
	t.eq(Shared.expense({}, {}, "cash", NAN, "ignored"), {"ok": true, "value": null}, "expense preserves JS falsey NaN no-op")
	var research: Dictionary = {"research": {}, "flags": {"unlocked:ability/foo": 1}}
	t.eq(Research.research_ready(research, ctx, {"requires": ["ability/foo"]}), true, "research supports non-research unlock prerequisites")
	research.flags.clear()
	var research_before: Dictionary = research.duplicate(true)
	t.eq(Research.research_ready(research, ctx, {"requires": ["ability/foo"]}), false, "research rejects locked prerequisite")
	t.eq(Research.finish_research(research, ctx, "research/absent", 99), {"ok": false, "error": "missing research: research/absent"}, "research completion propagates missing definition")
	t.eq(research, research_before, "research query and missing completion preserve state")
	if FiniteCases.run(t) != true: t.ok(false, "raw job cost finite cases completed")
	var replay: GDScript = load("res://tests/godot/oracles/ops/services/replay.gd")
	var encoded: Array = [{"at": {"x": 1}, "alias": {"$reference": "/0/at"}}, {"$reference": "/0"}, {"x": 1}]
	var decoded: Dictionary = replay._decode(encoded, {})
	var before_graph: Dictionary = replay._decode(encoded, {})
	t.ok(decoded.ok and before_graph.ok, "oracle before graph decode succeeds")
	if decoded.ok and before_graph.ok:
		t.ok(is_same(decoded.value[0], decoded.value[1]), "oracle preserves argument identity")
		t.ok(is_same(before_graph.value[0].at, before_graph.value[0].alias), "oracle before graph preserves nested alias")
		t.ok(not is_same(before_graph.value[0].at, before_graph.value[2]), "oracle before graph keeps equal distinct containers")
		t.ok(not is_same(decoded.value[0], before_graph.value[0]), "oracle before graph detached from call arguments")
		decoded.value[0].at.x = 9
		t.eq(before_graph.value[0].at.x, 1, "oracle before graph mutation isolation")
	var owned_world: RefCounted=WorldDB.new(); var external_world: RefCounted=WorldDB.new()
	var root_a: Dictionary={"value":1}; var root_b: Dictionary={"value":1}
	for kind: String in ["depth","route"]:
		owned_world.set_meta("actor_"+kind+"_cache",[{"state":root_a},{"state":root_b}])
		external_world.set_meta("actor_"+kind+"_cache",[{"state":root_a}])
	load("res://tests/godot/oracles/ops/services/replay_lifetime.gd").close_records({"owned":owned_world})
	for kind: String in ["depth","route"]:
		t.eq(owned_world.get_meta("actor_"+kind+"_cache").size(),0,"oracle record closes owned cache "+kind)
		t.eq(external_world.get_meta("actor_"+kind+"_cache").size(),1,"oracle closure leaves external world "+kind)
	t.eq(root_a,{"value":1},"oracle closure leaves root data intact")
	t.ok(not is_same(root_a,root_b),"oracle closure leaves distinct root identity")
	var graph: Dictionary={"args":[root_a],"value":root_a}
	var expected_graph: Dictionary={"args":[{"value":1}],"value":{"$reference":"/args/0"}}
	t.eq(replay._difference_encoded(graph,expected_graph),"","oracle return aliases actual argument")
	t.ok(replay._difference_encoded({"args":[root_a],"value":root_b},expected_graph)!="","oracle rejects return alias split across call boundary")
	t.ok(replay._difference_encoded(graph,{"args":[{"value":1}],"value":{"value":1}})!="","oracle rejects false return argument merge")
	return true
