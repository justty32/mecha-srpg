extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Rnd = preload("res://game/ops/war/rnd.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Drivers = preload("res://game/ops/war/drivers.gd")
const Lineages = preload("res://game/ops/war/lineages.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Places = preload("res://game/ops/world/places.gd")
const NumberText = preload("res://game/core/number_text.gd")

static func _model_parameter(model: Dictionary, key: String, fallback: float) -> float:
	for tag: String in model.tags:
		if tag.begins_with(key + ":"):
			var value: float = NumberText.number(tag.substr(key.length() + 1))
			return clamp(value, 0, 1) if is_finite(value) else fallback
	return fallback

static func on_operation_success(s: Dictionary, ctx: Dictionary, op: Dictionary) -> Dictionary:
	if not s.has("warRng") or not s.factions.get(op.actor, {}).has("rnd"): return Result.success(null)
	var synced: Dictionary = Lineages.sync_lineages(s, ctx)
	if not Result.is_ok(synced): return synced
	var models: Array = []
	for u: Dictionary in op.force.units:
		if u.count <= 0: continue
		var model: Dictionary = ctx.world.require_def("model", u.model)
		if not Result.is_ok(model): return model
		models.append(model.value)
	var candidates: Array = []
	for m: Dictionary in ctx.world.all("model"):
		if m.role != "captain" or s.get("models", {}).has(m.id) or not Rnd.model_available(s, ctx, op.actor, m): continue
		var ready: bool = true
		for id: String in m.requires:
			if not s.factions[op.actor].rnd.released.has(id): ready = false; break
		if not ready: continue
		var predecessor: bool = false
		var maximum: float = -INF
		for base: Dictionary in models:
			if base.series != m.series: continue
			maximum = max(maximum, base.mark)
			if base.mark + 1 == m.mark: predecessor = true
		if predecessor and m.mark == maximum + 1: candidates.append(m)
	if not candidates.is_empty():
		var draw: Dictionary = Rng.pick_weighted(s.warRng, candidates, func(_m: Dictionary) -> float: return 1)
		if not Result.is_ok(draw): return draw
		var model: Dictionary = draw.value
		if Rng.next_float(s.warRng) < _model_parameter(model, "captain-chance", 0):
			var released: Dictionary = Rnd.release(s, ctx, op.actor, model)
			if not Result.is_ok(released): return released
			op.force.units.append({"model": model.id, "count": 1, "readiness": 1})
			if op.has("contributions"):
				if not op.contributions.has(op.actor): op.contributions[op.actor] = []
				op.contributions[op.actor].append({"model": model.id, "count": 1, "readiness": 1})
			var frame: Dictionary = ctx.db.require_def("frame", model.frame)
			if not Result.is_ok(frame): return frame
			var emitted: Dictionary = ctx.emit.call("CaptainCreated", {"operation": op.id, "faction": op.actor, "model": model.id, "count": 1, "name": frame.value.name})
			if not Result.is_ok(emitted): return emitted
	var def: Dictionary = ctx.world.require_def("operation", op.def)
	if not Result.is_ok(def): return def
	var at: Dictionary = Loc.place_at(s, ctx, op.target.loc)
	if not Result.is_ok(at): return at
	var node: Variant = Places.place_def(s, ctx, at.value if at.value != null else "")
	if not ["seize", "raid"].has(def.value.kind) or node == null or not node.tags.has("workshop") or not op.target.has("faction"): return Result.success(null)
	var configs: Array = ctx.world.all("forces")
	for model: Dictionary in ctx.world.all("model"):
		if Rnd.is_model_generic(s, model) or model.exportPolicy == "open" or not s.get("models", {}).get(model.id, {}).has("releasedDay") or Relations.faction_id(s, ctx, model.maker) != op.target.faction: continue
		if Rng.next_float(s.warRng) < 0.3 / sqrt(configs[0].gp.get(model.tier, 1) if not configs.is_empty() else 1):
			var leaked: Dictionary = leak_model(s, ctx, model.id, op.actor)
			if not Result.is_ok(leaked): return leaked
	return Result.success(null)

static func leak_model(s: Dictionary, ctx: Dictionary, id: String, by: Variant = null) -> Dictionary:
	var found: Dictionary = ctx.world.require_def("model", id)
	if not Result.is_ok(found): return found
	var model: Dictionary = found.value
	if Rnd.is_model_generic(s, model): return Result.success(null)
	var maker: Variant = Relations.faction_id(s, ctx, model.maker)
	if not s.has("models"): s["models"] = {}
	if not s.models.has(model.id): s.models[model.id] = {"def": model.id, "by": maker if maker != null else (by if by != null else "generic")}
	var state: Dictionary = s.models[model.id]
	state["genericSince"] = s.clock.day
	if not state.has("releasedDay"): state["releasedDay"] = s.clock.day
	for f: Dictionary in s.factions.values():
		if f.alive and f.has("rnd"):
			if not f.rnd.released.has(model.id): f.rnd.released.append(model.id)
			f.rnd.released.sort()
	if maker != null and by == "player": s.factions[maker]["rep"] = max(-100, s.factions[maker].rep - 15)
	elif maker != null and by != null and Relations.faction_id(s, ctx, by) != null and not ctx.world.all("affinity").is_empty():
		var driven: Dictionary = Drivers.drive(s, ctx, "tech-leak", maker, Relations.faction_id(s, ctx, by))
		if not Result.is_ok(driven): return driven
	var payload: Dictionary = {"model": model.id}
	if by != null: payload["by"] = by
	var emitted: Dictionary = ctx.emit.call("TechLeaked", payload)
	return Result.success(null) if Result.is_ok(emitted) else emitted

static func treaty_research(s: Dictionary, ctx: Dictionary, r: Dictionary, treaty: Dictionary) -> Dictionary:
	var def: Dictionary = ctx.world.require_def("treaty", treaty.def)
	if not Result.is_ok(def): return def
	var kind: String = def.value.kind
	if treaty.get("broken", false) or (kind != "shell-pact" and kind != "trade"): return Result.success(null)
	if kind == "trade":
		var days: Dictionary = Lineages.month_days(s, ctx)
		if not Result.is_ok(days): return days
		if s.clock.day - treaty.signedDay < 6 * days.value: return Result.success(null)
	elif s.clock.day < treaty.endDay: return Result.success(null)
	for model: Dictionary in ctx.world.all("model"):
		if model.exportPolicy == "licensed" and s.get("models", {}).get(model.id, {}).has("releasedDay") and [r.a, r.b].has(Relations.faction_id(s, ctx, model.maker)):
			var leaked: Dictionary = leak_model(s, ctx, model.id)
			if not Result.is_ok(leaked): return leaked
	return Result.success(null)
