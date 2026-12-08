extends RefCounted

const Oracle = preload("res://tests/godot/ai/oracle.gd")
const Result = preload("res://game/core/result.gd")


static func run(t: RefCounted) -> bool:
	var source := Oracle.read("search")
	t.ok(Result.is_ok(source), "Node collation vectors loaded for capability probe")
	if not Result.is_ok(source):
		return false
	var collation: Dictionary = source.value.collation
	var expected: Array = collation.sorted
	var case_sensitive: Array = collation.input.duplicate()
	var case_insensitive: Array = collation.input.duplicate()
	case_sensitive.sort_custom(func(a: String, b: String) -> bool: return a.naturalcasecmp_to(b) < 0)
	case_insensitive.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)

	var collation_classes: Array[StringName] = []
	for name: StringName in ClassDB.get_class_list():
		if String(name).to_lower().contains("collat"):
			collation_classes.append(name)
	var translation_compare_methods: Array[String] = []
	for method: Dictionary in ClassDB.class_get_method_list(&"TranslationServer"):
		var method_name := String(method.name)
		if method_name.contains("compare") or method_name.contains("collat"):
			translation_compare_methods.append(method_name)

	print("COLLATION PROBE Node metadata: ", collation.metadata.options)
	print("COLLATION PROBE ClassDB collation classes: ", collation_classes)
	print("COLLATION PROBE TranslationServer comparison methods: ", translation_compare_methods)
	print("COLLATION PROBE naturalcasecmp_to vs Node: ", _summary(case_sensitive, expected))
	print("COLLATION PROBE naturalnocasecmp_to vs Node: ", _summary(case_insensitive, expected))
	print("COLLATION PROBE natural compare u2/u10 (case, nocase): ", "u2".naturalcasecmp_to("u10"), ",", "u2".naturalnocasecmp_to("u10"))
	print("COLLATION PROBE natural compare NFC/decomposed e-acute (case, nocase): ", "\u00e9".naturalcasecmp_to("e\u0301"), ",", "\u00e9".naturalnocasecmp_to("e\u0301"))
	return true


static func _summary(actual: Array, expected: Array) -> Dictionary:
	var different_positions := 0
	var first := {}
	for index in expected.size():
		if actual[index] != expected[index]:
			different_positions += 1
			if first.is_empty():
				first = {"index": index, "godot": actual[index], "node": expected[index]}
	return {"vectors": expected.size(), "different_positions": different_positions, "first": first}
