extends RefCounted
const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Market = preload("res://game/ops/world/market.gd")
const Places = preload("res://game/ops/world/places.gd")

static func run(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var scarcity_started: Dictionary = {}; var supplied: Dictionary = {}
	for node in s.places.values():
		var key: String = "market-scarcity:%s" % node.def
		if "war-supplied" in node.flags and "blockaded" not in node.flags: supplied[node.def] = true
		if "scarcity" in node.flags and not s.flags.has(key):
			var cal: Dictionary = ctx.world.require_def("calendar", s.calendar)
			if not Result.is_ok(cal): return cal
			s.flags[key] = s.clock.day + cal.value.daysPerMonth; scarcity_started[node.def] = true
		if s.flags.has(key) and (s.flags[key] <= s.clock.day or supplied.has(node.def)):
			node["flags"] = node.flags.filter(func(f: String) -> bool: return f != "scarcity"); s.flags.erase(key)
	for market in ctx.world.all("market"):
		var node: Variant = s.places.get(market.place)
		if node != null and "blockaded" in node.flags: continue
		var restock: bool = supplied.has(market.place); var scarce: bool = node != null and "scarcity" in node.flags
		if restock and node != null: node["flags"] = node.flags.filter(func(f: String) -> bool: return not market.priceMods.any(func(m: Dictionary) -> bool: return m.tag == f))
		var old: Variant = s.get("markets", {}).get(market.id)
		if old != null and not restock and (s.clock.phase != "neap" or old.refreshedDay == s.clock.day):
			if scarce and scarcity_started.has(market.place):
				var rules := Places.world_rules(ctx)
				if not Result.is_ok(rules): return rules
				for id in old.stock: old.stock[id] = floor(old.stock[id] * (1 - rules.value.market.minimumMultiplier))
			continue
		var items := Market.listings(s, ctx, market)
		if not Result.is_ok(items): return items
		var stock := Market.default_stock(items.value)
		if s.clock.phase == "neap" and not restock:
			var keys: Array = stock.keys(); keys.sort()
			for id in keys: stock[id] = 0
			var groups: Array = []; var domestic: Dictionary = {}
			for list in market.lists:
				var single: Dictionary = market.duplicate(); single["lists"] = [list]
				var listed := Market.listings(s, ctx, single, false, false)
				if not Result.is_ok(listed): return listed
				var group: Array = listed.value.map(func(l: Dictionary) -> Dictionary: return l.item)
				groups.append(group)
				for item in group: domestic[item.def] = true
			var imports: Array = items.value.filter(func(l: Dictionary) -> bool: return not domestic.has(l.item.def)).map(func(l: Dictionary) -> Dictionary: return l.item)
			if not imports.is_empty(): groups.append(imports)
			for group in groups:
				var pool: Array = group.filter(func(i: Dictionary) -> bool: return i.weight > 0 and i.stockMax > 0)
				for i in pool.size():
					var selected := Rng.pick_weighted(s.rng, pool, func(item: Dictionary) -> float: return item.weight)
					if not Result.is_ok(selected): return selected
					var item: Dictionary = selected.value; var amount := Rng.next_int(s.rng, item.stockMax)
					if not Result.is_ok(amount): return amount
					stock[item.def] = minf(item.stockMax, stock[item.def] + 1 + amount.value)
		if scarce:
			var rules := Places.world_rules(ctx)
			if not Result.is_ok(rules): return rules
			for id in stock: stock[id] = floor(stock[id] * (1 - rules.value.market.minimumMultiplier))
		if not s.has("markets"): s["markets"] = {}
		var state := {"refreshedDay": s.clock.day, "stock": stock}; state.merge(Market.dynamic_state(items.value))
		s.markets[market.id] = state
	for id in supplied: s.places[id]["flags"] = s.places[id].flags.filter(func(f: String) -> bool: return f != "war-supplied")
	return Result.success(null)
