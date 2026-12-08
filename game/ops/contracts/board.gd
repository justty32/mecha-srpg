extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")

const Result = preload("res://game/core/result.gd")
const Offer = preload("res://game/ops/contracts/offer.gd")
const Places = preload("res://game/ops/world/places.gd")
const Move = preload("res://game/ops/world/move.gd")
const Cond = preload("res://game/ops/content/cond.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func contracts_daily2(s: Dictionary, ctx: Dictionary) -> Dictionary:
	for c: Dictionary in s.contracts.values():
		if c.status == "offered" and s.places.get(c.target.place, {}).get("flags", []).has("blight-lost"):
			c["status"] = "expired"; c["settled"] = true
			var emitted: Dictionary = ctx.emit.call("ContractExpired", {"contract": c.id, "place": c.target.place})
			if not Result.is_ok(emitted): return emitted
	for c: Dictionary in s.contracts.values():
		if not c.has("operation") or c.status != "offered" or c.offeredDay != s.clock.day or not c.has("merc"): continue
		var issuer: Dictionary = ctx.world.require_def("faction-ops", c.issuer)
		if not Result.is_ok(issuer): return issuer
		for id: String in issuer.value.contractKinds:
			var t: Variant = ctx.world.get_def("contract", id)
			if t == null or t.kind != "join" or not t.has("join") or not Offer.eligible(s, ctx, t, c.issuer): continue
			c["template"] = t.id
			var copied: Dictionary = Clone.clone_value(t.join)
			if not Result.is_ok(copied): return copied
			var terms: Dictionary = copied.value.duplicate()
			terms["supply"] = c.merc.terms.supply; terms["share"] = c.merc.terms.share; c.merc["terms"] = terms
			var total: Dictionary = Cond.eval_ops_num(s, ctx, t.pay.base, {"faction": c.issuer, "node": c.target.place})
			if not Result.is_ok(total): return total
			c.terms["total"] = total.value
			break
	var requests: Array = s.pendingContracts.duplicate()
	s.pendingContracts.clear()
	for request: Dictionary in requests:
		var template: Variant = ctx.world.get_def("contract", request.template)
		if template == null: continue
		var issuers: Array = [request.issuer] if request.has("issuer") else s.factions.keys()
		if not request.has("issuer"):
			Collation.stable_sort(issuers, _collation_7.bind(s))
		for issuer: String in issuers:
			if not Offer.eligible(s, ctx, template, issuer): continue
			var explicit_node: Variant = request.get("place")
			if explicit_node == null and request.get("near", "") != "" and request.near != "territory":
				var def: Variant = Places.place_def(s, ctx, request.near)
				if def != null: explicit_node = def.id
			var targets: Array = []
			if request.has("rift"):
				if s.rifts.has(request.rift): targets.append(s.rifts[request.rift])
			else:
				var ids: Array = s.rifts.keys(); ids.sort()
				for id: String in ids:
					var r: Dictionary = s.rifts[id]
					if ["closed", "sealed", "receding"].has(r.phase) or not template.gradeRange.has(r.width) or (explicit_node != null and r.site != explicit_node): continue
					if request.get("near") == "territory":
						var close: Dictionary = Offer.nearby(s, ctx, issuer, r.site)
						if not Result.is_ok(close): return close
						if not close.value: continue
					targets.append(r)
			var needs_rift: bool = ["clear", "seal", "reclaim"].has(template.kind)
			var rift: Variant = targets[0] if (request.has("rift") or needs_rift) and not targets.is_empty() else null
			var node: Variant = rift.site if rift != null else explicit_node
			if node == null and not needs_rift:
				var homes: Dictionary = Offer.issuer_places(s, ctx, issuer)
				if not Result.is_ok(homes): return homes
				var choices: Array = []
				for id: String in homes.value:
					if s.places.get(id, {}).get("flags", []).has("blight-lost"): continue
					var path: Dictionary = Move.shortest_path(s, ctx, s.ship.pos, id)
					if not Result.is_ok(path): return path
					if path.value != null: choices.append(id)
				choices.sort()
				if not choices.is_empty(): node = choices[0]
			if node == null or (rift == null and needs_rift) or template.kind == "join": continue
			var duplicate: bool = false
			var ids: Array = s.contracts.keys(); ids.sort()
			for id: String in ids:
				var c: Dictionary = s.contracts[id]
				if c.template == template.id and c.issuer == issuer and c.target.place == node and ["offered", "active", "stage"].has(c.status): duplicate = true; break
			if duplicate: continue
			var target: Dictionary = {"place": node}
			if rift != null: target["rift"] = rift.id
			var offered: Dictionary = Offer.offer_contract(s, ctx, template.id, issuer, target)
			if not Result.is_ok(offered): return offered
			if offered.value != null: break
	return Result.success(null)


static func _collation_7(a: String, b: String, s: Dictionary) -> bool:
	var a_empty: bool = s.factions[a].territoryNow.is_empty()
	var b_empty: bool = s.factions[b].territoryNow.is_empty()
	return Collation.default_compare(a, b) < 0 if a_empty == b_empty else not a_empty
