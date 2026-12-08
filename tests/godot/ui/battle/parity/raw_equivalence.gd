extends RefCounted

const Session = preload("res://game/ui/battle/session.gd")
const Run = preload("res://game/sim/run.gd")

static func run(t: Variant, db: Variant) -> void:
	t.begin("feedback/1-step-versus-auto-full-seed")
	var prepared: Dictionary = Run.scenario_to_setup(db, "scenario/skirmish-whitegloves", 1)
	t.ok(prepared.ok, "original untouched equivalence setup")
	if not prepared.ok:
		t.end()
		return
	var manual: Dictionary = Session.create({"db": db, "sim": prepared.value, "seed": 1, "autoAdvance": false})
	var automatic: Dictionary = Session.create({"db": db, "sim": prepared.value, "seed": 1})
	t.ok(manual.ok and automatic.ok, "both original sessions created")
	if not manual.ok or not automatic.ok:
		if manual.ok: manual.value.close()
		if automatic.ok: automatic.value.close()
		t.end()
		return
	var stepped: Variant = manual.value
	var all: Variant = automatic.value
	for index: int in range(8):
		if all.outcome() != null: break
		while not stepped.human() and stepped.outcome() == null:
			var batch: Dictionary = stepped.step_ai()
			t.ok(batch.actor != null, "whole-unit raw step has actor")
		t.eq(stepped.inner.commands, all.inner.commands, "all commands before human end " + str(index))
		var command := {"kind": "end", "actor": all.actor()}
		t.eq(stepped.submit(command).ok, true, "manual end accepted")
		t.eq(all.submit(command).ok, true, "automatic end accepted")
	while not stepped.human() and stepped.outcome() == null: stepped.step_ai()
	t.eq(stepped.inner.commands, all.inner.commands, "final complete command sequence")
	t.eq(stepped.inner.hash(), all.inner.hash(), "final complete event hash")
	t.eq(stepped.step_ai(), {"actor": null, "events": []}, "raw human/outcome empty aggregate")
	stepped.close()
	all.close()
	t.end()
