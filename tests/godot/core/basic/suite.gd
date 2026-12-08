extends RefCounted

const RngSpec = preload("res://tests/godot/core/basic/rng_spec.gd")
const NumExprSpec = preload("res://tests/godot/core/basic/numexpr_spec.gd")
const DataSpec = preload("res://tests/godot/core/basic/data_spec.gd")
const CloneValueSpec = preload("res://tests/godot/core/basic/clone_value_spec.gd")
const VECTORS := "res://tests/godot/core/basic/vectors.json"


static func run(t: RefCounted) -> bool:
	var vectors: Variant = JSON.parse_string(FileAccess.get_file_as_string(VECTORS)) if FileAccess.file_exists(VECTORS) else null
	t.ok(vectors is Dictionary, "Node basic oracle vectors generated")
	if not vectors is Dictionary:
		vectors = {}
	t.eq(RngSpec.run(t, vectors), true, "RNG tests completed")
	t.eq(NumExprSpec.run(t, vectors), true, "NumExpr tests completed")
	t.eq(DataSpec.run(t, vectors), true, "ID, age and clone tests completed")
	t.eq(CloneValueSpec.run(t), true, "pure-data graph clone tests completed")
	return true
