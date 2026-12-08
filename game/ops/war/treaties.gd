extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")

const Result = preload("res://game/core/result.gd")
const Cond = preload("res://game/ops/content/cond.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Drivers = preload("res://game/ops/war/drivers.gd")
const Lineages = preload("res://game/ops/war/lineages.gd")
const Rnd = preload("res://game/ops/war/rnd.gd")

static func can_sign_treaty(s: Dictionary, ctx: Dictionary, r: Dictionary, def: Dictionary) -> Dictionary:
	if Relations.has_treaty(s, ctx, r, def.kind) or (def.kind == "ceasefire" and r.state != "war") or Relations.RELATION_RANK[r.state] < Relations.RELATION_RANK[def.requires.minState]: return Result.success(false)
	if def.requires.has("cond"): return Cond.eval_ops_cond(s, ctx, def.requires.cond, {"faction": r.a, "targetFaction": r.b})
	return Result.success(true)

static func sign_treaty(s: Dictionary, ctx: Dictionary, a: String, b: String, id: String) -> Dictionary:
	var x: Variant = Relations.faction_id(s, ctx, a)
	var y: Variant = Relations.faction_id(s, ctx, b)
	var r: Variant = Relations.relation(s, x, y) if x != null and y != null else null
	var def: Variant = ctx.world.get_def("treaty", id)
	if r == null or def == null: return Result.success(false)
	var allowed: Dictionary = can_sign_treaty(s, ctx, r, def)
	if not Result.is_ok(allowed): return allowed
	if not allowed.value: return Result.success(false)
	var duration: Dictionary = Cond.eval_ops_num(s, ctx, def.days, {"faction": r.a, "targetFaction": r.b})
	if not Result.is_ok(duration): return duration
	var days: float = max(1, ceil(duration.value))
	r.treaties.append({"def": def.id, "signedDay": s.clock.day, "endDay": s.clock.day + days})
	if def.kind == "ceasefire": r["value"] = max(-50, r.value)
	if def.kind == "shell-pact":
		var shared: Dictionary = Lineages.share_treaty_lineages(s, ctx, r.a, r.b)
		if not Result.is_ok(shared): return shared
	var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effects(s, ctx, def.terms, {"faction": r.a, "targetFaction": r.b})
	if not Result.is_ok(applied): return applied
	var emitted: Dictionary = ctx.emit.call("TreatySigned", {"a": r.a, "b": r.b, "treaty": def.id, "kind": def.kind, "endDay": s.clock.day + days})
	return Result.success(true) if Result.is_ok(emitted) else emitted

static func break_treaty(s: Dictionary, ctx: Dictionary, r: Dictionary, treaty: Dictionary, by: String) -> Dictionary:
	if treaty.get("broken", false) or treaty.endDay <= s.clock.day: return Result.success(null)
	treaty["broken"] = {"day": s.clock.day, "by": by}
	var driven: Dictionary = Drivers.drive(s, ctx, "treaty-broken", by, r.b if r.a == by else r.a)
	if not Result.is_ok(driven): return driven
	var emitted: Dictionary = ctx.emit.call("TreatyBroken", {"a": r.a, "b": r.b, "treaty": treaty.def, "by": by})
	return Result.success(null) if Result.is_ok(emitted) else emitted

static func treaties_daily(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var keys: Array = s.get("relations", {}).keys(); keys.sort()
	for key: String in keys:
		var r: Dictionary = s.relations[key]
		var treaties: Array = r.treaties.duplicate(); Collation.stable_sort(treaties, _collation_29)
		for t: Dictionary in treaties:
			var found: Dictionary = ctx.world.require_def("treaty", t.def)
			if not Result.is_ok(found): return found
			var def: Dictionary = found.value
			if t.get("broken", false): continue
			if ["trade", "shell-pact"].has(def.kind):
				var researched: Dictionary = Rnd.treaty_research(s, ctx, r, t)
				if not Result.is_ok(researched): return researched
			if t.endDay <= s.clock.day:
				var driven: Dictionary = Drivers.drive(s, ctx, "treaty-honored", r.a, r.b)
				if not Result.is_ok(driven): return driven
				var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effects(s, ctx, def.onExpire, {"faction": r.a, "targetFaction": r.b})
				if not Result.is_ok(applied): return applied
				var emitted: Dictionary = ctx.emit.call("TreatyExpired", {"a": r.a, "b": r.b, "treaty": t.def, "kind": def.kind})
				if not Result.is_ok(emitted): return emitted
				# 原條約實例身分相等；不移除同值的其他獨立條約。
				for i: int in range(r.treaties.size()):
					if is_same(r.treaties[i], t): r.treaties.remove_at(i); break
				if def.kind == "ceasefire": r["value"] = min(r.value, -30)
				if def.kind == "alliance" and r.value >= 30:
					var signed: Dictionary = sign_treaty(s, ctx, r.a, r.b, def.id)
					if not Result.is_ok(signed): return signed
				continue
			for pair: Array in [[r.a, r.b], [r.b, r.a]]:
				var condition: Dictionary = Cond.eval_ops_cond(s, ctx, def.breakIf, {"faction": pair[0], "targetFaction": pair[1]})
				if not Result.is_ok(condition): return condition
				if condition.value:
					var broken: Dictionary = break_treaty(s, ctx, r, t, pair[0])
					if not Result.is_ok(broken): return broken
					break
	return Lineages.sync_lineages(s, ctx)


static func _collation_29(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.def, b.def) < 0
