extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Result = preload("res://game/core/result.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Instantiate = preload("res://game/ops/content/instantiate.gd")

static func run(s: Dictionary, ctx: Dictionary, trades: Array) -> Dictionary:
	for t in trades:
		var cash := Ledger.post(s, ctx, {"account": "cash", "delta": -t.price if t.buy else t.price, "counter": t.account, "reason": "trade"})
		if not Result.is_ok(cash): return cash
		var stock := Ledger.post(s, ctx, {"account": t.account, "delta": 0 if t.physical else 1 if t.buy else -1, "counter": "cash", "reason": "trade"})
		if not Result.is_ok(stock): return stock
		if t.physical and t.buy:
			var id := Ids.next_id(s, "mech" if t.listing.kind == "frame" else "component")
			if not Result.is_ok(id): return id
			if t.listing.kind == "component": s.inventory.components.append({"id": id.value, "def": t.listing.item.def, "origin": "bought"})
			else:
				var mech := Instantiate.instantiate_mech(ctx.db, id.value, t.listing.item.def)
				if not Result.is_ok(mech): return mech
				s.mechs[id.value] = mech.value; s.inventory.mechs.append(id.value)
				var empty: int = s.hangar.bays.find(null)
				if empty < 0: s.hangar.bays.append(id.value)
				else: s.hangar.bays[empty] = id.value
		elif t.physical:
			var frame: Variant = s.mechs.get(t.id, {}).get("frame")
			if frame != null:
				var models: Array = ctx.world.all("model").filter(func(m: Dictionary) -> bool: return m.frame == frame and m.exportPolicy != "open")
				Collation.stable_sort(models, _collation_43.bind(s))
				if not models.is_empty() and not load("res://game/ops/war/rnd.gd").is_model_generic(s, models[0]):
					var leaked: Dictionary = load("res://game/ops/war/rnd.gd").leak_model(s, ctx, models[0].id, "player")
					if not Result.is_ok(leaked): return leaked
			s.inventory["components"] = s.inventory.components.filter(func(c: Dictionary) -> bool: return c.id != t.id); s.inventory["mechs"] = s.inventory.mechs.filter(func(id: String) -> bool: return id != t.id); s.mechs.erase(t.id)
			s.hangar["bays"] = s.hangar.bays.map(func(id: Variant) -> Variant: return null if id == t.id else id); s.hangar["dormant"] = s.hangar.dormant.filter(func(id: String) -> bool: return id != t.id)
			var rooms: Array = s.ship.rooms.keys(); rooms.sort()
			for room in rooms: s.ship.rooms[room]["items"] = s.ship.rooms[room].items.filter(func(id: String) -> bool: return id != t.id)
		if t.account == "stock:fuel": s.ship.fuel["cur"] = minf(s.ship.fuel.max, s.ledger.balances.get("stock:fuel", 0))
	return Result.success(null)


static func _collation_43(a: Dictionary, b: Dictionary, s: Dictionary) -> bool:
	var da: float = s.get("models", {}).get(a.id, {}).get("releasedDay", -1); var db: float = s.get("models", {}).get(b.id, {}).get("releasedDay", -1)
	if da > db: return true
	if da < db: return false
	if a.mark > b.mark: return true
	if a.mark < b.mark: return false
	return Collation.default_compare(a.id, b.id) < 0
