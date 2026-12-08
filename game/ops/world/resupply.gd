extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Result = preload("res://game/core/result.gd")
const Move = preload("res://game/ops/world/move.gd")
const Market = preload("res://game/ops/world/market.gd")
const Events = preload("res://game/ops/state/events.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")

static func resupply_daily7(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var docked := Move.is_docked(s, ctx)
	if not Result.is_ok(docked): return docked
	if not docked.value: return Result.success(null)
	var place: Dictionary = load("res://game/ops/war/loc.gd").place_at(s, ctx, s.ship.pos)
	if not Result.is_ok(place): return place
	var markets: Array = ctx.world.all("market").filter(func(item: Dictionary) -> bool: return item.place == place.value); Collation.stable_sort(markets, _collation_45)
	if markets.is_empty(): return Result.success(null)
	var market: Dictionary = markets[0]; var prices: Dictionary = {}
	for list in market.lists:
		if list.kind != "ammo": continue
		for item in list.items:
			var p := Market.market_price(s, ctx, market, item)
			if not Result.is_ok(p): return p
			prices[item.def] = p.value
	var mechs: Array = s.mechs.keys(); mechs.sort()
	for mech_id in mechs:
		var mech: Dictionary = s.mechs[mech_id]
		if mech.owner != "player": continue
		var pools: Array = mech.pools.keys(); pools.sort()
		for pool_id in pools:
			var pool: Dictionary = mech.pools[pool_id]; var price: Variant = prices.get(pool_id)
			if not pool_id.begins_with("ammo") or pool.cur >= pool.max or price == null or not is_finite(float(price)) or price < 0: continue
			var missing: int = maxi(0, int(floor(pool.max - pool.cur))); var cash: float = s.ledger.balances.cash
			if cash < 0: continue
			var rounds: int = missing if price == 0 else mini(missing, int(floor(cash / price)))
			while rounds > 0 and rounds * price > cash: rounds -= 1
			while rounds < missing and (rounds + 1) * price <= cash: rounds += 1
			if rounds == 0: continue
			var cost: float = rounds * price
			var event: Dictionary = ctx.emit.call("Resupplied", {"mech": mech_id, "pool": pool_id, "rounds": rounds, "cost": cost})
			if not Result.is_ok(event): return event
			var posted := Ledger.post(s, ctx, {"account": "cash", "delta": -cost, "reason": "resupply", "ref": Events.event_ref(event.value)})
			if not Result.is_ok(posted): return posted
			pool["cur"] += rounds
	return Result.success(null)


static func _collation_45(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.id, b.id) < 0
