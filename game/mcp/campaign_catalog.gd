extends RefCounted
const View = preload("res://game/mcp/campaign_view.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Move = preload("res://game/ops/world/move.gd")
const Market = preload("res://game/ops/world/market.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Start = preload("res://game/ops/content/start.gd")
const Actors = preload("res://game/ops/world/actors.gd")

static func build(context: Dictionary, s: Dictionary) -> Dictionary:
	var ctx := {"db": context.db, "world": context.world}
	var catalog := {"market": [], "recruits": [], "research": []}
	var blocked: Variant = "要先 choose" if s.get("pendingEncounter") != null or not s.pendingChoices.is_empty() else "先處理待出戰" if s.get("pendingBattle") != null else null
	var docked := Move.is_docked(s, ctx)
	if not docked.ok: return docked
	var here := Loc.place_at(s, ctx, s.ship.pos)
	if not here.ok: return here
	if docked.value:
		for market: Dictionary in context.world.all("market"):
			if market.place != here.value: continue
			for list: Dictionary in market.lists:
				for item: Dictionary in list.items:
					var priced := Market.market_price(s, ctx, market, item)
					if not priced.ok: return priced
					var title := View.name(context, s, item.def)
					var stock: Variant = s.get("markets", {}).get(market.id, {}).get("stock", {}).get(item.def, item.stockMax)
					var supported: bool = item.has("basePrice") and (list.kind in ["component", "frame"] or item.def.begins_with("stock:"))
					var row := {"id": item.def, "name": title, "market": market.id, "mode": "buy", "price": priced.value, "stock": stock, "label": "買 %s（%s）%.2f 幣，庫存 %s" % [title, item.def, priced.value, stock], "cmd": {"v": "trade", "market": market.id, "buy": [item.def]}}
					if not supported or blocked != null or stock < 1: row["disabled"] = blocked if blocked != null else "ops 尚不支援此品項交易" if not supported else "缺貨"
					catalog.market.append(row)
					if not market.get("buysBack", false): continue
					var ids: Array = []
					if list.kind == "component":
						for component: Dictionary in s.inventory.components:
							if component.def == item.def: ids.append(component.id)
					elif list.kind == "frame":
						for id: String in s.inventory.mechs:
							if s.mechs.get(id, {}).get("frame") == item.def: ids.append(id)
					elif s.ledger.balances.get(item.def, 0) >= 1: ids.append(item.def)
					for id: String in ids:
						var command := {"v": "trade", "market": market.id, "sell": [id]}
						var copied := Clone.clone_value(s)
						if not copied.ok: return copied
						var quote_ctx: Dictionary = Start.create_ops_ctx(copied.value, context.db, context.world)
						var quoted := Market.cmd_trade(copied.value, quote_ctx, command)
						if quoted.ok:
							var price: float = copied.value.ledger.balances.cash - s.ledger.balances.cash
							catalog.market.append({"id": id, "name": title, "market": market.id, "mode": "sell", "price": price, "cmd": command, "label": "賣 %s（%s）%.2f 幣" % [title, id, price]})
						Actors.forget_state_cache(copied.value, context.world)
	if not s.ship.get("path"):
		for candidate: Dictionary in s.get("crew", {}).get("candidates", {}).values():
			if candidate.place != here.value: continue
			var def: Variant = context.db.get_def("person", candidate.person.def)
			var title: String = def.name if def != null else candidate.id
			var row := {"id": candidate.id, "name": title, "role": "pilot", "wage": candidate.wage, "fee": candidate.fee, "label": "招募 %s（%s）｜職能 駕駛（pilot）｜薪資 %.2f，聘金 %.2f" % [title, candidate.id, candidate.wage, candidate.fee], "cmd": {"v": "hire", "candidate": candidate.id}}
			if blocked != null: row["disabled"] = blocked
			elif s.roster.persons.size() >= s.ship.capacity.berths: row["disabled"] = "沒有床位"
			catalog.recruits.append(row)
	for research: Dictionary in context.world.all("research"):
		if s.research.get(research.id, {}).get("done", false): continue
		var cost: Dictionary = research.cost.duplicate()
		cost["consumes"] = research.get("consumes", {})
		var row := {"id": research.id, "name": research.name, "requires": research.requires.duplicate(), "cost": cost, "label": "研究 %s（%s）｜%.2f 幣／%s工時" % [research.name, research.id, research.cost.coin, research.cost.techHours], "cmd": {"v": "queue", "job": {"kind": "research", "target": research.id}}}
		if blocked != null: row["disabled"] = blocked
		elif not preload("res://game/ops/crew/research.gd").research_ready(s, ctx, research): row["disabled"] = "前置研究／解鎖未完成"
		elif s.jobs.any(func(j: Dictionary) -> bool: return j.kind == "research" and j.target == research.id): row["disabled"] = "已排入工單"
		catalog.research.append(row)
	return {"ok": true, "value": catalog}
