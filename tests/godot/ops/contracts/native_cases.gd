extends RefCounted

const Tally = preload("res://game/ops/contracts/tally.gd")
const Lifecycle = preload("res://game/ops/contracts/lifecycle.gd")
const Negotiation = preload("res://game/ops/contracts/negotiate.gd")
const Rng = preload("res://game/core/rng.gd")

static func run(t: RefCounted) -> bool:
	var policy: Dictionary = {"annoyancePenalty": 1, "totalRaise": 0.1, "advanceRaise": 0.2, "perHeadShare": 0.1, "withdrawRep": 5}
	var state: Dictionary = {"contract": {"status": "offered", "annoyance": 0, "terms": {"total": 100, "advance": 0, "perHead": 0}}, "issuerRep": 1000, "advanceMax": 0.1, "annoyanceMax": 99, "policy": policy}
	var seeded: Dictionary = Rng.create_rng(7)
	if not seeded.ok: t.ok(false, "negotiation branch RNG"); return true
	var advance: Dictionary = Negotiation.negotiate(state, "advance", seeded.value)
	if not advance.ok: t.ok(false, "advance clone succeeded"); return true
	advance = advance.value
	t.ok(advance.success, "advance negotiation succeeds at guaranteed reputation")
	t.eq(advance.state.contract.terms.advance, 10, "advance raise capped by total advanceMax")
	var per_head: Dictionary = Negotiation.negotiate(state, "perHead", seeded.value)
	if not per_head.ok: t.ok(false, "per-head clone succeeded"); return true
	per_head = per_head.value
	t.eq(per_head.state.contract.terms.perHead, 10, "zero per-head terms gain configured share")
	var raised: Dictionary = Negotiation.negotiate(per_head.state, "perHead", per_head.rng)
	if not raised.ok: t.ok(false, "raised clone succeeded"); return true
	raised = raised.value
	t.eq(raised.state.contract.terms.perHead, 10.0 * 1.1, "existing per-head terms use configured raise")
	state.contract["status"] = "active"
	var inactive: Dictionary = Negotiation.negotiate(state, "total", seeded.value)
	if not inactive.ok: t.ok(false, "inactive clone succeeded"); return true
	inactive = inactive.value
	t.eq(inactive.rng, seeded.value, "non-offered negotiation consumes no RNG")
	t.eq(inactive.state, state, "non-offered negotiation preserves input values")
	t.eq(inactive.success, false, "non-offered negotiation fails cleanly")
	t.ok(not is_same(inactive.state, state), "non-offered negotiation still returns independent clone")
	var graph: Dictionary = {"value": 1}
	state["first"] = graph; state["second"] = graph; state["self"] = state
	var graph_result: Dictionary = Negotiation.negotiate(state, "total", seeded.value)
	if not graph_result.ok: t.ok(false, "negotiation graph clone succeeded"); state.erase("self"); return true
	var cloned_state: Dictionary = graph_result.value.state
	t.ok(is_same(cloned_state.first, cloned_state.second), "negotiation clone preserves aliases")
	t.ok(is_same(cloned_state.self, cloned_state), "negotiation clone preserves cycles")
	t.ok(not is_same(cloned_state.first, graph), "negotiation clone separates original containers")
	state.erase("self"); cloned_state.erase("self")
	state["unsupported"] = func() -> void: pass
	var rejected: Dictionary = Negotiation.negotiate(state, "total", seeded.value)
	t.eq(rejected.ok, false, "negotiation rejects uncloneable Callable")
	t.eq(seeded.value, inactive.rng, "clone rejection consumes no RNG")
	t.ok(state.has("unsupported"), "clone rejection preserves original state")
	state.erase("unsupported")
	var c: Dictionary = {"status": "active", "heads": {}}
	var died: Dictionary = {"type": "UnitDied", "payload": {"unit": "__proto__"}}
	t.eq(Tally.tally_heads(c, [died, died, {"type": "Captured", "payload": {"unit": "other"}}, {"type": "UnitDied", "payload": {"unit": 2}}]), 1, "heads only valid unit deaths and own keys")
	t.eq(c.heads, {"__proto__": 1}, "special id stored as ordinary own key")
	c["settled"] = true
	var before: Dictionary = c.duplicate(true)
	t.eq(Tally.tally_heads(c, [{"type": "UnitDied", "payload": {"unit": "new"}}]), 1, "settled tally is read only")
	t.eq(c, before, "settled tally unchanged")
	var s: Dictionary = {"contracts": {}}
	t.eq(Lifecycle.cmd_board(s, {}, {"v": "board", "contract": "absent"}), {"ok": false, "error": "unknown-contract"}, "board unknown contract")
	t.eq(Lifecycle.cmd_accept(s, {}, {"contract": "absent"}), {"ok": false, "error": "not-offered"}, "accept unknown contract")
	t.eq(Lifecycle.cmd_drop(s, {}, {"contract": "absent"}), {"ok": false, "error": "not-active"}, "drop unknown contract")
	t.eq(s, {"contracts": {}}, "contract rejections unchanged")
	return true
