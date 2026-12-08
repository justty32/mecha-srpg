extends RefCounted
const Contacts = preload("res://tests/godot/ops/world/encounter_contact_cases.gd")
const Choices = preload("res://tests/godot/ops/world/encounter_choice_cases.gd")
const Battle = preload("res://tests/godot/ops/world/encounter_battle_cases.gd")

static func run(t: RefCounted, _base: Dictionary, loaded: Dictionary) -> bool:
	var cases := {"docked": Choices.docked, "patrol": Contacts.patrol, "wary": Contacts.wary, "movement": Contacts.movement, "speed": Contacts.speed, "chase": Contacts.chase, "prompt": Choices.prompt, "ambush": Choices.ambush, "replay": Choices.replay, "battle": Battle.run}
	var selected: Array = []
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--ops-encounter-case="): selected.append(argument.trim_prefix("--ops-encounter-case="))
	for name: String in selected:
		if not cases.has(name): t.ok(false, "known encounter case " + name); return false
	for name: String in cases:
		if not selected.is_empty() and name not in selected: continue
		print("OPS_ENCOUNTER_CASE ", name)
		if not cases[name].call(t, loaded): return false
	return true
