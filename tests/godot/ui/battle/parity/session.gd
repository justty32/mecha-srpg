extends RefCounted

const Session = preload("res://game/ui/battle/session.gd")
const Run = preload("res://game/sim/run.gd")

static func run(t: Variant, db: Variant) -> void:
	var prepared: Dictionary = Run.scenario_to_setup(db, "scenario/skirmish-whitegloves", 1, {"rounds": 2})
	t.ok(prepared.ok, "raw source setup")
	if not prepared.ok: return
	var sim: Dictionary = prepared.value
	sim.setup.map = {"width": 8, "height": 8, "fill": "terrain/plain", "exits": []}
	for index: int in range(sim.setup.units.size()):
		var unit: Dictionary = sim.setup.units[index]
		unit.pos = {"x": 1 if unit.owner == "player" else 6, "y": 1 + (index % 4) * 2}
	t.begin("session/default-human-or-outcome")
	var created: Dictionary = Session.create({"db": db, "sim": sim, "seed": 1})
	t.ok(created.ok, "raw UI session created")
	if created.ok:
		t.eq(created.value.state.map.width, 8, "raw adapter uses supplied SimSetup rather than fallback scenario")
		t.ok(created.value.human() or created.value.outcome() != null, "source raw default auto-advances opening to human or outcome")
		created.value.close()
	t.end()
	t.begin("session/raw-unit-turn-aggregation")
	created = Session.create({"db": db, "sim": sim, "seed": 1, "autoAdvance": false, "spectate": true})
	t.ok(created.ok, "raw spectator manual session")
	if created.ok:
		var session: Variant = created.value
		var actor: Variant = session.actor()
		var turn_before: String = _turn_key(session)
		var from: int = session.state.log.events.size()
		var step: Variant = session.step_ai()
		t.ok(step is Dictionary and step.has("actor") and step.has("events"), "raw step returns unit aggregate")
		if step is Dictionary and step.has("actor") and step.has("events"):
			t.eq(step.actor, actor, "raw aggregate actor is original actor")
			t.eq(step.events, session.state.log.events.slice(from), "raw aggregate contains all turn events")
			var keys: Array = step.keys()
			keys.sort()
			t.eq(keys, ["actor", "events"], "raw aggregate has source wrapper shape, not native command-step shape")
		t.ok(session.outcome() != null or _turn_key(session) != turn_before, "one raw step completes the whole unit turn")
		session.close()
	t.end()
	t.begin("session/raw-human-step-empty-aggregate")
	created = Session.create({"db": db, "sim": sim, "seed": 1, "autoAdvance": false})
	t.ok(created.ok, "raw human manual session")
	if created.ok:
		t.eq(created.value.step_ai(), {"actor": null, "events": []}, "human-turn raw step returns source empty aggregate")
		created.value.close()
	t.end()

	t.begin("session/auto-advance-after-end")
	created = Session.create({"db": db, "sim": sim, "seed": 1, "autoAdvance": true})
	t.ok(created.ok, "explicit autoAdvance raw session")
	if created.ok:
		var session: Variant = created.value
		for index: int in range(4):
			if session.outcome() != null: break
			var submitted: Dictionary = session.submit({"kind": "end", "actor": session.actor()})
			t.ok(submitted.ok, "raw end accepted " + str(index))
			t.ok(session.human() or session.outcome() != null, "raw submit settles AI back to human " + str(index))
			if not submitted.ok: break
		t.ok(session.inner.commands.any(func(cmd: Dictionary) -> bool: return session.state.units[cmd.actor].owner != session.player_slot), "raw autoAdvance records actual enemy commands")
		session.close()
	t.end()
	t.begin("session/nonhuman-submit-rejected")
	created = Session.create({"db": db, "sim": sim, "seed": 1, "autoAdvance": false})
	t.ok(created.ok, "manual raw session")
	if created.ok:
		var session: Variant = created.value
		var before: Dictionary = session.inner.hash()
		var count: int = session.inner.commands.size()
		session.state.rt.active = "enemy-0"
		t.eq(session.submit({"kind": "end", "actor": "enemy-0"}), {"ok": false, "rejection": {"code": "not-active"}}, "nonhuman raw submit rejected")
		t.eq(session.inner.commands.size(), count, "rejection appends no command")
		t.eq(session.inner.hash(), before, "rejection preserves complete event hash")
		session.close()
	t.end()

static func _turn_key(session: Variant) -> String:
	var actor: Variant = session.actor()
	var seq: int = -1
	for event: Dictionary in session.state.log.events:
		if event.type == "TurnStart" and event.payload.get("unit") == actor: seq = event.seq
	return "%s:%s" % [actor, seq]
