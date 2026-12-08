extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Rnd = preload("res://game/ops/war/rnd.gd")
const Places = preload("res://game/ops/world/places.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func war_faction_ids(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var keys: Array = s.factions.keys(); keys.sort()
	var ids: Array = []
	for id: String in keys:
		var f: Dictionary = s.factions[id]
		var def: Dictionary = ctx.world.require_def("faction-ops", f.def)
		if not Result.is_ok(def): return def
		var core: Variant = ctx.db.get_def("faction", def.value.faction)
		if f.alive and core != null and not core.tags.has("kaiju") and core.id.split(":")[-1] != "faction/migrant-crew": ids.append(id)
	return Result.success(ids)

static func init_war(s: Dictionary, ctx: Dictionary, seed: Variant) -> Dictionary:
	var configs: Array = ctx.world.all("forces")
	if configs.is_empty() or ctx.world.all("operation").is_empty(): return Result.success(null)
	var cfg: Dictionary = configs[0]
	var seeded: Dictionary = Rng.create_rng(seed, 0x5741)
	if not Result.is_ok(seeded): return seeded
	s["warRng"] = seeded.value; s["operations"] = {}; s["models"] = {}; s["shells"] = {}; s["relations"] = {}
	var faction_ids: Dictionary = war_faction_ids(s, ctx)
	if not Result.is_ok(faction_ids): return faction_ids
	var ids: Array = faction_ids.value
	for id: String in ids:
		var f: Dictionary = s.factions[id]
		var def: Dictionary = ctx.world.require_def("faction-ops", id)
		if not Result.is_ok(def): return def
		var pool: Array = Rnd.faction_model_pool(s, ctx, id)
		if f.territoryNow.is_empty(): continue
		var home: String = f.territoryNow[0]
		for node: String in f.territoryNow:
			var place: Dictionary = Places.require_place(s, ctx, node)
			if not Result.is_ok(place): return place
			if place.value.get("owner", "") == "": s.places[node]["ownerOverride"] = def.value.faction
		var units: Array = []
		for u: Dictionary in def.value.get("roster", []):
			var model: Variant = ctx.world.get_def("model", u.model) if u.has("model") else null
			if not u.has("model"):
				for m: Dictionary in ctx.world.all("model"):
					if m.frame == u.frame: model = m; break
			if model != null and pool.has(model.id): units.append({"model": model.id, "count": u.count, "readiness": 1})
		var loc: Dictionary = Loc.place_loc(s, ctx, home)
		if not Result.is_ok(loc): return loc
		f["forces"] = {"units": units, "supply": cfg.initialSupply, "morale": 0, "pos": loc.value, "speed": cfg.speed}
		f["shells"] = []; f["ops"] = []; f["prestige"] = 0
	for shell: Dictionary in cfg.shells:
		var copied: Dictionary = Clone.clone_value(shell)
		if not Result.is_ok(copied): return copied
		var copy: Dictionary = copied.value
		if copy.holder is String and copy.holder != "player":
			var faction: Variant = Relations.faction_id(s, ctx, copy.holder)
			if faction != null: copy["holder"] = faction
		s.shells[copy.id] = copy
		if copy.holder is String and s.factions.get(copy.holder, {}).has("shells"): s.factions[copy.holder].shells.append(copy.id)
	var initialized: Dictionary = Rnd.init_rnd(s, ctx, ids)
	if not Result.is_ok(initialized): return initialized
	var affinities: Array = ctx.world.all("affinity")
	var aff: Variant = affinities[0] if not affinities.is_empty() else null
	for i: int in range(ids.size()):
		var a: String = ids[i]
		for b: String in ids.slice(i + 1):
			var pair: Variant = null
			if aff != null:
				for p: Dictionary in aff.pairs:
					var x: Variant = Relations.faction_id(s, ctx, p.a)
					var y: Variant = Relations.faction_id(s, ctx, p.b)
					if Relations.relation_key(x if x != null else p.a, y if y != null else p.b) == Relations.relation_key(a, b): pair = p; break
			var da: Dictionary = ctx.world.require_def("faction-ops", a)
			if not Result.is_ok(da): return da
			var db: Dictionary = ctx.world.require_def("faction-ops", b)
			if not Result.is_ok(db): return db
			var culture: bool = false
			for tag: String in da.value.tags:
				if tag.begins_with("culture:") and db.value.tags.has(tag): culture = true; break
			var baseline: float = pair.get("baseline", -20 if pair.get("rivalry", false) else (10 if culture else 0)) if pair != null else (10 if culture else 0)
			var r: Dictionary = {"a": a, "b": b, "value": pair.get("value", baseline) if pair != null else baseline, "baseline": baseline, "state": "neutral", "treaties": [], "grievances": [], "weariness": 0, "since": s.clock.day}
			r["state"] = Relations.next_relation_state(r, false, false)
			s.relations[Relations.relation_key(a, b)] = r
	return Result.success(null)
