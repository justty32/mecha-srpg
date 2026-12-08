extends "res://tests/godot/test_support.gd"

var case_id: String = ""
var _from_failed: int = 0
var _from_passed: int = 0

func begin(id: String) -> void:
	case_id = id
	_from_failed = failed
	_from_passed = passed
	print("CASE_BEGIN ", id)

func end() -> void:
	if passed == _from_passed and failed == _from_failed:
		ok(false, "case must make an assertion: " + case_id)
	print("CASE_RESULT ", JSON.stringify({"id": case_id, "passed": passed - _from_passed, "failed": failed - _from_failed}))
	case_id = ""
