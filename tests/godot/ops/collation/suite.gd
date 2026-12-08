extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Codec = preload("res://tests/godot/value_codec.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")

static func run(t: RefCounted) -> bool:
	var filename: String = "res://tests/godot/ops/collation/vectors.json"
	if not FileAccess.file_exists(filename): t.ok(false, "source comparator vectors exist"); return true
	var parsed: Dictionary = load("res://game/platform/content_files.gd").read_json(filename)
	if not parsed.ok: t.ok(false,"source comparator JSON parse " + parsed.error); return true
	var decoded: Dictionary = Codec.decode(parsed.value)
	if not decoded.ok: t.ok(false, "source vector codec decode " + decoded.error); return true
	var data: Variant = decoded.value
	if not data is Dictionary or not data.get("complete", false): t.ok(false, "complete source comparator vectors"); return true
	t.eq(data.locale, "zh-TW", "source default locale matches frozen collation")
	t.eq(data.codecVersion, Codec.VALUE_CODEC_VERSION, "source vector codec version")
	t.eq(data.vectors.size(), 156, "all39 comparators each four vector sets")
	var scripts: Dictionary = {}
	var seen: Dictionary = {}
	for vector: Dictionary in data.vectors:
		if not scripts.has(vector.native):
			print("COLLATION_LOAD ", vector.native)
			var loaded_script: Variant = load("res://" + vector.native)
			t.ok(loaded_script != null and loaded_script.can_instantiate(), "consumer compiles " + vector.native)
			scripts[vector.native] = loaded_script
		var consumer: Variant = scripts[vector.native]
		if consumer == null or not consumer.can_instantiate() or not consumer.has_method(vector.method): t.ok(false, "consumer comparator exists " + str(vector.id)); continue
		var items: Array = vector.input.duplicate(true)
		var before: Array = items.duplicate(true)
		var original_refs: Dictionary = {}
		for item: Dictionary in items: original_refs[item.index] = item
		Collation.stable_sort(items, func(a: Dictionary, b: Dictionary) -> bool: return _less(consumer, vector, a, b))
		t.eq(items.map(func(item: Dictionary) -> Variant: return item.index), vector.expected, "source comparator " + str(vector.id) + " " + vector.name)
		var by_index: Dictionary = {}
		for item: Dictionary in before: by_index[item.index] = item
		for item: Dictionary in items:
			t.eq(Compare.first_difference(item, by_index[item.index]), "", "comparator preserves item " + str(vector.id) + "/" + str(item.index))
			t.ok(is_same(item, original_refs[item.index]), "sort preserves identity " + str(vector.id) + "/" + str(item.index))
		seen[str(vector.id)] = true
	t.eq(seen.size(), 39, "all39 source consumers exercised including parent37")
	return true

static func _less(script: Variant, vector: Dictionary, a: Dictionary, b: Dictionary) -> bool:
	var args: Array = [a.id, b.id] if vector.kind in ["strings", "actor_keys"] else [a, b]
	match vector.binding:
		"s", "state": args.append(vector.data.s)
		"power": args.append(vector.data.power)
		"gp": args.append(vector.data.gp)
		"gates": args.append(vector.data.gates)
		"origin": args.append(vector.data.a.pos)
	return script.callv(vector.method, args)
