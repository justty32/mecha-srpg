extends RefCounted

const ContentDB = preload("res://game/content/content_db.gd")
const Result = preload("res://game/core/result.gd")
const State = preload("res://game/rules/state.gd")

static func run(t: Variant) -> bool:
	var retired: Array[WeakRef] = []
	for index: int in range(64):
		var fixture := _exercise_cache(t, index)
		if fixture == null:
			return true
		retired.append(fixture)
	t.ok(retired.all(func(reference: WeakRef) -> bool: return reference.get_ref() == null),
		"Retired content DBs are released after caching both their frames and parts")
	return true

static func _exercise_cache(t: Variant, index: int) -> WeakRef:
	var definitions := {
		"species": {"base:species/cache-test": {"id": "base:species/cache-test",
			"name": str(index), "bodyPlan": "base:bodyplan/cache-test", "abilities": [],
			"tags": [], "baseAttrsByGrade": {}, "pools": {}}},
		"monster": {"base:monster/cache-test": {"id": "base:monster/cache-test",
			"tags": [], "partsOverride": [{"id": "head", "name": str(index)}]}},
		"bodyplan": {"base:bodyplan/cache-test": {"id": "base:bodyplan/cache-test",
			"parts": [{"id": "head", "name": "Base"}]}},
	}
	var created := ContentDB.create_content_db([], {}, {}, definitions)
	t.ok(Result.is_ok(created), "Cache lifetime fixture DB")
	if not Result.is_ok(created):
		return null
	var s := {"units": {"m": {"id": "m"}}, "rt": {"monsters": {"m": {
		"species": "base:species/cache-test", "def": "base:monster/cache-test", "grade": "C"}}}}
	var ctx := {"s": s, "db": created.value}
	var frame: Variant = State.frame_view(ctx, "m")
	var parts: Variant = State.part_defs(ctx, "m")
	t.ok(not State.failed(frame) and frame.name == str(index)
		and is_same(frame, State.frame_view(ctx, "m")), "Correct frame identity in live DB")
	t.ok(parts is Array and parts[0].name == str(index)
		and is_same(parts, State.part_defs(ctx, "m")), "Correct part identity in live DB")
	return weakref(created.value)
