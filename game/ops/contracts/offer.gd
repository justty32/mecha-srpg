extends RefCounted

const Result = preload("res://game/core/result.gd")
const Places = preload("res://game/ops/world/places.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Move = preload("res://game/ops/world/move.gd")
const Blight = preload("res://game/ops/world/blight.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Cond = preload("res://game/ops/content/cond.gd")

static func eligible(s: Dictionary, ctx: Dictionary, template: Dictionary, issuer: String) -> bool:
	var faction: Variant = s.factions.get(issuer)
	var def: Variant = ctx.world.get_def("faction-ops", issuer)
	return faction != null and faction.alive and def != null and template.issuerKinds.has(faction.scaleNow) and faction.rep >= template.requiresRep and def.contractKinds.has(template.id)

static func offer_contract(s: Dictionary, ctx: Dictionary, template_id: String, issuer_id: String, target: Dictionary) -> Dictionary:
	var template: Variant = ctx.world.get_def("contract", template_id)
	var issuer: Variant = ctx.world.get_def("faction-ops", issuer_id)
	var rift: Variant = s.rifts.get(target.get("rift", ""))
	var node: Variant = Places.place_def(s, ctx, rift.site if rift != null else target.place)
	if template == null or issuer == null or node == null or not eligible(s, ctx, template, issuer.id): return Result.success(null)
	if rift == null and ["clear", "seal", "reclaim"].has(template.kind): return Result.success(null)
	if target.has("rift") and (rift == null or not template.gradeRange.has(rift.width) or ["closed", "sealed", "receding"].has(rift.phase)): return Result.success(null)
	var family: Variant = null
	if rift != null:
		family = ctx.world.get_def("rift", rift.family)
		if family == null:
			for d: Dictionary in ctx.world.all("rift"):
				if d.family == rift.family: family = d; break
	var scope: Dictionary = {"faction": issuer.id, "node": node.id}
	if rift != null: scope["rift"] = rift.id
	var total: Dictionary = Cond.eval_ops_num(s, ctx, template.pay.base, scope)
	if not Result.is_ok(total): return total
	var per_head: Dictionary = Cond.eval_ops_num(s, ctx, template.pay.perHead, scope) if template.pay.has("perHead") else Result.success(0)
	if not Result.is_ok(per_head): return per_head
	var days: Dictionary = Cond.eval_ops_num(s, ctx, template.deadlineDays, scope)
	if not Result.is_ok(days): return days
	var deadline: float = s.clock.day + ceil(days.value)
	if not is_finite(total.value) or not is_finite(per_head.value) or not is_finite(deadline) or total.value < 0 or per_head.value < 0 or deadline < s.clock.day: return Result.success(null)
	var identity: Dictionary = Ids.next_id(s, "contract")
	if not Result.is_ok(identity): return identity
	var id: String = identity.value
	var contract: Dictionary = {"id": id, "template": template.id, "issuer": issuer.id, "target": {"place": node.id}, "status": "offered", "terms": {"total": total.value, "advance": 0, "perHead": per_head.value}, "paidAdvance": false, "heads": {}, "offeredDay": s.clock.day, "deadlineDay": deadline, "stageIdx": 0, "annoyance": 0}
	if rift != null:
		var patch: Dictionary = Blight.blight_at(s, ctx, rift.at)
		if not Result.is_ok(patch): return patch
		contract.target["rift"] = rift.id
		contract.target["snapshot"] = {"family": family.family if family != null else rift.family, "width": rift.width, "depth": patch.value.depth if patch.value != null else "shallow", "anchorAge": rift.anchorAge, "monsters": family.get("monsters", []).duplicate() if family != null else [], "phase": rift.phase}
	s.contracts[id] = contract
	var emitted: Dictionary = ctx.emit.call("ContractOffered", {"contract": id, "issuer": issuer.id, "node": node.id})
	if not Result.is_ok(emitted): return emitted
	return Result.success(contract)

static func issuer_places(s: Dictionary, ctx: Dictionary, issuer: String) -> Dictionary:
	var found: Dictionary = ctx.world.require_def("faction-ops", issuer)
	if not Result.is_ok(found): return found
	var places: Array = s.factions[issuer].territoryNow.duplicate()
	for id: String in found.value.get("presence", []):
		if not places.has(id): places.append(id)
	return Result.success(places)

static func nearby(s: Dictionary, ctx: Dictionary, issuer: String, node: String) -> Dictionary:
	var territory: Dictionary = issuer_places(s, ctx, issuer)
	if not Result.is_ok(territory): return territory
	var target: Dictionary = Places.require_place(s, ctx, node)
	if not Result.is_ok(target): return target
	if territory.value.has(node): return Result.success(true)
	var cfg: Dictionary = Places.world_rules(ctx)
	if not Result.is_ok(cfg): return cfg
	var target_cells: Dictionary = Grid.footprint_of(target.value)
	if not Result.is_ok(target_cells): return target_cells
	for id: String in territory.value:
		var home: Variant = Places.place_def(s, ctx, id)
		if home == null or home.map != target.value.map: continue
		var cells: Dictionary = Grid.footprint_of(home)
		if not Result.is_ok(cells): return cells
		for a: Dictionary in cells.value:
			for b: Dictionary in target_cells.value:
				if Grid.chebyshev(a, b) <= cfg.value.grid.nearbyRadius: return Result.success(true)
	return Result.success(false)
