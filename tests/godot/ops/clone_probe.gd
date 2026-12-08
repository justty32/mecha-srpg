extends SceneTree

func _initialize() -> void:
	var shared: Dictionary = {"value": 1}
	var source: Dictionary = {"a": shared, "b": shared}
	var cloned: Dictionary = source.duplicate(true)
	var alias_preserved: bool = is_same(cloned.a, cloned.b)
	var detached: bool = not is_same(cloned.a, shared)
	cloned.a.value = 2
	print("CLONE_PROBE ", JSON.stringify({"aliasPreserved": alias_preserved, "detached": detached, "sourceUnchanged": shared.value == 1, "secondReferenceValue": cloned.b.value}))
	print("RESULT clone probe observations=4")
	quit(0)
