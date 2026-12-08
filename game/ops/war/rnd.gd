extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Lineages = preload("res://game/ops/war/lineages.gd")
const Places = preload("res://game/ops/world/places.gd")

static func init_rnd(s: Dictionary, ctx: Dictionary, ids: Array) -> Dictionary:
	for id: String in ids:
		var f: Dictionary = s.factions[id]
		var lineages: Array = Lineages.held_lineages(s, ctx, id)
		var released: Array = []
		for m: Dictionary in ctx.world.all("model"):
			if m.role != "captain" and maker_can_research(s, ctx, id, m) and lineages.has(m.lineage) and m.availableFrom.has("month") and m.availableFrom.month <= 0: released.append(m.id)
		f["rnd"] = {"points": 0, "released": released, "lineages": lineages, "stalled": []}
		f["rndProgress"] = {"acquired": {}, "held": lineages.duplicate(), "lastDay": s.clock.day}
		if not s.has("models"): s["models"] = {}
		for model: String in released:
			if not s.models.has(model): s.models[model] = {"def": model, "releasedDay": s.clock.day, "by": id}
	return Result.success(null)

static func is_model_generic(s: Dictionary, model: Dictionary) -> bool:
	return model.get("generic", false) or s.get("models", {}).get(model.id, {}).has("genericSince")

static func maker_can_research(s: Dictionary, ctx: Dictionary, faction: String, model: Dictionary) -> bool:
	var lineage: Variant = ctx.world.get_def("lineage", model.lineage)
	return lineage == null or lineage.source != "generic" or is_model_generic(s, model) or model.maker == "generic" or Relations.faction_id(s, ctx, model.maker) == faction

static func rep_gate(s: Dictionary, ctx: Dictionary, model: Dictionary) -> Dictionary:
	if is_model_generic(s, model) or model.maker == "generic": return Result.success(null)
	var cfg: Dictionary = Places.world_rules(ctx)
	if not Result.is_ok(cfg): return cfg
	return Result.success(cfg.value.repGate.overrides.get(model.id, cfg.value.repGate.byTier.get(model.tier)))

static func rep_gate_blocked(s: Dictionary, ctx: Dictionary, model: Dictionary) -> Dictionary:
	var need: Dictionary = rep_gate(s, ctx, model)
	if not Result.is_ok(need): return need
	if need.value == null: return Result.success(null)
	var faction: Variant = Relations.faction_id(s, ctx, model.maker)
	if faction == null: faction = model.maker
	var have: float = s.factions.get(faction, {}).get("rep", 0)
	return Result.success({"faction": faction, "need": need.value, "have": have} if have < need.value else null)

static func model_visible_at(s: Dictionary, ctx: Dictionary, model: Dictionary, node: String) -> Dictionary:
	if model.role == "captain" or not s.get("models", {}).get(model.id, {}).has("releasedDay"): return Result.success(false)
	if is_model_generic(s, model) or model.exportPolicy == "open": return Result.success(true)
	var place: Variant = Places.place_def(s, ctx, node)
	var raw: Variant = s.places.get(node, {}).get("ownerOverride", place.get("owner") if place != null else null)
	var owner: Variant = Relations.faction_id(s, ctx, raw) if raw != null else null
	if raw == null:
		for id: String in s.factions:
			if s.factions[id].territoryNow.has(node): owner = id; break
	var maker: Variant = Relations.faction_id(s, ctx, model.maker)
	if owner == null or maker == null: return Result.success(false)
	if owner == maker: return Result.success(true)
	var r: Variant = Relations.relation(s, owner, maker)
	return Result.success(model.exportPolicy == "licensed" and r != null and (Relations.RELATION_RANK[r.state] >= Relations.RELATION_RANK.friendly or Relations.has_treaty(s, ctx, r, "trade")))

static func rnd_income(s: Dictionary, ctx: Dictionary, id: String) -> Dictionary:
	var f: Dictionary = s.factions[id]
	var rnd: Dictionary = f.rnd
	var def: Dictionary = ctx.world.require_def("faction-ops", f.def)
	if not Result.is_ok(def): return def
	var base: Dictionary = {"state": 12, "company": 10, "city": 5, "cult": 5, "guild": 1, "band": 1}
	var active: int = 0
	for lineage: String in rnd.lineages:
		if not rnd.stalled.has(lineage): active += 1
	var trades: int = 0
	var at_war: bool = false
	for r: Dictionary in s.get("relations", {}).values():
		if r.a != id and r.b != id: continue
		if r.state == "war": at_war = true
		for t: Dictionary in r.treaties:
			var treaty: Variant = ctx.world.get_def("treaty", t.def)
			if not t.get("broken", false) and t.endDay > s.clock.day and treaty != null and treaty.kind == "trade": trades += 1
	var lost: int = 0
	for n: String in def.value.territory:
		if not f.territoryNow.has(n): lost += 1
	return Result.success(max(0, base.get(f.scaleNow, 1) + active * 2 + trades - (3 if at_war else 0) - (2 if f.get("forces", {}).get("supply", 100) < 30 else 0) - lost))

static func model_available(s: Dictionary, _ctx: Dictionary, faction: String, model: Dictionary) -> bool:
	var rnd: Variant = s.factions.get(faction, {}).get("rnd")
	if rnd == null: return false
	var from: Dictionary = model.availableFrom
	if from.has("month"): return s.clock.month >= from.month
	if from.has("lineage"): return rnd.lineages.has(from.lineage) and not rnd.stalled.has(from.lineage)
	if s.flags.get(from.event, 0): return true
	for e: Dictionary in s.log:
		if ["Chosen", "EventResolved"].has(e.type) and (e.payload.get("event") == from.event or e.payload.get("def") == from.event): return true
	return false

static func rnd_candidates(s: Dictionary, ctx: Dictionary, faction: String) -> Array:
	var rnd: Variant = s.factions.get(faction, {}).get("rnd")
	if rnd == null: return []
	var pool: Array = []
	for m: Dictionary in ctx.world.all("model"):
		if m.role == "captain" or not maker_can_research(s, ctx, faction, m) or rnd.released.has(m.id) or not rnd.lineages.has(m.lineage) or rnd.stalled.has(m.lineage) or not model_available(s, ctx, faction, m): continue
		var ready: bool = true
		for id: String in m.requires:
			if not rnd.released.has(id): ready = false; break
		if ready: pool.append(m)
	return pool

static func research_weight(s: Dictionary, ctx: Dictionary, faction: String, model: Dictionary) -> Dictionary:
	var lineage: Variant = ctx.world.get_def("lineage", model.lineage)
	var def: Dictionary = ctx.world.require_def("faction-ops", faction)
	if not Result.is_ok(def): return def
	var style: float = 2 if (lineage != null and lineage.traits.naming == def.value.faction.split("/")[-1]) or Relations.faction_id(s, ctx, model.maker) == faction else 1
	var days: Dictionary = Lineages.month_days(s, ctx)
	if not Result.is_ok(days): return days
	var loss: float = 0
	for o: Dictionary in s.get("operations", {}).values():
		if o.actor != faction or o.startDay < s.clock.day - days.value: continue
		for u: Dictionary in o.force.units:
			var m: Variant = ctx.world.get_def("model", u.model)
			if m != null and m.tier == model.tier: loss += u.count * (1 - u.readiness)
	return Result.success(style * (1 + loss))

static func release(s: Dictionary, ctx: Dictionary, faction: String, model: Dictionary) -> Dictionary:
	var rnd: Dictionary = s.factions[faction].rnd
	if not rnd.released.has(model.id): rnd.released.append(model.id)
	rnd.released.sort()
	if not s.has("models"): s["models"] = {}
	if not s.models.has(model.id): s.models[model.id] = {"def": model.id, "by": faction}
	if not s.models[model.id].has("releasedDay"): s.models[model.id]["releasedDay"] = s.clock.day
	var emitted: Dictionary = ctx.emit.call("ModelReleased", {"faction": faction, "model": model.id})
	return Result.success(null) if Result.is_ok(emitted) else emitted

static func rnd_monthly2f(s: Dictionary, ctx: Dictionary) -> Dictionary:
	if not s.has("warRng"): return Result.success(null)
	var synced: Dictionary = Lineages.sync_lineages(s, ctx)
	if not Result.is_ok(synced): return synced
	if s.clock.dom != 1: return Result.success(null)
	var ids: Array = s.factions.keys(); ids.sort()
	for id: String in ids:
		var f: Dictionary = s.factions[id]
		var rnd: Variant = f.get("rnd")
		if not f.alive or rnd == null or f.get("rndProgress", {}).get("lastDay") == s.clock.day: continue
		if not f.has("rndProgress"): f["rndProgress"] = {"acquired": {}, "held": Lineages.held_lineages(s, ctx, id)}
		f.rndProgress["lastDay"] = s.clock.day
		var income: Dictionary = rnd_income(s, ctx, id)
		if not Result.is_ok(income): return income
		rnd["points"] += income.value
		var pool: Array = rnd_candidates(s, ctx, id)
		if rnd.has("current"):
			var valid: bool = false
			for m: Dictionary in pool:
				if m.id == rnd.current.model: valid = true; break
			if not valid:
				if not f.rndProgress.has("suspended"): f.rndProgress["suspended"] = {}
				f.rndProgress.suspended[rnd.current.model] = rnd.current.done; rnd.erase("current")
		if not rnd.has("current") and not pool.is_empty():
			var weights: Dictionary = {}
			for m: Dictionary in pool:
				var weight: Dictionary = research_weight(s, ctx, id, m)
				if not Result.is_ok(weight): return weight
				weights[m.id] = weight.value
			var draw: Dictionary = Rng.pick_weighted(s.warRng, pool, func(m: Dictionary) -> float: return weights[m.id])
			if not Result.is_ok(draw): return draw
			var model: String = draw.value.id
			rnd["current"] = {"model": model, "done": f.rndProgress.get("suspended", {}).get(model, 0)}
			if f.rndProgress.has("suspended"): f.rndProgress.suspended.erase(model)
		if not rnd.has("current"): continue
		rnd.current["done"] += rnd.points; rnd["points"] = 0
		var model: Dictionary = ctx.world.require_def("model", rnd.current.model)
		if not Result.is_ok(model): return model
		if rnd.current.done >= model.value.cost:
			var released: Dictionary = release(s, ctx, id, model.value)
			if not Result.is_ok(released): return released
			rnd.erase("current")
	return Result.success(null)

static func replenish_weight(s: Dictionary, ctx: Dictionary, model: Dictionary) -> Dictionary:
	if model.role == "captain": return Result.success(0)
	var age: float = max(0, s.clock.day - s.get("models", {}).get(model.id, {}).get("releasedDay", s.clock.day))
	var configs: Array = ctx.world.all("forces")
	var mult: float = 1.0 / (configs[0].gp.get(model.tier, 1) if not configs.is_empty() else 1)
	var days: Dictionary = Lineages.month_days(s, ctx)
	if not Result.is_ok(days): return days
	return Result.success((age + days.value) * mult)

static func faction_model_pool(s: Dictionary, ctx: Dictionary, faction: String) -> Array:
	var def: Variant = ctx.world.get_def("faction-ops", faction)
	if def == null:
		for f: Dictionary in ctx.world.all("faction-ops"):
			if f.faction == faction: def = f; break
	if def == null: return []
	var released: Variant = s.factions.get(def.id, {}).get("rnd", {}).get("released")
	if released != null:
		var copy: Array = released.duplicate(); copy.sort(); return copy
	var pool: Array = []
	for m: Dictionary in ctx.world.all("model"):
		if (m.maker == def.faction or m.maker == def.id or m.generic) and m.role != "captain" and m.availableFrom.has("month") and m.availableFrom.month <= 0: pool.append(m.id)
	return pool

static func on_operation_success(s: Dictionary, ctx: Dictionary, op: Dictionary) -> Dictionary:
	return load("res://game/ops/war/rnd_events.gd").on_operation_success(s, ctx, op)
static func leak_model(s: Dictionary, ctx: Dictionary, id: String, by: Variant = null) -> Dictionary:
	return load("res://game/ops/war/rnd_events.gd").leak_model(s, ctx, id, by)
static func treaty_research(s: Dictionary, ctx: Dictionary, r: Dictionary, treaty: Dictionary) -> Dictionary:
	return load("res://game/ops/war/rnd_events.gd").treaty_research(s, ctx, r, treaty)
