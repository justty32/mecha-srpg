extends RefCounted

const Fixture = preload("res://tests/godot/ops/sim/policy_fixture.gd")
const Formation = preload("res://game/ui/ops/formation.gd")
const Actors = preload("res://game/ops/world/actors.gd")

# cockpit-growth.test.ts 原空座AI案例；戰果/能力傳入由ops原測負責。
static func run(t: Variant, loaded: Dictionary) -> void:
	var made: Dictionary = Fixture.create(loaded)
	t.check(made.ok, "crew formation original sortie fixture")
	if not made.ok: return
	var f: Dictionary = made.value
	var unit: Dictionary = f.sortie.units[0]
	unit.seats = {"pilot": f.person}
	unit.controlMode = "pilot"
	f.s.mechs[f.mech].seats = {"pilot": f.person, "soul": null}
	f.s.roster.persons[f.person].seat = {"mech": f.mech, "role": "pilot"}
	unit["crew"] = "ai"
	var ability: Dictionary = loaded.db.require_def("ability", "ability/pa-quick-thought")
	t.check(ability.ok, "crew formation original acquired ability exists")
	if ability.ok: f.s.roster.persons[f.person]["abilities"] = [ability.value.id]
	t.check(Formation.mode(f.s, f.ctx, unit) == "pilot", "cockpit-growth UI controlMode: human seat overrides AI crew")
	unit.seats = {}
	unit.controlMode = "none"
	t.check(Formation.mode(f.s, f.ctx, unit) == "scripted", "cockpit-growth UI controlMode: empty AI crew is scripted")
	# 原null為無錯誤；原生標籤API以空字串表示同一無錯誤狀態。
	t.check(Formation.error(f.s, f.ctx, f.sortie).is_empty(), "cockpit-growth UI draftError: empty AI crew has no error")
	Actors.forget_state_cache(f.s, f.ctx.world)
