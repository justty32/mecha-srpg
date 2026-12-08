extends RefCounted
## Run alone. A corrupted expectation must be reported by the shared runner.

const Suite = preload("res://tests/godot/rules/suite.gd")

static func run(t: Variant) -> bool:
	var args := [{"x": 0, "y": 0}, {"x": 2, "y": 1}]
	var corrupted := {"module": "state", "operation": "distance", "registered": [],
		"args": args, "output": {"args": args, "result": 1}}
	Suite._assert_call(t, corrupted, [], {}, "intentional rules oracle mismatch")
	return true
