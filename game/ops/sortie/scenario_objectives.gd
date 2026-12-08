extends RefCounted
const Clone=preload("res://game/core/clone_state.gd")
const Result=preload("res://game/core/result.gd")
const Map=preload("res://game/ops/sortie/scenario_map.gd")

static func _matches(ctx: Dictionary,spawn: Dictionary,target: Variant,tags: Array) -> Dictionary:
	if target:
		var monster: Variant=ctx.db.get_def("monster",target)
		var frame: Variant=ctx.db.get_def("frame",target)
		if not (spawn.get("monster") and monster!=null and spawn.monster==monster.id or spawn.get("mech") and frame!=null and spawn.mech==frame.id): return Result.success(false)
	if spawn.get("monster"):
		var monster: Dictionary=ctx.db.require_def("monster",spawn.monster)
		if not Result.is_ok(monster): return monster
		var species: Dictionary=ctx.db.require_def("species",monster.value.species)
		if not Result.is_ok(species): return species
		for tag: String in tags:
			if not (monster.value.grade=="A" and monster.value.get("epithet") if tag=="epithet" else tag in monster.value.tags or tag in species.value.tags): return Result.success(false)
		return Result.success(true)
	if not spawn.get("mech"): return Result.success(false)
	var frame: Dictionary=ctx.db.require_def("frame",spawn.mech)
	if not Result.is_ok(frame): return frame
	return Result.success(tags.all(func(tag: String) -> bool: return tag in frame.value.tags))

static func build(s: Dictionary,ctx: Dictionary,sortie: Dictionary,map: Dictionary,player: Array,enemy: Array,persons: Dictionary,snapshot: Dictionary,family: Variant,template: Variant,contract: Variant) -> Dictionary:
	var opening: bool=snapshot.get("phase")=="opening"
	var source: Array=[{"kind":"eliminate","params":{}}]
	if not opening and template!=null:
		if template.has("stages") and contract.stageIdx<template.stages.size(): source=template.stages[contract.stageIdx].get("objectives",template.get("objectives",source))
		else: source=template.get("objectives",source)
	var objectives: Array=[]
	for original: Dictionary in source:
		var cloned_params: Dictionary=Clone.clone_value(original.params)
		if not cloned_params.ok: return cloned_params
		var params: Dictionary=cloned_params.value
		if original.kind=="hold" and not params.has("zone"):
			var zone:=Map.reachable_hold_zone(ctx,map,player)
			if not Result.is_ok(zone): return zone
			params["zone"]=zone.value
		objectives.append({"kind":original.kind,"params":params,"for":"player","onComplete":"continue" if original.get("optional",false) else "win"})
	var ids: Dictionary={}
	for objective: Dictionary in objectives:
		if not opening and template!=null and template.kind=="clear" and objective.kind=="eliminate" and family!=null and family.get("anchor") and enemy.any(func(u: Dictionary) -> bool: return u.get("monster")==family.anchor): objective["kind"]="killTarget"; objective["params"]={"target":family.anchor}
		if objective.kind=="escort":
			var frame: Variant=null
			for candidate: Dictionary in ctx.db.all("frame"):
				if not candidate.innateAbilities.is_empty() or not candidate.get("defaultLoadout",{}).is_empty(): continue
				var body: Dictionary=ctx.db.require_def("bodyplan",candidate.bodyPlan)
				if not Result.is_ok(body): return body
				if body.value.parts.any(func(p: Dictionary) -> bool: return p.get("seats",[]).any(func(seat: Dictionary) -> bool: return "pilot" in seat.accepts)): frame=candidate; break
			var def: Variant=null
			for person: Dictionary in ctx.db.all("person"):
				if person.kind!="soul": def=person; break
			if frame==null or def==null: objective["kind"]="survive"; objective["params"]={"rounds":ctx.db.rules.constants.opsBattleMaxRounds}; continue
			var unit: String="player-%s"%player.size()
			ids[unit]="%s/escort-%s"%[sortie.id,player.size()]
			var id: String="escort-%s-%s"%[sortie.id,player.size()]
			while persons.has(id) or s.roster.persons.has(id): id+="-escort"
			var person: Dictionary=load("res://game/ops/content/instantiate.gd").instantiate_person(ctx.db,id,def.id)
			if not Result.is_ok(person): return person
			person.value["seat"]={"mech":unit,"role":"pilot"}; persons[id]=person.value
			player.append({"mech":frame.id,"at":"zone","components":{},"persons":[{"id":id,"seat":"pilot"}]})
			objective.params["target"]=unit; objective.params["unit"]=unit
		elif objective.kind=="killTarget":
			var tags: Array=objective.params.get("tags",[]).filter(func(t: Variant) -> bool: return t is String) if objective.params.get("tags") is Array else []
			var target: Variant=objective.params.get("target") if objective.params.get("target") is String else null
			var index: int=-1
			for i in enemy.size():
				var matches:=_matches(ctx,enemy[i],target,tags)
				if not Result.is_ok(matches): return matches
				if target=="enemy-%s"%i or matches.value: index=i; break
			if index<0:
				var pool: Array=[]
				for monster: Dictionary in ctx.db.all("monster"):
					var matches:=_matches(ctx,{"monster":monster.id,"at":"zone"},target,tags)
					if not Result.is_ok(matches): return matches
					if matches.value: pool.append(monster)
				var selected: Variant=pool[0] if not pool.is_empty() else null
				for monster: Dictionary in pool:
					var species: Dictionary=ctx.db.require_def("species",monster.species)
					if not Result.is_ok(species): return species
					if species.value.family==snapshot.family: selected=monster; break
				if selected==null: return Result.failure("missing killTarget monster: "+",".join(tags))
				index=enemy.size(); enemy.append({"monster":selected.id,"at":"zone"})
			objective.params["target"]="enemy-%s"%index; objective.params["unit"]="enemy-%s"%index
	objectives.append({"kind":"eliminate","params":{},"for":"enemy","onComplete":"win"})
	return Result.success({"objectives":objectives,"forceIds":ids})
