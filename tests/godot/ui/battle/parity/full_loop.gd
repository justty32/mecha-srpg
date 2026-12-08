extends RefCounted

const Controller = preload("res://game/ui/battle/controller.gd")

static func run(t: Variant, db: Variant) -> void:
	t.begin("controller/full-dispatch-to-outcome-or-round30")
	var built: Dictionary = Controller.create({"db": db, "scenario": "scenario/skirmish-whitegloves", "seed": 1})
	t.ok(built.ok, "original controllerForScenario untouched setup")
	if built.ok:
		var c: Variant = built.value
		var snap: Dictionary = c.snapshot()
		var steps: int = 0
		while snap.outcome == null and snap.round < 30:
			steps += 1
			t.ok(steps <= 200, "original dispatch limit")
			if steps > 200: break
			snap = c.dispatch({"type": "skip" if snap.busy != null else "endTurn"})
		t.ok(snap.outcome != null or snap.round >= 30, "original full scenario reaches outcome or round30")
		if snap.outcome != null:
			t.ok(snap.outcome.text.contains("戰鬥結束"), "outcome text visible")
			t.ok(snap.commands.all(func(cmd: Dictionary) -> bool: return not cmd.enabled), "all commands disabled after outcome")
		c.close()
	t.end()
