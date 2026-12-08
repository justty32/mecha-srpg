extends RefCounted

var value: Variant
var writes: int = 0
var fail_write: bool = false

func read() -> Variant:
	return value

func write(next: Dictionary) -> bool:
	writes += 1
	if fail_write: return false
	value = next.duplicate(true)
	return true
