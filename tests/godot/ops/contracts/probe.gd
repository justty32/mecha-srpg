extends SceneTree

const Support = preload("res://tests/godot/test_support.gd")
const Negotiation = preload("res://game/ops/contracts/negotiate.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Rng = preload("res://game/core/rng.gd")

func _initialize() -> void:
	var t: RefCounted = Support.new()
	if _run(t) != true: t.ok(false, "probe completed")
	if OS.get_cmdline_user_args().has("--force-failure"): t.eq(1, 2, "intentional runner rejection")
	print("RESULT services probe passed=%s failed=%s" % [t.passed, t.failed])
	quit(1 if t.failed > 0 else 0)

func _run(t: RefCounted) -> bool:
	var policy: Dictionary = {"annoyancePenalty": 1, "annoyanceMax": 3, "totalRaise": 0.1, "advanceRaise": 0.1, "perHeadShare": 0.1, "withdrawRep": 5}
	var state: Dictionary = {"contract": {"status": "offered", "annoyance": 0, "terms": {"total": 100.0, "advance": 0.0, "perHead": 0.0}}, "issuerRep": 100, "advanceMax": 0.3, "annoyanceMax": 3, "policy": policy}
	var seeded: Dictionary = Rng.create_rng(7)
	if not seeded.ok: t.ok(false, "rng creation"); return true
	var before: Dictionary = state.duplicate(true)
	var rng_before: Dictionary = seeded.value.duplicate()
	var success: Dictionary = Negotiation.negotiate(state, "total", seeded.value)
	if not success.ok: t.ok(false, "negotiation clone succeeded"); return true
	success = success.value
	t.ok(success.success, "negotiation succeeds")
	t.eq(success.state.contract.annoyance, 1, "successful annoyance")
	t.eq(success.state.contract.terms.total, 100.0 * 1.1, "total raise")
	t.eq(state, before, "negotiation state purity")
	t.eq(seeded.value, rng_before, "negotiation rng purity")
	state["issuerRep"] = -100
	var failure: Dictionary = Negotiation.negotiate(state, "advance", seeded.value)
	if not failure.ok: t.ok(false, "failure branch clone succeeded"); return true
	failure = failure.value
	t.eq(failure.state.contract.annoyance, 2, "failed annoyance")
	var withdrawn: Dictionary = Negotiation.negotiate(failure.state, "perHead", failure.rng)
	if not withdrawn.ok: t.ok(false, "withdrawal clone succeeded"); return true
	withdrawn = withdrawn.value
	t.ok(withdrawn.withdrawn, "annoyed withdrawal")
	t.eq(withdrawn.state.contract.status, "cancelled", "withdrawal state")
	var r: Dictionary = {"state": "war", "value": 50, "grievances": []}
	t.eq(Relations.next_relation_state(r, false, false), "war", "war persists")
	t.eq(Relations.next_relation_state(r, true, true), "allied", "truce permits alliance")
	t.eq(Relations.relation_key("z", "a"), "a|z", "relation key symmetry")
	return true
