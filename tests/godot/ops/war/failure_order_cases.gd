extends RefCounted

const WorldDB = preload("res://game/ops/content/worlddb.gd")
const Merc = preload("res://game/ops/war/merc.gd")
const Loc = preload("res://game/ops/war/loc.gd")

static func run(t: RefCounted) -> bool:
	var world: Dictionary = WorldDB.create_world_db([{"id": "test"}], {
		"place": {"test:place/bad": {"id": "test:place/bad", "map": "m", "at": {"x": 0, "y": 0}, "size": 2}}
	})
	if not world.ok: t.ok(false, "failure order real WorldDB fixture"); return true
	var ctx: Dictionary = {"world": world.value}
	var loc: Dictionary = {"map": "m", "region": "r", "cell": {"x": 0, "y": 0}, "unsupported": func() -> void: pass}
	var s: Dictionary = {"idCounter": 0, "clock": {"day": 1}, "places": {}, "ship": {"pos": {"map": "m", "region": "r", "cell": {"x": 0, "y": 0}}}, "contracts": {"c": {"id": "c", "status": "active", "side": "actor"}}}
	var op: Dictionary = {"id": "o", "phase": "engage", "mercSlots": [{"contract": "c"}], "force": {"pos": loc}, "target": {}}
	t.eq(Loc.place_at(s, ctx, loc), {"ok": false, "error": "place size must be a positive odd integer"}, "second failure exists in real place footprint")
	t.eq(Merc.player_engages(s, ctx, op), {"ok": false, "error": "clone_value 不支援非純資料值：$.unsupported"}, "sortie position clone failure precedes place lookup failure")
	t.eq(s.idCounter, 1, "first failure retains earlier sortie id allocation")
	t.eq(s.has("pendingBattle"), false, "first failure does not publish pending sortie")
	loc.erase("unsupported")
	t.eq(Merc.player_engages(s, ctx, op), {"ok": false, "error": "place size must be a positive odd integer"}, "repairing first failure exposes later place error")
	t.eq(s.idCounter, 2, "later place failure retains second allocated id")
	t.eq(s.has("pendingBattle"), false, "later place failure does not publish pending sortie")
	return true
