extends RefCounted

const Text = preload("res://game/ui/battle/text.gd")

static func run(t: Variant, db: Variant, state: Dictionary) -> void:
	var id: String = ""
	for candidate: Dictionary in state.units.values():
		if candidate.owner == "player":
			id = candidate.id
			break
	var unit: Dictionary = state.units[id]
	var frame: Variant = db.get_def("frame", unit.frame)
	if frame == null: frame = db.get_def("species", unit.frame)
	var part: Dictionary = db.get_def("bodyplan", frame.bodyPlan).parts[0]
	var ability: Dictionary = db.all("ability")[0]
	var effect: Dictionary = db.all("effect")[0]
	var chinese := RegEx.create_from_string("[\\p{Han}]")
	for type: String in ["TurnStart", "Moved", "AbilityUsed", "Hit", "Miss", "LayerDamaged", "LayerBroken", "PartBroken", "EffectApplied", "UnitDied", "MoraleChanged", "RoundStart", "BattleEnd"]:
		var event := {"seq": 1, "round": 1, "type": type, "payload": {"unit": id, "target": "enemy-0", "person": unit.seats.values()[0], "owner": id, "ability": ability.id, "part": part.id, "layerType": part.layers[0].type, "effect": effect.id, "amount": 5, "to": [2, 3] if type == "Moved" else "shaken", "winner": "player"}}
		var line: String = Text.event_text(db, state, event)
		t.ok(not line.is_empty(), "text known event " + type)
		t.ok(chinese.search(line) != null, "text Chinese event " + type)
	t.eq(Text.event_text(db, state, {"seq": 1, "round": 1, "type": "PoolChanged", "payload": {}}), "", "text unknown event omitted")
	for winner: String in ["player", "enemy"]:
		for key: String in ["reason", "detail"]:
			var payload := {"winner": winner}
			payload[key] = "repelled"
			t.eq(Text.event_text(db, state, {"seq": 1, "round": 1, "type": "BattleEnd", "payload": payload}), "戰鬥結束，%s陣營獲勝——對方判斷戰況不利，撤離戰場" % winner, "neutral repelled text " + key)
	t.eq(Text.event_text(db, state, {"seq": 1, "round": 1, "type": "BattleEnd", "payload": {"winner": null, "reason": "repelled"}}), "戰鬥結束，平局", "draw ignores repelled suffix")
