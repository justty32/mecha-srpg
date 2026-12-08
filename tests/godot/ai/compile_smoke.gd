extends RefCounted

const Ai = preload("res://game/ai/index.gd")
const Policy = preload("res://game/ai/policy.gd")
const Agent = preload("res://game/ai/agent.gd")
const Preview = preload("res://game/ai/score_preview.gd")
const Strategy = preload("res://game/ai/strategy.gd")
const Rng = preload("res://game/core/rng.gd")
const Result = preload("res://game/core/result.gd")

static func run(t: RefCounted) -> bool:
	var rng := Rng.create_rng(88, 101)
	t.ok(Result.is_ok(rng), "AI stream")
	if Result.is_ok(rng):
		var a := {"cmd": {"kind": "move", "actor": "u", "path": [{"x": 1, "y": 0}]}}
		var b := {"cmd": {"kind": "end", "actor": "u"}}
		t.eq(Policy.candidate_key(a), '[null,{"kind":"move","actor":"u","path":[{"x":1,"y":0}]}]', "candidate key order")
		var before: Dictionary = rng.value.duplicate()
		t.eq(Policy.select_candidate(rng.value, [{"c": a, "score": 2}, {"c": b, "score": 2}], 1), b, "ties by key")
		t.eq(rng.value, before, "band 1 draws no RNG")
		t.eq(Policy.select_candidate(rng.value, [{"c": a, "score": INF}, {"c": b, "score": 0}], 0.8), null, "remove infinite and zero scores")
	t.eq(Agent.create_agent("u", "scripted").memory, {}, "agent memory")
	t.eq(Strategy.create_default_strategy().id, "default", "default strategy")
	t.eq(Preview.preview_outcome(null, {"units": {}}, {"actor": "u"}, null, 0).runs, 0, "preview API")
	t.eq(Ai.policy_ids(), ["berserk", "flee", "regroup", "scripted", "sentinel", "swarm", "tactical"], "policy registration")
	return true
