extends RefCounted

const Age = preload("res://game/core/age.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Definitions = preload("res://game/core/definitions.gd")
const Eventlog = preload("res://game/core/eventlog.gd")
const Ids = preload("res://game/core/ids.gd")
const Undefined = preload("res://game/core/undefined.gd")


static func run(t: RefCounted, vectors: Dictionary) -> bool:
	_ids(t, vectors)
	_ages(t, vectors)
	_clones(t, vectors)
	return true


static func _ids(t: RefCounted, vectors: Dictionary) -> void:
	t.eq(Ids.CONTENT_KINDS, vectors.get("kinds"), "content kinds match source order")
	t.eq(Ids.KIND_FOLDERS, vectors.get("folders"), "kind to folder mapping")
	t.eq([Definitions.GRADES, Definitions.HOOK_VERBS, Definitions.REGISTRY_KINDS, Definitions.RULE_FILES],
		vectors.get("constants"), "runtime definition constants")
	for kind: String in Ids.CONTENT_KINDS:
		t.ok(Ids.is_content_kind(kind), "known kind " + kind)
	t.eq(Ids.is_content_kind("future-kind"), false, "kind recognition is closed")
	t.eq(Ids.kind_of("future-kind/item"), "future-kind", "id grammar permits open kinds")
	t.eq(Ids.qualify_id("frame/x", "Not-a-pack").value, "Not-a-pack:frame/x", "qualify only validates input ID")
	for row: Array in vectors.get("ids", []):
		t.eq(Ids.parse_id(row[0]), row[1], "parse ID " + row[0])
		t.eq(Ids.kind_of(row[0]), row[2], "parse kind " + row[0])
		t.eq(Ids.qualify_id(row[0], "fallback"), row[3], "qualify ID " + row[0])
	for row: Array in vectors.get("cells", []):
		var x: float = row[0].hex_decode().decode_double(0)
		var y: float = row[1].hex_decode().decode_double(0)
		t.eq(Ids.cell_key(x, y), row[2], "cell key JS numeric formatting")
	t.eq(Ids.cell_key(INF, -INF), "Infinity,-Infinity", "cell key infinities")
	t.eq(Ids.cell_key(NAN, -0.0), "NaN,0", "cell key NaN and negative zero")


static func _ages(t: RefCounted, vectors: Dictionary) -> void:
	var growth: Dictionary = vectors.get("growth", {"daysPerYear": 364, "driveHoursPerYear": 1000, "agingRate": 0.25})
	for row: Array in vectors.get("ages", []):
		var value: Variant = Age.apparent_age(row[0], row[1], row[2], growth)
		t.eq(value, row[3], "apparent age Node oracle")
		if value != null and value == 0:
			var negative := (PackedFloat64Array([value]).to_byte_array()[7] & 128) != 0
			t.eq(negative, row[4], "age retains zero sign at half")
	t.eq(Age.apparent_age({"kind": "human", "age": Undefined.value()}, {}, 0, growth), null, "explicit undefined age")
	t.eq(Age.apparent_age({"kind": "human", "age": 40, "activeYears": null}, {"driveHours": Undefined.value()}, -1, growth),
		39, "age uses floored negative day and defaults optional terms")


static func _clones(t: RefCounted, vectors: Dictionary) -> void:
	var shared := {"finite": INF, "absent": Undefined.value(), "__proto__": {"safe": true}}
	var cycle := [shared]
	shared["self"] = shared
	shared["cycle"] = cycle
	var state := {
		"a": shared, "b": shared,
		"log": {"seqOffset": 5, "events": [
			{"seq": 5, "round": 1, "type": "Moved", "payload": {"positions": [1, 2]}},
			{"seq": 6, "round": 1, "type": "PersonDied", "payload": {"person": "p"}},
		]},
	}
	var copy := Clone.clone_battle_state(state)
	t.ok(is_same(copy.a, copy.b) and not is_same(copy.a, state.a), "shared references cloned once")
	t.ok(is_same(copy.a, copy.a.self), "dictionary self cycle cloned")
	t.ok(is_same(copy.a, copy.a.cycle[0]), "mutual dictionary-array cycle cloned")
	t.eq(copy.a.finite, INF, "Infinity preserved")
	t.ok(is_same(copy.a.absent, Undefined.value()), "undefined sentinel preserved")
	t.eq(copy.a["__proto__"], {"safe": true}, "__proto__ is an own data key")
	copy.a.finite = -1
	copy.log.events[0].payload.positions[0] = 99
	copy.log.events[0].type = "Changed"
	t.eq(state.a.finite, INF, "state mutation isolated")
	t.eq(state.log.events[0].payload.positions, [1, 2], "event array mutation isolated")
	t.eq(state.log.events[0].type, "Moved", "event mutation isolated")

	var keep := func(event: Dictionary) -> bool: return event.type == "PersonDied"
	var compact := Clone.clone_battle_state(state, keep)
	var expected_history: Dictionary = vectors.get("history", {})
	t.eq(compact.log.seqOffset, int(expected_history.get("seqOffset", 6)), "history filter shifts prior offset")
	t.eq(compact.log.events.size(), 1, "history filter retains one event")
	t.eq(compact.log.events[0].type, "PersonDied", "history filter retains correct event")
	t.eq(compact.log.events[0].seq, 6, "history filter preserves retained sequence")
	var again := Clone.clone_battle_state(compact, keep)
	t.eq(again.log.seqOffset, 6, "history re-filter retains offset")
	var appended := Eventlog.append_event(again.log, {"round": 2, "type": "Extra"})
	t.eq(appended.value.seq, 7, "next append preserves full history sequence")
	var offsetless := {"log": {"events": state.log.events}}
	var shifted := Clone.clone_battle_state(offsetless, keep)
	t.eq(shifted.log.seqOffset, 1, "history filter defaults unset offset")
	t.ok(shifted.log.keys().all(func(key: Variant) -> bool: return key is String), "history filter inserts a String offset key")
	t.ok(not Clone.clone_battle_state(offsetless).log.has("seqOffset"), "clone preserves missing offset")
	var maximum := {"log": {"seqOffset": 9007199254740991, "events": state.log.events}}
	t.eq(Clone.clone_battle_state(maximum, keep).log.seqOffset, 9007199254740991, "history offset rounds addition before subtraction")
	var drop := func(_event: Dictionary) -> bool: return false
	var empty := Clone.clone_battle_state(state, drop)
	t.eq(empty.log.events, [], "history filter can discard all events")
	t.eq(empty.log.seqOffset, 7, "discarded history still advances offset")

	# Godot 的 RefCounted 容器循環由測試主動解除。
	for holder: Dictionary in [state, copy, compact, again, empty]:
		holder.a.cycle.clear()
		holder.a.erase("self")
