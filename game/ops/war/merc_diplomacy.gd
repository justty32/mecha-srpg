extends RefCounted

const Result = preload("res://game/core/result.gd")
const Merc = preload("res://game/ops/war/merc.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Drivers = preload("res://game/ops/war/drivers.gd")

static func rep(s: Dictionary, ctx: Dictionary, id: Variant, amount: float, reason: String) -> Dictionary:
	if id == null or id == "" or not s.factions.has(id): return Result.success(null)
	var f: Dictionary = s.factions[id]; f["rep"] = clamp(f.rep + amount, -100, 100)
	var emitted: Dictionary = ctx.emit.call("ReputationChanged", {"faction": id, "delta": amount, "reason": reason})
	return Result.success(null) if Result.is_ok(emitted) else emitted

static func join_diplomacy(s: Dictionary, ctx: Dictionary, c: Dictionary, op: Dictionary) -> Dictionary:
	if c.get("merc", {}).get("diplomacy", false): return Result.success(null)
	if c.has("merc"): c.merc["diplomacy"] = true
	var enemy: Variant = op.actor if c.get("side") == "target" else op.target.get("faction")
	if enemy != null and enemy != "":
		var cfg: Dictionary = Merc.merc_rules(ctx, c)
		if not Result.is_ok(cfg): return cfg
		var changed: Dictionary = rep(s, ctx, enemy, -cfg.value.enemyRep[0], "player-join")
		if not Result.is_ok(changed): return changed
		if s.factions.has(enemy): s.factions[enemy].memory.append({"day": s.clock.day, "kind": "fought-against", "ref": c.id})
		for id: String in Drivers.allies(s, enemy):
			if id != c.issuer:
				changed = rep(s, ctx, id, -5, "player-join")
				if not Result.is_ok(changed): return changed
	for id: String in Drivers.allies(s, c.issuer):
		if id != enemy:
			var changed: Dictionary = rep(s, ctx, id, 2, "player-join")
			if not Result.is_ok(changed): return changed
	return Result.success(null)

static func betray(s: Dictionary, ctx: Dictionary, c: Dictionary, beneficiary: Variant, reason: String) -> Dictionary:
	if c.get("merc", {}).get("betrayed", false): return Result.success(null)
	if c.has("merc"): c.merc["betrayed"] = true
	for entry: Array in [[c.issuer, -40], [Relations.faction_id(s, ctx, "faction/residual-league"), -15], [beneficiary, 10]]:
		var changed: Dictionary = rep(s, ctx, entry[0], entry[1], "player-betray")
		if not Result.is_ok(changed): return changed
	var cfg: Dictionary = Merc.merc_rules(ctx, c)
	if not Result.is_ok(cfg): return cfg
	var calendar: Dictionary = ctx.world.require_def("calendar", s.calendar)
	if not Result.is_ok(calendar): return calendar
	s.flags["blacklist:" + c.issuer] = s.clock.day + cfg.value.blacklistMonths * calendar.value.daysPerMonth
	if beneficiary != null and beneficiary != "": Relations.change_relation(s, ctx, c.issuer, beneficiary, -6, "player-betray", 1)
	s.factions[c.issuer].memory.append({"day": s.clock.day, "kind": "betrayed", "ref": c.id})
	var emitted: Dictionary = ctx.emit.call("Betrayed", {"contract": c.id, "victim": c.issuer, "beneficiary": beneficiary if beneficiary != null else "player", "reason": reason})
	return Result.success(null) if Result.is_ok(emitted) else emitted
