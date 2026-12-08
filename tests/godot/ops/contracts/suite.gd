extends RefCounted

static func run(t: RefCounted) -> bool:
	if load("res://tests/godot/ops/contracts/native_cases.gd").run(t) != true: t.ok(false, "contracts native cases completed")
	return load("res://tests/godot/oracles/ops/services/replay.gd").run_area(t, "contracts")
