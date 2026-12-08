extends RefCounted

const Session = preload("res://game/ui/battle/session.gd")
const Controller = preload("res://game/ui/battle/controller.gd")
const Run = preload("res://game/sim/run.gd")

static func run(t: Variant, db: Variant) -> void:
	var prepared: Dictionary = Run.scenario_to_setup(db, "scenario/skirmish-whitegloves", 1)
	t.ok(prepared.ok, "original untouched session setup")
	if not prepared.ok: return
	var sim: Dictionary = prepared.value
	t.begin("session-full/default-human-or-outcome")
	var built: Dictionary = Session.create({"db": db, "sim": sim, "seed": 1})
	t.ok(built.ok, "original default session constructed")
	if built.ok:
		t.ok(built.value.human() or built.value.outcome() != null, "default reaches player or outcome")
		built.value.close()
	t.end()
	t.begin("session-full/auto-advance-after-end")
	built = Session.create({"db": db, "sim": sim, "seed": 1})
	t.ok(built.ok, "original autoAdvance default")
	if built.ok:
		var s: Variant = built.value
		for index: int in range(4):
			if s.outcome() != null: break
			t.eq(s.submit({"kind": "end", "actor": s.actor()}).ok, true, "original end " + str(index))
			t.ok(s.human() or s.outcome() != null, "original end settles to player " + str(index))
		t.ok(s.inner.commands.any(func(cmd: Dictionary) -> bool: return s.state.units[cmd.actor].owner != s.player_slot), "actual enemy command recorded")
		s.close()
	t.end()
	t.begin("session-full/nonhuman-submit-rejected")
	built = Session.create({"db": db, "sim": sim, "seed": 1})
	t.ok(built.ok, "original rejection session")
	if built.ok:
		var s: Variant = built.value
		var before: Dictionary = s.inner.hash()
		var count: int = s.inner.commands.size()
		s.state.rt.active = "enemy-0"
		t.eq(s.submit({"kind": "end", "actor": "enemy-0"}), {"ok": false, "rejection": {"code": "not-active"}}, "exact rejection shape")
		t.eq(s.inner.commands.size(), count, "no appended command")
		t.eq(s.inner.hash(), before, "whole event hash unchanged")
		s.close()
	t.end()

static func spectate(t: Variant, db: Variant) -> void:
	var prepared: Dictionary = Run.scenario_to_setup(db, "scenario/skirmish-whitegloves", 1, {"rounds": 3})
	t.ok(prepared.ok, "original full three-round setup")
	if not prepared.ok: return
	t.begin("session-full/spectate-step-skip-replay")
	var built: Dictionary = Controller.create({"db": db, "sim": prepared.value, "seed": 1, "spectate": true, "autoAdvance": false})
	t.ok(built.ok, "original full spectator controller")
	if built.ok:
		var c: Variant = built.value
		var s: Variant = c.session
		t.eq(s.human(), false, "spectator never player turn")
		t.ok(c.snapshot().busy != null, "spectator starts busy")
		for index: int in range(6):
			if s.outcome() != null: break
			c.dispatch({"type": "step"})
		t.ok(s.inner.commands.size() > 0, "six source steps advance AI")
		t.eq(s.batches.size(), s.inner.commands.size(), "one batch per command")
		for index: int in range(mini(s.batches.size(), s.inner.commands.size())):
			t.ok(is_same(s.batches[index].command, s.inner.commands[index]), "source command identity " + str(index))
		c.dispatch({"type": "skip"})
		t.ok(s.outcome() != null, "skip reaches original full outcome")
		t.eq(c.snapshot().busy, null, "finished spectator not busy")
		print("PARITY BEGIN original run_battle oracle")
		var expected: Dictionary = Run.run_battle({"db": db, "sim": prepared.value, "seed": 1})
		print("PARITY END original run_battle oracle")
		t.ok(expected.ok, "formal run_battle oracle completes")
		if expected.ok:
			var hashed: Dictionary = s.inner.hash()
			t.ok(hashed.ok, "session hash available")
			if hashed.ok: t.eq(hashed.value, expected.value.hash, "original same-seed full event hash")
			t.eq(s.inner.commands, expected.value.commands, "original same-seed complete command sequence")
		c.close()
	t.end()
	t.begin("session-full/controller-for-scenario-spectate")
	built = Controller.create({"db": db, "scenario": "scenario/skirmish-whitegloves", "seed": 1, "spectate": true})
	t.ok(built.ok, "original scenario spectator factory")
	if built.ok:
		var c: Variant = built.value
		t.eq(c.session.inner._human, [], "spectate option builds all AI formal session")
		t.eq(c.snapshot().playerTurn, false, "no player turn")
		t.ok(c.snapshot().busy != null, "scenario spectator busy")
		var before: int = c.session.inner.commands.size()
		for index: int in range(4): c.dispatch({"type": "step"})
		t.ok(c.session.inner.commands.size() > before, "four steps advance commands")
		t.ok(c.snapshot().log.size() > 0, "four steps expose log")
		c.close()
	t.end()
