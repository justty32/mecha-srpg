extends RefCounted

const Fixture = preload("res://tests/godot/ui/battle/parity/fixture.gd")
const OriginalNative = preload("res://tests/godot/ui/battle/text_spec.gd")
const Text = preload("res://game/ui/battle/text.gd")

static func run(t: Variant, db: Variant) -> void:
	var c: Variant = Fixture.controller(t, db)
	if c == null: return
	t.begin("text/events-and-neutral-retreat")
	OriginalNative.run(t, db, c.session.state)
	t.eq(Text.event_text(db, c.session.state, {"seq": 1, "round": 1, "type": "BattleEnd", "payload": {"winner": "player", "reason": "eliminate"}}), "戰鬥結束，player陣營獲勝", "non-repelled victory unchanged")
	c.session.submit({"kind": "end", "actor": c.session.actor()})
	c.presentation.collect(c.session)
	t.ok(not c.presentation.log.is_empty(), "formal presentation has known-event lines")
	for line: Dictionary in c.presentation.log:
		var events: Array = c.session.state.log.events.filter(func(e: Dictionary) -> bool: return e.seq == line.seq)
		t.eq(events.size(), 1, "presentation sequence refers to exact formal event")
		if not events.is_empty(): t.eq(line.round, events[0].round, "presentation preserves event round metadata")
	t.end()
	c.close()
