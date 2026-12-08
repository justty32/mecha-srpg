extends RefCounted
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Places = preload("res://game/ops/world/places.gd")
const Move = preload("res://game/ops/world/move.gd")
const Cond = preload("res://game/ops/content/cond.gd")

static func cmd_explore(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var node: Variant = Places.place_def(s, ctx, cmd.ruin); var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules): return rules
	if node == null or not node.get("ruin") or node.kind != "ruin": return {"ok": false, "error": "not-ruin"}
	var docked := Move.is_docked(s, ctx, node.id)
	if not Result.is_ok(docked): return docked
	if not docked.value: return {"ok": false, "error": "not-at-ruin"}
	if s.get("pendingBattle") or not s.pendingChoices.is_empty(): return {"ok": false, "error": "pending-encounter"}
	var seen: Dictionary = {}
	for id in cmd.party: seen[id] = true
	if cmd.party.size() < rules.value.travel.partyMin or cmd.party.size() > rules.value.travel.partyMax or seen.size() != cmd.party.size() or cmd.party.any(func(id: String) -> bool: return not s.roster.persons.has(id) or s.roster.dead.any(func(p: Dictionary) -> bool: return p.person == id)): return {"ok": false, "error": "invalid-party"}
	var event: Variant = ctx.world.get_def("event", node.ruin.seedTable)
	if event == null: return {"ok": false, "error": "no-event"}
	var valid := Cond.eval_ops_cond(s, ctx, event.when, {"node": node.id})
	if not Result.is_ok(valid): return valid
	if not valid.value: return {"ok": false, "error": "no-event"}
	s["exploration"] = {"node": node.id, "party": cmd.party.duplicate(), "layer": 0}
	var cloned := Clone.clone_value(event.choices)
	if not Result.is_ok(cloned): return cloned
	s.pendingChoices.append({"text": event.text, "choices": cloned.value, "event": event.id}); s["pendingTicks"] += 1
	var emitted: Dictionary = ctx.emit.call("EventOffered", {"event": event.id, "node": node.id})
	return {"ok": true} if Result.is_ok(emitted) else emitted
