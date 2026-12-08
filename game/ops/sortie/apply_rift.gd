extends RefCounted
const Optional=preload("res://game/ops/sortie/outcome.gd")
const Result=preload("res://game/core/result.gd")
const State=preload("res://game/ops/sortie/apply_state.gd")

static func apply(s: Dictionary,ctx: Dictionary,sortie: Dictionary,result: Dictionary,ordered: Array,guests: Dictionary,contract: Variant,outcome: String,won: bool) -> Dictionary:
	var rift: Variant=s.rifts.get(Optional.nullish(sortie,"rift",Optional.nullish(contract.target,"rift","") if contract!=null else ""))
	if rift==null: return Result.success(null)
	var def: Variant=ctx.world.get_def("rift",rift.family)
	if def==null:
		for candidate: Dictionary in ctx.world.all("rift"):
			if candidate.family==rift.family: def=candidate; break
	var anchor: Variant=ctx.db.get_def("monster",Optional.nullish(rift,"anchor",Optional.nullish(def,"anchor","") if def!=null else ""))
	var species: Variant=null
	if anchor!=null:
		var found: Dictionary=ctx.db.require_def("species",anchor.species)
		if not Result.is_ok(found): return found
		species=found.value
	var killed: Variant=null
	for unit: Dictionary in result.units:
		if State.own_id(ordered,unit.id)!=null or guests.has(unit.id): continue
		if not (unit.status=="dead" and unit.state.owner=="enemy" or unit.status=="captured" and unit.state.owner=="player"): continue
		if unit.id==rift.get("anchor") or anchor!=null and unit.state.frame==anchor.id or species!=null and (unit.state.frame==species.id or unit.state.frame==species.capture.frame): killed=unit; break
	var world: Script=load("res://game/ops/world/index.gd")
	if killed!=null:
		var changed: Dictionary=world.on_battle_rift(s,ctx,rift.id,"anchor-captured" if killed.status=="captured" else "anchor-killed")
		if not Result.is_ok(changed): return changed
	if outcome=="repelled":
		var changed: Dictionary=world.on_battle_rift(s,ctx,rift.id,"repelled")
		if not Result.is_ok(changed): return changed
	if rift.phase=="opening" and won and result.reason=="eliminate":
		var changed: Dictionary=world.on_battle_rift(s,ctx,rift.id,"vanguard-killed")
		if not Result.is_ok(changed): return changed
	var kind: Variant=null
	if contract!=null:
		var found: Dictionary=ctx.world.require_def("contract",contract.template)
		if not Result.is_ok(found): return found
		kind=found.value.kind
	if won and (kind in ["seal","defend"] or sortie.trigger=="defend"):
		var changed: Dictionary=world.on_battle_rift(s,ctx,rift.id,"defended")
		if not Result.is_ok(changed): return changed
		if kind=="seal" and rift.phase=="unanchored":
			var spring: Dictionary=world.next_spring(s,ctx)
			if not Result.is_ok(spring): return spring
			rift["phase"]="sealing"; rift["nextCheck"]=spring.value
			var emitted: Dictionary=ctx.emit.call("RiftPhase",{"rift":rift.id,"phase":rift.phase,"fedCount":rift.fedCount})
			if not Result.is_ok(emitted): return emitted
	elif not won and outcome!="timeout":
		var changed: Dictionary=world.on_battle_rift(s,ctx,rift.id,"lost")
		if not Result.is_ok(changed): return changed
	return Result.success(null)
