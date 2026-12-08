extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Result = preload("res://game/core/result.gd")
const Places = preload("res://game/ops/world/places.gd")
const Cond = preload("res://game/ops/content/cond.gd")
const GRADES := ["D", "C", "B", "A", "S", "SS", "SSS"]

static func trade_partners(s: Dictionary, ctx: Dictionary, market: Dictionary) -> Dictionary:
	var p := Places.require_place(s, ctx, market.place)
	if not Result.is_ok(p): return p
	var raw: Variant = s.places.get(market.place, {}).get("ownerOverride", p.value.get("owner")); var owner: Variant = null
	var rel: GDScript = load("res://game/ops/war/relations.gd")
	if raw: owner = rel.faction_id(s, ctx, raw)
	else:
		for id in s.factions:
			if market.place in s.factions[id].territoryNow: owner = id; break
	var result: Array = []
	for r in s.get("relations", {}).values():
		if (r.a == owner or r.b == owner) and rel.has_treaty(s, ctx, r, "trade"): result.append(r.b if r.a == owner else r.a)
	result.sort(); return Result.success(result)

static func matches(ctx: Dictionary, model: Dictionary, item: Dictionary) -> bool:
	var f: Dictionary = item.filter
	var lineage: Variant = ctx.world.get_def("lineage", f.lineage) if f.get("lineage") else null
	var maker: Variant = ctx.world.get_def("faction-ops", f.maker) if f.get("maker") else null
	var faction: Variant = ctx.db.get_def("faction", f.maker) if f.get("maker") else null
	return (not f.get("lineage") or lineage != null and lineage.id == model.lineage) and (not f.get("maker") or f.maker == model.maker or maker != null and maker.faction == model.maker or faction != null and faction.id == model.maker) and GRADES.find(model.tier) <= GRADES.find(f.tierMax)

static func model_visible(s: Dictionary, ctx: Dictionary, model: Dictionary, place: String) -> Dictionary:
	var rnd: GDScript = load("res://game/ops/war/rnd.gd")
	var visible: Dictionary = rnd.model_visible_at(s, ctx, model, place)
	if not Result.is_ok(visible): return visible
	if visible.value: return visible
	if model.role == "captain" or not s.get("models", {}).get(model.id, {}).has("releasedDay"): return Result.success(false)
	var gate: Dictionary = rnd.rep_gate(s, ctx, model)
	if not Result.is_ok(gate): return gate
	if gate.value == null: return Result.success(false)
	var blocked: Dictionary = rnd.rep_gate_blocked(s, ctx, model)
	return Result.success(blocked.value == null) if Result.is_ok(blocked) else blocked

static func market_reputation(s: Dictionary, ctx: Dictionary, item: Dictionary) -> Dictionary:
	var models: Array = []
	if item.get("model"):
		var m: Dictionary = ctx.world.require_def("model", item.model)
		if not Result.is_ok(m): return m
		models.append(m.value)
	else: models = ctx.world.all("model").filter(func(m: Dictionary) -> bool: return m.frame == item.def)
	if models.is_empty(): return Result.success(null)
	var rnd: GDScript = load("res://game/ops/war/rnd.gd"); var gates: Dictionary = {}
	for m in models:
		var gate: Dictionary = rnd.rep_gate(s, ctx, m)
		if not Result.is_ok(gate): return gate
		if gate.value == null: return Result.success(null)
		gates[m.id] = gate.value
	Collation.stable_sort(models, _collation_41.bind(gates))
	var model: Dictionary = models[0]; var blocked: Dictionary = rnd.rep_gate_blocked(s, ctx, model)
	if not Result.is_ok(blocked): return blocked
	if blocked.value != null:
		var result: Dictionary = blocked.value.duplicate(); result["blocked"] = true; return Result.success(result)
	var faction: Variant = load("res://game/ops/war/relations.gd").faction_id(s, ctx, model.maker)
	if faction == null: faction = model.maker
	return Result.success({"faction": faction, "need": gates[model.id], "have": s.factions.get(faction, {}).get("rep", 0), "blocked": false})

static func listings(s: Dictionary, ctx: Dictionary, market: Dictionary, resale: bool = false, include_imports: bool = true) -> Dictionary:
	var result: Array = []
	for list in market.lists:
		for item in list.items: result.append({"kind": list.kind, "item": item})
		if list.kind != "frame": continue
		for item in list.get("filters", []):
			for model in ctx.world.all("model"):
				if not matches(ctx, model, item): continue
				if not resale:
					var visible := model_visible(s, ctx, model, market.place)
					if not Result.is_ok(visible): return visible
					if not visible.value: continue
				var fixed := {"def": model.frame, "weight": item.weight, "stockMax": item.stockMax, "model": model.id}
				if item.has("basePrice"): fixed["basePrice"] = item.basePrice
				result.append({"kind": "frame", "item": fixed})
	var partners := trade_partners(s, ctx, market) if include_imports else Result.success([])
	if not Result.is_ok(partners): return partners
	if not partners.value.is_empty():
		var template: Variant = null
		for m in ctx.world.all("market"):
			for l in m.lists:
				if l.kind != "frame": continue
				for i in l.get("filters", []):
					if i.has("basePrice"): template = i; break
				if template != null: break
			if template != null: break
		if template != null:
			for model in ctx.world.all("model"):
				var maker: Variant = load("res://game/ops/war/relations.gd").faction_id(s, ctx, model.maker)
				var released: bool = s.get("models", {}).get(model.id, {}).has("releasedDay") or s.factions.values().any(func(f: Dictionary) -> bool: return model.id in f.get("rnd", {}).get("released", []))
				if not maker or maker not in partners.value or not released or model.role == "captain" or model.exportPolicy == "restricted" and not load("res://game/ops/war/rnd.gd").is_model_generic(s, model): continue
				var existing: Variant = null
				for l in result:
					if l.item.def == model.frame: existing = l; break
				if existing != null:
					existing["item"] = existing.item.duplicate(); existing.item["imported"] = true
				else: result.append({"kind": "frame", "item": {"def": model.frame, "weight": template.weight, "stockMax": template.stockMax, "basePrice": template.basePrice, "model": model.id, "imported": true}})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.item.def < b.item.def)
	return Result.success(result)

static func market_listings(s: Dictionary, ctx: Dictionary, market: Dictionary) -> Dictionary:
	var old: Variant = s.get("markets", {}).get(market.id)
	if old == null: return listings(s, ctx, market)
	var dynamic: Array = []
	for l in old.get("dynamic", []):
		if l.item.get("model"):
			var model: Dictionary = ctx.world.require_def("model", l.item.model)
			if not Result.is_ok(model): return model
			var visible := model_visible(s, ctx, model.value, market.place)
			if not Result.is_ok(visible): return visible
			if not visible.value: continue
		dynamic.append(l)
	var result: Array = []
	for list in market.lists:
		for item in list.items:
			if not dynamic.any(func(l: Dictionary) -> bool: return l.item.def == item.def): result.append({"kind": list.kind, "item": item})
	result.append_array(dynamic); result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.item.def < b.item.def)
	return Result.success(result)

static func dynamic_state(items: Array) -> Dictionary:
	var dynamic: Array = items.filter(func(l: Dictionary) -> bool: return l.item.has("model") or bool(l.item.get("imported")))
	return {"dynamic": dynamic} if not dynamic.is_empty() else {}

static func default_stock(items: Array) -> Dictionary:
	var result: Dictionary = {}
	for l in items: result[l.item.def] = l.item.stockMax
	return result

static func market_price(s: Dictionary, ctx: Dictionary, market: Dictionary, item: Dictionary, condition: float = 1) -> Dictionary:
	if "blockaded" in s.places.get(market.place, {}).get("flags", []): return Result.success(INF)
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules): return rules
	var def := Places.require_place(s, ctx, market.place)
	if not Result.is_ok(def): return def
	var cfg: Dictionary = rules.value.market; var node: Variant = s.places.get(market.place); var owner: Variant = node.get("ownerOverride", def.value.get("owner")) if node != null else def.value.get("owner")
	var faction: Variant = null
	for f in ctx.world.all("faction-ops"):
		if f.faction == owner: faction = f; break
	var rep: float = s.factions.get(faction.id, {}).get("rep", 0) if faction != null else 0
	var price: float = item.get("basePrice", 0) * clampf(condition, 0, 1) * maxf(cfg.minimumMultiplier, 1 - rep * cfg.repDiscount)
	var released: Variant = s.get("models", {}).get(item.model, {}).get("releasedDay") if item.get("model") else null
	if released != null and released > 0:
		var cal: Dictionary = ctx.world.require_def("calendar", s.calendar)
		if not Result.is_ok(cal): return cal
		if s.clock.day - released < cal.value.daysPerMonth: price *= 1.5
	if item.get("imported"): price *= 1 - cfg.minimumMultiplier
	for mod in market.priceMods:
		if node != null and mod.tag in node.flags:
			var scope := {"node": market.place}
			if faction != null: scope["faction"] = faction.id
			var mult := Cond.eval_ops_num(s, ctx, mod.mult, scope)
			if not Result.is_ok(mult): return mult
			price *= float(mult.value)
	return Result.success(maxf(0, price))

static func markets_daily7(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/world/market_daily.gd").run(s, ctx)

static func cmd_trade(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	return load("res://game/ops/world/market_trade.gd").run(s, ctx, cmd)


static func _collation_41(a: Dictionary, b: Dictionary, gates: Dictionary) -> bool:
	if gates[a.id] < gates[b.id]: return true
	if gates[a.id] > gates[b.id]: return false
	return Collation.default_compare(a.id, b.id) < 0
