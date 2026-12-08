extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Blight = preload("res://game/ops/world/blight.gd")
static var _powers: Dictionary = {}

static func model_power(ctx: Dictionary) -> Dictionary:
	var identity: int = ctx.world.get_instance_id()
	if _powers.has(identity) and _powers[identity].world.get_ref() == ctx.world: return _powers[identity].power
	var cfg: Dictionary = ctx.world.all("forces")[0]
	var power: Dictionary = {}
	for m: Dictionary in ctx.world.all("model"): power[m.id] = cfg.gp[m.tier]
	_powers[identity] = {"world": weakref(ctx.world), "power": power}
	return power

static func strength(force: Dictionary, power: Dictionary) -> float:
	var value: float = 0
	for u: Dictionary in force.units: value += u.count * power.get(u.model, 0) * u.readiness
	return value

static func rift_strength(s: Dictionary, ctx: Dictionary, r: Dictionary) -> Dictionary:
	var cfg: Dictionary = ctx.world.all("forces")[0]
	var blight: Dictionary = Blight.blight_at(s, ctx, r.at)
	if not Result.is_ok(blight): return blight
	var depth: Variant = blight.value.depth if blight.value != null else null
	return Result.success(cfg.gp[r.width] * cfg.rift.width + (3 if depth == "core" else (2 if depth == "deep" else 1)) * cfg.rift.depth + r.anchorAge * cfg.rift.age)

static func merge_units(force: Dictionary, units: Array) -> void:
	for u: Dictionary in units:
		var old: Variant = null
		for v: Dictionary in force.units:
			if v.model == u.model: old = v; break
		if old == null: force.units.append(u.duplicate())
		elif old.count + u.count > 0:
			old["readiness"] = float(old.count * old.readiness + u.count * u.readiness) / (old.count + u.count); old["count"] += u.count
	Collation.stable_sort(force.units, _collation_23)

static func forces_daily(s: Dictionary, ctx: Dictionary) -> Dictionary:
	if not s.has("warRng"): return Result.success(null)
	var configs: Array = ctx.world.all("forces")
	if configs.is_empty(): return Result.success(null)
	var cfg: Dictionary = configs[0]
	var ids: Array = s.factions.keys(); ids.sort()
	var rnd: Variant = load("res://game/ops/war/rnd.gd")
	for id: String in ids:
		var f: Dictionary = s.factions[id]
		var force: Variant = f.get("forces")
		if force == null or not f.alive: continue
		var at: Dictionary = Loc.place_at(s, ctx, force.pos)
		if not Result.is_ok(at): return at
		if f.territoryNow.has(at.value if at.value != null else ""): force["supply"] = min(100, force.supply + cfg.homeSupply)
		if s.clock.dom != 1: continue
		for u: Dictionary in force.units: u["readiness"] = min(1, u.readiness + cfg.readiness)
		var budget: float = cfg.replenish.get(f.scaleNow, 0)
		var pool: Array = []
		for model: String in rnd.faction_model_pool(s, ctx, id):
			var def: Dictionary = ctx.world.require_def("model", model)
			if not Result.is_ok(def): return def
			if def.value.role != "captain": pool.append(def.value)
		while budget > 0:
			var eligible: Array = []
			var weights: Dictionary = {}
			for m: Dictionary in pool:
				if cfg.gp[m.tier] <= budget:
					eligible.append(m)
					var weight: Dictionary = rnd.replenish_weight(s, ctx, m)
					if not Result.is_ok(weight): return weight
					weights[m.id] = weight.value
			if eligible.is_empty(): break
			var draw: Dictionary = Rng.pick_weighted(s.warRng, eligible, func(m: Dictionary) -> float: return weights[m.id])
			if not Result.is_ok(draw): return draw
			merge_units(force, [{"model": draw.value.id, "count": 1, "readiness": 1}]); budget -= cfg.gp[draw.value.tier]
	return Result.success(null)


static func _collation_23(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.model, b.model) < 0
