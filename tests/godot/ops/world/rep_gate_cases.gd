extends RefCounted
const Clone = preload("res://game/core/clone_state.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Start = preload("res://game/ops/content/start.gd")
const Market = preload("res://game/ops/world/market.gd")
const Rnd = preload("res://game/ops/war/rnd.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Places = preload("res://game/ops/world/places.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")

# 與來源物件 spread 相同：未覆寫的 require 仍呼叫原 WorldDB。
class WorldView extends RefCounted:
	var base: RefCounted
	var market: Variant = null
	var models: Variant = null
	var action_get: Variant = null
	var action_require: Variant = null
	var faction: Variant = null
	var packs: Array:
		get: return base.packs
	func _init(world: RefCounted) -> void: base = world
	func get_def(kind: String, id: String) -> Variant:
		if market != null and kind == "market" and id == market.id: return market
		if action_get != null and kind == "action" and id == "action/ops-world": return action_get
		return base.get_def(kind, id)
	func require_def(kind: String, id: String) -> Dictionary:
		if action_require != null and kind == "action" and id in [action_require.id, "action/ops-world"]: return {"ok": true, "value": action_require}
		return base.require_def(kind, id)
	func all(kind: String) -> Array:
		if kind == "model" and models != null: return models
		var values: Array = base.all(kind)
		if faction != null: return values.map(func(value: Dictionary) -> Dictionary: return faction if value.id == faction.id else value)
		return values

static func _setup(t: RefCounted, base: Dictionary, loaded: Dictionary) -> Dictionary:
	var copy := Clone.clone_value(base.s)
	t.ok(copy.ok, "rep gate fixture graph clone")
	if not copy.ok: return {}
	var s: Dictionary = copy.value
	var ctx := Start.create_ops_ctx(s, loaded.db, loaded.world)
	var market: Dictionary = loaded.world.get_def("market", "market/war-armory")
	var pos: Dictionary = load("res://game/ops/war/loc.gd").place_loc(s, ctx, market.place)
	t.ok(pos.ok, "rep gate market location")
	if not pos.ok: return {}
	s.ship["pos"] = pos.value; s.ledger.balances["cash"] = 100000
	return {"s": s, "ctx": ctx, "market": market}

static func _listed(t: RefCounted, x: Dictionary, model: String) -> bool:
	var rows := Market.market_listings(x.s, x.ctx, x.market)
	t.ok(rows.ok, "rep gate market listings")
	return rows.ok and rows.value.any(func(row: Dictionary) -> bool: return row.item.get("model") == model)

static func _buy(x: Dictionary, ids: Array, ctx: Dictionary = {}) -> Dictionary:
	return Market.cmd_trade(x.s, x.ctx if ctx.is_empty() else ctx, {"v": "trade", "market": x.market.id, "buy": ids})

static func _fixed(x: Dictionary, models: Array) -> Dictionary:
	var world := WorldView.new(x.ctx.world)
	world.market = x.market.duplicate()
	world.market["lists"] = [{"kind": "frame", "items": [{"def": models[0].frame, "weight": 1, "stockMax": 2, "basePrice": 1000}]}]
	world.models = models
	var ctx: Dictionary = x.ctx.duplicate(); ctx["world"] = world
	return ctx

static func _atomic_purchase(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	var x := _setup(t, base, loaded)
	if x.is_empty(): return false
	var model: Dictionary = x.ctx.world.get_def("model", "model/union-fr7")
	var maker: String = Relations.faction_id(x.s, x.ctx, model.maker)
	x.s.places[x.market.place]["ownerOverride"] = model.maker
	t.ok(_listed(t, x, model.id), "source visible faction frame remains listed")
	if not Market.markets_daily7(x.s, x.ctx).ok: t.ok(false, "rep gate stock initialization"); return false
	var before := Clone.clone_value(x.s)
	if not before.ok: t.ok(false, "rep gate transaction snapshot"); return false
	var stock: Variant = x.s.markets[x.market.id].stock[model.frame]
	t.eq(_buy(x, ["component/oa-arm-mantlet", model.frame]), {"ok": false, "error": "reputation-required"}, "聲望門檻：原規則可見的勢力機拒買原子性，達門檻可買（a、b）")
	t.eq(Compare.first_difference(x.s, before.value), "", "reputation rejection is atomic across whole purchase")
	var gate := Rnd.rep_gate(x.s, x.ctx, model)
	if not gate.ok: t.ok(false, "rep gate threshold"); return false
	x.s.factions[maker]["rep"] = gate.value
	t.eq(_buy(x, [model.frame]), {"ok": true}, "threshold permits faction purchase")
	t.ok(x.s.ledger.balances.cash < before.value.ledger.balances.cash, "purchase debits cash")
	t.eq(x.s.markets[x.market.id].stock[model.frame], stock - 1, "purchase consumes one stock")
	return true

static func _generic_and_visibility(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	var x := _setup(t, base, loaded)
	if x.is_empty(): return false
	for faction: Dictionary in x.s.factions.values(): faction["rep"] = 0
	for id: String in ["bulwark-i", "longspear-v1", "ix-01"]:
		var model: Dictionary = x.ctx.world.get_def("model", "model/" + id)
		t.eq(Rnd.rep_gate(x.s, x.ctx, model), {"ok": true, "value": null}, "通用三系在聲望 0 可買；流出與 maker generic 不設門檻（c） " + id)
		t.eq(_buy(x, [model.frame]), {"ok": true}, "generic purchase " + id)
	var model: Dictionary = x.ctx.world.get_def("model", "model/union-fr7")
	var generic := model.duplicate(); generic["maker"] = "generic"
	t.eq(Rnd.rep_gate(x.s, x.ctx, generic), {"ok": true, "value": null}, "generic maker has no threshold")
	t.ok(Rnd.leak_model(x.s, x.ctx, model.id).ok, "leak model")
	t.eq(Rnd.rep_gate_blocked(x.s, x.ctx, model), {"ok": true, "value": null}, "leaked model has no gate")
	x = _setup(t, base, loaded)
	if x.is_empty(): return false
	model = x.ctx.world.get_def("model", "model/cn-jade-tablet-i")
	var maker: String = Relations.faction_id(x.s, x.ctx, model.maker)
	t.eq(_listed(t, x, model.id), false, "restricted frame initially hidden")
	var gate := Rnd.rep_gate(x.s, x.ctx, model)
	if not gate.ok: t.ok(false, "restricted threshold"); return false
	x.s.factions[maker]["rep"] = gate.value
	t.ok(_listed(t, x, model.id), "restricted 國家機聲望達標才列出；快取列表用同一規則（e）")
	t.ok(Market.markets_daily7(x.s, x.ctx).ok, "restricted market refresh")
	t.ok(_listed(t, x, model.id), "cached stock uses same gate")
	t.eq(_buy(x, [model.frame]), {"ok": true}, "restricted threshold purchase")
	x.s.factions[maker]["rep"] -= 1
	t.eq(_listed(t, x, model.id), false, "lowered reputation hides cached listing")
	return true

static func _fixed_lists(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	var x := _setup(t, base, loaded)
	if x.is_empty(): return false
	var model: Dictionary = x.ctx.world.get_def("model", "model/cn-jade-tablet-i")
	var maker: String = Relations.faction_id(x.s, x.ctx, model.maker)
	var low := model.duplicate(); low["id"] = "base:model/test-low"; low["tier"] = "D"
	var high := model.duplicate(); high["tier"] = "A"
	var ctx := _fixed(x, [high, low])
	t.eq(_buy(x, [model.frame], ctx), {"ok": false, "error": "reputation-required"}, "fixed frame requires reputation")
	var rules := Places.world_rules(x.ctx)
	if not rules.ok: t.ok(false, "fixed frame rules"); return false
	x.s.factions[maker]["rep"] = rules.value.repGate.byTier.D
	t.eq(_buy(x, [model.frame], ctx), {"ok": true}, "固定 frame 清單按最低門檻；任一通用登記即可公開；maker 地盤也擋")
	x.s.factions[maker]["rep"] = 0
	var generic := low.duplicate(); generic["generic"] = true
	ctx = _fixed(x, [high, generic])
	t.eq(_buy(x, [model.frame], ctx), {"ok": true}, "one generic registration opens fixed frame")
	x.s.erase("markets"); x.s.places[x.market.place]["ownerOverride"] = model.maker
	t.ok(_listed(t, x, model.id), "maker territory displays restricted frame")
	t.eq(_buy(x, [model.frame]), {"ok": false, "error": "reputation-required"}, "maker territory still enforces purchase threshold")
	return true

static func _presence(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	var x := _setup(t, base, loaded)
	if x.is_empty(): return false
	var court: Dictionary = loaded.world.get_def("faction-ops", "faction-ops/imperial-court")
	var city: Dictionary = loaded.world.get_def("faction-ops", "faction-ops/quito")
	for pair: Array in [[court.id, "contract/scout-rift-margin"], [city.id, "contract/defend-citywall"]]:
		x.s.pendingContracts.append({"template": loaded.world.get_def("contract", pair[1]).id, "near": "territory", "issuer": pair[0]})
	t.ok(load("res://game/ops/contracts/lifecycle.gd").contracts_daily2(x.s, x.ctx).ok, "presence contracts offered")
	for def: Dictionary in [court, city]:
		var offers: Array = x.s.contracts.values().filter(func(c: Dictionary) -> bool: return c.issuer == def.id)
		t.ok(not offers.is_empty() and offers[0].target.place in def.presence, "presence 發包不佔地，未指定 issuer 時有領地勢力優先 " + def.id)
		t.eq(x.s.factions[def.id].territoryNow, [], "presence does not claim territory")
	x.s["contracts"] = {}
	x.s.pendingContracts.append({"template": loaded.world.get_def("contract", "contract/scout-rift-margin").id, "near": "territory"})
	t.ok(load("res://game/ops/contracts/lifecycle.gd").contracts_daily2(x.s, x.ctx).ok, "unassigned issuer offer")
	t.ok(x.s.contracts.values().all(func(c: Dictionary) -> bool: return not x.s.factions[c.issuer].territoryNow.is_empty()), "unassigned issuer prefers territorial factions")
	x = _setup(t, base, loaded)
	if x.is_empty(): return false
	# 第二份來源 fixture 仍在原開局位置，不能沿用 market setup 的移船。
	var position := Clone.clone_value(base.s.ship.pos)
	if not position.ok: t.ok(false, "presence board location clone"); return false
	x.s.ship["pos"] = position.value; x.s.ledger.balances["cash"] = base.s.ledger.balances.cash
	t.ok(load("res://game/ops/world/actions.gd").actions_daily2(x.s, x.ctx).ok, "presence board daily actions")
	t.ok(load("res://game/ops/contracts/lifecycle.gd").contracts_daily2(x.s, x.ctx).ok, "presence board contracts")
	var representatives: Array = loaded.world.all("faction-ops").filter(func(f: Dictionary) -> bool: return "presence-board" in f.tags)
	t.eq(representatives.size(), 8, "eight presence boards")
	for def: Dictionary in representatives:
		t.ok(x.s.contracts.values().any(func(c: Dictionary) -> bool: return c.issuer == def.id), "presence board represented " + def.id)
		t.eq("war" in def.actionLanes, false, "presence board avoids war lane")
		t.ok(Undefined.is_undefined(x.s.factions[def.id].get("forces", Undefined.value())), "presence board has no military force")
	return true

static func _content_checks(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	var x := _setup(t, base, loaded)
	if x.is_empty(): return false
	var rule: Dictionary = loaded.world.get_def("action", "action/ops-world")
	var faction: Dictionary = loaded.world.get_def("faction-ops", "faction-ops/imperial-court")
	var altered := rule.duplicate(); altered["rules"] = rule.rules.duplicate(); altered.rules["repGate"] = rule.rules.repGate.duplicate()
	altered.rules.repGate["overrides"] = {"model/missing": 0, "model/cn-jade-tablet-i": 101, "model/jp-si04": "10"}
	var world := WorldView.new(loaded.world); world.action_get = altered; world.faction = faction.duplicate(); world.faction["presence"] = ["place/missing"]
	var errors: Array = load("res://game/ops/content/check.gd").check_world(loaded.db, world).errors
	t.ok(errors.any(func(e: String) -> bool: return "overrides" in e and "model/missing" in e), "內容檢查拒絕不存在的 override model、越界值與不存在的 presence")
	t.ok(errors.any(func(e: String) -> bool: return "101" in e or "overrides.model/cn-jade-tablet-i" in e), "override out of range rejected")
	t.ok(errors.any(func(e: String) -> bool: return "overrides.model/jp-si04" in e), "override string rejected")
	t.ok(errors.any(func(e: String) -> bool: return "presence" in e and "place/missing" in e), "missing presence rejected")
	var model: Dictionary = loaded.world.get_def("model", "model/cn-jade-tablet-i")
	var valid := rule.duplicate(); valid["rules"] = rule.rules.duplicate(); valid.rules["repGate"] = rule.rules.repGate.duplicate(); valid.rules.repGate["overrides"] = {model.id: 0}
	world = WorldView.new(loaded.world); world.action_require = valid
	var ctx: Dictionary = x.ctx.duplicate(); ctx["world"] = world
	t.eq(Compare.first_difference(Rnd.rep_gate(x.s, ctx, model), {"ok": true, "value": 0}), "", "valid explicit zero override retained")
	t.eq(load("res://game/ops/content/check.gd").check_world(loaded.db, loaded.world).errors, [], "original full world valid")
	return true

static func run(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	return _atomic_purchase(t, base, loaded) and _generic_and_visibility(t, base, loaded) and _fixed_lists(t, base, loaded) and _presence(t, base, loaded) and _content_checks(t, base, loaded)
