extends RefCounted

# 事件類型是開放字串，這裡只列出引擎內建類型。
const EVENT_TYPES := [
	"BattleStart", "BattleEnd", "RoundStart", "RoundEnd", "TurnStart", "TurnEnd",
	"PoolChanged", "LayerDamaged", "LayerBroken", "PartBroken", "EffectApplied", "EffectExpired",
	"Moved", "AbilityUsed", "Hit", "Miss", "Conducted", "MoraleChanged", "ControlChanged",
	"UnitDied", "Retreated", "Ejected", "Captured", "IntentDeclared", "IntentChanged",
]
