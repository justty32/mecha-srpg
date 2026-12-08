extends RefCounted
const Result = preload("res://game/core/result.gd")
const Market = preload("res://game/ops/world/market.gd")
const Move = preload("res://game/ops/world/move.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")

static func run(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var market: Variant = ctx.world.get_def("market", cmd.market)
	if market == null: return {"ok": false, "error": "unknown-market"}
	var flags: Array = s.places.get(market.place, {}).get("flags", [])
	if "recovering" in flags or "blight-lost" in flags: return {"ok": false, "error": "recovering"}
	if not cmd.get("buy", []).is_empty() and s.get("debtState", {}).get("arrears", 0) >= 3:
		var faction: Dictionary = ctx.world.require_def("faction-ops", "faction-ops/selene-whitegloves")
		if not Result.is_ok(faction): return faction
		if market.place in faction.value.territory: return {"ok": false, "error": "selene-embargo"}
	if "blockaded" in flags: return {"ok": false, "error": "blockaded"}
	var docked := Move.is_docked(s, ctx, market.place)
	if not Result.is_ok(docked): return docked
	if not docked.value: return {"ok": false, "error": "not-docked"}
	if s.get("pendingBattle") or not s.pendingChoices.is_empty(): return {"ok": false, "error": "pending-encounter"}
	if not cmd.get("sell", []).is_empty() and not market.buysBack: return {"ok": false, "error": "no-buyback"}
	var items := Market.market_listings(s, ctx, market)
	if not Result.is_ok(items): return items
	var resale := Market.listings(s, ctx, market, true)
	if not Result.is_ok(resale): return resale
	var stock: Dictionary = s.get("markets", {}).get(market.id, {}).get("stock", Market.default_stock(items.value)).duplicate()
	var balances: Dictionary = s.ledger.balances.duplicate(); var sold: Dictionary = {}; var trades: Array = []
	for buy in [false, true]:
		for id in cmd.get("buy" if buy else "sell", []):
			var component: Variant = null; var mech: Variant = s.mechs.get(id) if not buy else null
			if not buy:
				for c in s.inventory.components:
					if c.id == id: component = c; break
			var ref: String = component.def if component != null else mech.frame if mech != null else id; var listing: Variant = null
			var cd: Variant = ctx.db.get_def("component", ref); var fd: Variant = ctx.db.get_def("frame", ref)
			for i in items.value if buy else resale.value:
				if i.item.def == ref or cd != null and cd.id == i.item.def or fd != null and fd.id == i.item.def: listing = i; break
			if listing == null or not listing.item.has("basePrice"): return {"ok": false, "error": "unknown-item"}
			if buy and listing.kind == "frame":
				var rep := Market.market_reputation(s, ctx, listing.item)
				if not Result.is_ok(rep): return rep
				if rep.value != null and rep.value.blocked: return {"ok": false, "error": "reputation-required"}
			var physical: bool = listing.kind in ["component", "frame"]
			if not physical and (not Ledger.is_account(listing.item.def) or not listing.item.def.begins_with("stock:")): return {"ok": false, "error": "unsupported-item"}
			if physical and not buy:
				if component == null and mech == null or sold.has(id) or component != null and component.get("boundTo") or mech != null and (id not in s.inventory.mechs or mech.seats.values().any(func(v: Variant) -> bool: return bool(v)) or s.jobs.any(func(j: Dictionary) -> bool: return j.target == id) or id in s.restraint.slots): return {"ok": false, "error": "item-unavailable"}
				sold[id] = true
			var account: String = "stock:inventory" if physical else listing.item.def
			var condition: Dictionary = Result.success(1) if buy else load("res://game/ops/world/market_condition.gd").physical_condition(s, ctx, id)
			if not Result.is_ok(condition): return condition
			var price := Market.market_price(s, ctx, market, listing.item, condition.value)
			if not Result.is_ok(price): return price
			if not is_finite(float(price.value)): return {"ok": false, "error": "invalid-price"}
			if buy:
				if stock.get(listing.item.def, 0) < 1: return {"ok": false, "error": "out-of-stock"}
				stock[listing.item.def] -= 1
			elif not physical and balances.get(account, 0) < 1: return {"ok": false, "error": "insufficient-stock"}
			balances["cash"] += -price.value if buy else price.value
			if not physical: balances[account] = balances.get(account, 0) + (1 if buy else -1)
			trades.append({"buy": buy, "id": id, "listing": listing, "price": price.value, "account": account, "physical": physical})
	if balances.cash < 0 and trades.any(func(t: Dictionary) -> bool: return t.buy): return {"ok": false, "error": "insufficient-cash"}
	var applied: Dictionary = load("res://game/ops/world/market_apply.gd").run(s, ctx, trades)
	if not Result.is_ok(applied): return applied
	if not s.has("markets"): s["markets"] = {}
	var old: Dictionary = s.markets.get(market.id, {}); var state := {"refreshedDay": old.get("refreshedDay", s.clock.day), "stock": stock}; state.merge(Market.dynamic_state(items.value)); s.markets[market.id] = state
	return {"ok": true}
