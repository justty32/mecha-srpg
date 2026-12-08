extends SceneTree
const Support=preload("res://tests/godot/test_support.gd")
const Text=preload("res://tests/godot/ops/text/suite.gd")
const Sortie=preload("res://tests/godot/ops/sortie/suite.gd")
func _initialize() -> void:
	var t:=Support.new()
	for suite: Script in [Text,Sortie]:
		if suite.run(t)!=true: t.failed+=1
	print("OPS integration: %d passed, %d failed"%[t.passed,t.failed])
	quit(1 if t.failed else 0)
