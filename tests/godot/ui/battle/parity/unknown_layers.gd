extends "res://game/ui/battle/units.gd"

var mode: String = "no-structure"

func unit(id: String) -> Dictionary:
	var view: Dictionary = super.unit(id)
	for part: Dictionary in view.parts:
		for layer: Dictionary in part.layers:
			if mode == "no-structure": layer.structural = false
			elif layer.structural: layer.hp = null
	return view
