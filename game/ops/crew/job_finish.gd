extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Shared = preload("res://game/ops/crew/shared.gd")
const Research = preload("res://game/ops/crew/research.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func finish_job(s: Dictionary, ctx: Dictionary, job: Dictionary) -> Dictionary:
	if job.kind == "restrain": s.restraint.beasts[job.target]["wear"] = 0
	elif job.kind == "mount":
		var carcass: Variant = null
		for c: Dictionary in s.restraint.carcasses:
			if c.id == job.target: carcass = c; break
		var identity: Dictionary = Ids.next_id(s, "mech")
		if not Result.is_ok(identity): return identity
		var created: Dictionary = load("res://game/ops/content/instantiate.gd").instantiate_mech(ctx.db, identity.value, "frame/corpse-" + carcass.species.split("/")[-1])
		if not Result.is_ok(created): return created
		var mech: Dictionary = created.value
		for id: String in carcass.parts:
			if mech.parts.has(id):
				var copied: Dictionary = Clone.clone_value(carcass.parts[id].layers)
				if not Result.is_ok(copied): return copied
				mech.parts[id]["layers"] = copied.value
		mech["controlMode"] = "pilot"; s.mechs[mech.id] = mech; s.inventory.mechs.append(mech.id)
		s.restraint.slots[carcass.slot] = mech.id
		s.restraint.beasts[mech.id] = {"mech": mech.id, "kind": "corpse", "wear": 0, "vitality": 0, "bond": {}}
		s.flags["embalmMonth:" + mech.id] = s.clock.month + 1
		if s.roster.names.has(carcass.id): s.roster.names[mech.id] = s.roster.names[carcass.id].filter(func(n: Dictionary) -> bool: return n.kind != "epithet"); s.roster.names.erase(carcass.id)
		s.restraint["carcasses"] = s.restraint.carcasses.filter(func(c: Dictionary) -> bool: return c.id != carcass.id)
		var emitted: Dictionary = ctx.emit.call("Mounted", {"carcass": carcass.id, "mech": mech.id})
		if not Result.is_ok(emitted): return emitted
	elif job.kind == "embalm": s.flags["embalmMonth:" + job.target] = s.clock.month + 1
	elif job.kind == "prune":
		var room: Dictionary = s.restraint.myceliumRoom
		room["lastPrune"] = s.clock.day; room["layers"] = 0; room["growth"] = 0
	elif job.kind == "research":
		var finished: Dictionary = Research.finish_research(s, ctx, job.target, job.doneHours)
		if not Result.is_ok(finished): return finished
	elif ["repair", "rebuild"].has(job.kind):
		var part: Variant = s.mechs.get(job.target, {}).get("parts", {}).get(job.get("part"))
		var template: Dictionary = load("res://game/ops/crew/workqueue.gd").part_template(s, ctx, job.target, job.get("part"))
		if not Result.is_ok(template): return template
		var layer: Variant = part.layers[int(job.layer)] if part != null and job.layer < part.layers.size() else null
		if part != null and template.value != null and layer != null:
			layer["hp"] = layer.get("maxHp", template.value.layers[int(job.layer)].hp); layer["broken"] = false
			part["broken"] = false
			for i: int in range(template.value.layers.size()):
				if template.value.layers[i].get("structural", false) and part.layers[i].hp <= 0: part["broken"] = true; break
	elif job.kind == "incubate":
		var def: Dictionary = ctx.world.require_def("job", job.recipe)
		if not Result.is_ok(def): return def
		var identity: Dictionary = Ids.next_id(s, "person")
		if not Result.is_ok(identity): return identity
		var id: String = identity.value
		var created: Dictionary = load("res://game/ops/content/instantiate.gd").instantiate_person(ctx.db, id, def.value.person)
		if not Result.is_ok(created): return created
		var p: Dictionary = created.value
		s.roster.persons[id] = p; s.roster.employment[id] = Shared.employment(s, 0, "crew")
		var person: Dictionary = ctx.db.require_def("person", p.def)
		if not Result.is_ok(person): return person
		if person.value.growth.has("tree"):
			var tree: Dictionary = ctx.db.require_def("soultree", person.value.growth.tree)
			if not Result.is_ok(tree): return tree
			for node: Dictionary in tree.value.nodes:
				if not node.requires.is_empty(): continue
				p.will.soulTree.nodes.append(node.id)
				if not s.roster.mastery.has(id): s.roster.mastery[id] = {}
				s.roster.mastery[id][node.id] = 0
				var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effect(s, ctx, {"applyEffect": {"target": "person", "id": id, "effect": node.perk}})
				if not Result.is_ok(applied): return applied
		p["contribs"] = []; s.roster.trust[id] = {}
		if s.ship.rooms.has("galley"): s.ship.rooms.galley.persons.append(id)
	else:
		if job.kind == "graft" and Rng.chance(s.rng, job.get("rejectChance", 0)):
			var emitted: Dictionary = ctx.emit.call("GraftRejected", {"job": job.id, "mech": job.target})
			return Result.success(null) if Result.is_ok(emitted) else emitted
		var component: Variant = null
		for c: Dictionary in s.inventory.components:
			if c.id == job.get("component"): component = c; break
		var part: Variant = s.mechs.get(job.target, {}).get("parts", {}).get(job.get("part"))
		if component != null and part != null and job.get("slot", "") != "":
			if job.kind == "mod" and job.get("result", "") != "": component["def"] = job.result
			part.components[job.slot] = component.id
	var emitted: Dictionary = ctx.emit.call("JobDone", {"job": job.id, "target": job.target})
	return Result.success(null) if Result.is_ok(emitted) else emitted
