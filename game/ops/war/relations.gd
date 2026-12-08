extends RefCounted

const Result = preload("res://game/core/result.gd")
const RELATION_RANK: Dictionary = {"war": 0, "hostile": 1, "tense": 2, "neutral": 3, "friendly": 4, "allied": 5}
static var _faction_ids: Dictionary = {}

static func faction_id(s: Dictionary, ctx: Dictionary, id: String) -> Variant:
	var identity: int = ctx.world.get_instance_id()
	if not _faction_ids.has(identity) or _faction_ids[identity].world.get_ref() != ctx.world:
		var entries: Dictionary = {}
		for f: Dictionary in ctx.world.all("faction-ops"):
			for key: String in [f.id, f.faction, f.id.split(":")[-1], f.faction.split(":")[-1]]: entries[key] = f.id
		_faction_ids[identity] = {"world": weakref(ctx.world), "ids": entries}
	var ids: Dictionary = _faction_ids[identity].ids
	var found: Variant = ids.get(id)
	return found if found != null and s.factions.has(found) else null

static func relation_key(a: String, b: String) -> String:
	var ids: Array = [a, b]; ids.sort()
	return "|".join(ids)

static func relation(s: Dictionary, a: String, b: String) -> Variant:
	return s.get("relations", {}).get(relation_key(a, b))

static func has_treaty(s: Dictionary, ctx: Dictionary, r: Dictionary, kind: String) -> bool:
	for t: Dictionary in r.treaties:
		var def: Variant = ctx.world.get_def("treaty", t.def)
		if not t.get("broken", false) and t.endDay > s.clock.day and def != null and def.kind == kind: return true
	return false

static func next_relation_state(r: Dictionary, alliance: bool, ceasefire: bool, casus_belli: Variant = null) -> String:
	var grievance: float = 0
	for g: Dictionary in r.grievances: grievance += g.w
	var casus: bool = grievance >= 3 if casus_belli == null else bool(casus_belli)
	if r.state == "war" and not ceasefire: return "war"
	if not ceasefire and r.value <= -60 and casus: return "war"
	if alliance and (r.value >= 40 or (r.state == "allied" and r.value >= 30)): return "allied"
	if r.state == "hostile" and r.value <= -20: return "hostile"
	if r.state == "tense" and r.value > -40 and r.value <= 0: return "tense"
	if r.state == "neutral" and r.value > -20 and r.value < 20: return "neutral"
	if r.state == "friendly" and r.value >= 0: return "friendly"
	if r.value <= -30: return "hostile"
	if r.value <= -10: return "tense"
	return "friendly" if r.value >= 10 else "neutral"

static func change_relation(s: Dictionary, ctx: Dictionary, a: String, b: String, delta: float, reason: String, grievance: float = 0) -> bool:
	var x: Variant = faction_id(s, ctx, a)
	var y: Variant = faction_id(s, ctx, b)
	var r: Variant = relation(s, x, y) if x != null and y != null else null
	if r == null: return false
	r["value"] = clamp(r.value + delta, -100, 100)
	if grievance != 0: r.grievances.append({"day": s.clock.day, "kind": reason, "w": grievance})
	return true

static func flush_relations2(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var keys: Array = s.get("relations", {}).keys(); keys.sort()
	for key: String in keys:
		var r: Dictionary = s.relations[key]
		var to: String = next_relation_state(r, has_treaty(s, ctx, r, "alliance"), has_treaty(s, ctx, r, "ceasefire"))
		if to != r.state:
			var from: String = r.state
			r["state"] = to; r["since"] = s.clock.day
			var emitted: Dictionary = ctx.emit.call("RelationChanged", {"a": r.a, "b": r.b, "from": from, "to": to, "value": r.value})
			if not Result.is_ok(emitted): return emitted
	return Result.success(null)

static func declare_war(s: Dictionary, ctx: Dictionary, a: String, b: String) -> Dictionary:
	var x: Variant = faction_id(s, ctx, a)
	var y: Variant = faction_id(s, ctx, b)
	var r: Variant = relation(s, x, y) if x != null and y != null else null
	if r == null or r.value > -60 or has_treaty(s, ctx, r, "ceasefire") or has_treaty(s, ctx, r, "nonaggression"): return Result.success(false)
	r.grievances.append({"day": s.clock.day, "kind": "declareWar", "w": 3})
	var emitted: Dictionary = ctx.emit.call("WarDeclared", {"a": r.a, "b": r.b})
	if not Result.is_ok(emitted): return emitted
	return Result.success(true)
