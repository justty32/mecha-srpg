extends RefCounted

const Text = preload("res://game/ui/battle/text.gd")
const ContentDB = preload("res://game/content/content_db.gd")

static func run(t: Variant, db: Variant) -> void:
	t.begin("text/unit-name-boundaries")
	var frame: Dictionary = db.all("frame")[0]
	var person: Dictionary = db.all("person")[0]
	var monster: Dictionary = db.get_def("monster", "monster/tidespine-chittagong")
	var state := {"units": {"u": {"frame": frame.id, "seats": {"pilot": "p"}}}, "persons": {"p": {"def": person.id, "seat": {"role": "pilot"}}}, "rt": {"monsters": {}}}
	t.eq(Text.unit_name(db, state, ""), "單位", "empty missing ID fallback")
	t.eq(Text.unit_name(db, state, "missing"), "missing", "nonempty missing ID fallback")
	t.eq(Text.unit_name(db, state, "u"), person.name + "／" + frame.name, "unnamed body includes pilot")
	state.rt.monsters.u = {"def": monster.id}
	t.eq(Text.unit_name(db, state, "u"), "吉大港的那隻「萬潮葬王」", "named monster returns before pilot")
	for variation: Dictionary in [{"name": "", "epithet": ""}, {"name": "個體", "epithet": ""}, {"name": "", "epithet": "稱號"}]:
		var copy: Dictionary = monster.duplicate(true)
		copy.merge(variation, true)
		var definitions := {"monster": {monster.id: copy}, "frame": {frame.id: frame}, "person": {person.id: person}}
		var created: Dictionary = ContentDB.create_content_db(db.packs, {}, {}, definitions)
		t.ok(created.ok, "real ContentDB factory accepts name variation")
		if not created.ok: continue
		var expected: String = person.name + "／" + frame.name if variation.name.is_empty() and variation.epithet.is_empty() else variation.name + ("「%s」" % variation.epithet if not variation.epithet.is_empty() else "")
		t.eq(Text.unit_name(created.value, state, "u"), expected, "nonempty-name truthiness: " + str(variation))
	t.end()
