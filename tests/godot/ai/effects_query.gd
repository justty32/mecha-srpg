extends "res://game/ai/adapters/rules_adapter.gd"
## 原測試只指定能力清單，其餘規則都走正式 adapter。

var actor_abilities: Array = []
var allow_any := false

func abilities_of(s: Dictionary, id: String) -> Variant:
	return actor_abilities if id == "a" else super.abilities_of(s, id)


func check_ability(s: Dictionary, id: String, ability: String, target: Variant = null) -> Variant:
	return null if allow_any else super.check_ability(s, id, ability, target)
