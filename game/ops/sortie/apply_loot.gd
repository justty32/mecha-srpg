extends RefCounted
const Result=preload("res://game/core/result.gd")
const State=preload("res://game/ops/sortie/apply_state.gd")

static func apply(s: Dictionary,ctx: Dictionary,sortie: Dictionary,result: Dictionary,ref: String,collected: Dictionary,deferred: Dictionary,guests: Dictionary) -> Dictionary:
	var credited: Dictionary={}
	for loot: Dictionary in result.loot:
		if loot.has("owner") and loot.owner!="player": continue
		if loot.get("collected",false):
			if loot.get("owner")!="player" or credited.has(loot.fromUnit): continue
			credited[loot.fromUnit]=true
		elif collected.has(loot.fromUnit): continue
		if deferred.has(loot.fromUnit) or guests.has(loot.fromUnit): continue
		var source: Variant=null
		for unit: Dictionary in result.units:
			if unit.id==loot.fromUnit: source=unit.state; break
		var items: Array=[]
		var components: Array=loot.components.duplicate(); components.sort()
		for def: String in components:
			var generated: Dictionary=load("res://game/ops/state/ids.gd").next_id(s,"component")
			if not Result.is_ok(generated): return generated
			var item: Dictionary={"id":generated.value,"def":def,"origin":"loot"}
			if source!=null:
				var parts: Array=source.parts.keys(); parts.sort()
				for part: String in parts:
					if def in source.parts[part].components.values(): item["layerHp"]=State.layer_hp(source.parts[part]); break
			items.append(item)
		State.component_loot(s,sortie,items)
		var keys: Array=loot.materials.keys(); keys.sort()
		for key: String in keys:
			var account: String=key if key.begins_with("stock:") else "stock:"+key
			var amount: Variant=loot.materials[key]
			if not load("res://game/ops/state/ledger.gd").is_account(account) or not account.begins_with("stock:") or not (amount is int or amount is float) or not is_finite(float(amount)) or amount<0: return Result.failure("invalid loot material: "+key)
			var stored: float=minf(amount,maxf(0,s.ship.capacity.cargo-State.cargo_used(s)))
			if stored>0:
				var posted: Dictionary=load("res://game/ops/state/ledger.gd").post(s,ctx,{"account":account,"delta":stored,"reason":"battle-loot:"+result.log.hash,"ref":ref})
				if not Result.is_ok(posted): return posted
			if stored<amount: State.stash(s,sortie,{"components":[],"materials":{account:amount-stored}})
	return Result.success(null)
