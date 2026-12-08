extends RefCounted

var passed: int = 0
var failed: int = 0

func eq(actual: Variant, expected: Variant, label: String) -> void:
	if actual == expected:
		passed += 1
	else:
		failed += 1
		printerr("FAIL %s: expected %s, got %s" % [label, str(expected), str(actual)])

func ok(value: Variant, label: String) -> void:
	eq(bool(value), true, label)
