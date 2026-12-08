extends RefCounted
const Result = preload("res://game/core/result.gd")

static func estimate(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var forces: Array = ctx.world.all("forces"); var gp: Dictionary = forces[0].gp if not forces.is_empty() else {}
	var crew: Array = s.roster.persons.keys(); crew.sort()
	crew = crew.filter(func(id: String) -> bool: return not s.roster.dead.any(func(d: Dictionary) -> bool: return d.person == id) and s.roster.persons[id].pools.get("hp", {}).get("cur") != 0)
	var assigned: Dictionary = {}; var ids: Array = []
	for id in s.hangar.bays:
		if id and id not in ids: ids.append(id)
	ids.sort()
	var total := 0.0
	for id in ids:
		var mech: Variant = s.mechs.get(id)
		if mech == null or id in s.hangar.dormant or s.jobs.any(func(j: Dictionary) -> bool: return j.target == id and (j.paid or j.doneHours > 0) and j.doneHours < j.needHours): continue
		var f: Dictionary = ctx.db.require_def("frame", mech.frame)
		if not Result.is_ok(f): return f
		var body: Dictionary = ctx.db.require_def("bodyplan", f.value.bodyPlan)
		if not Result.is_ok(body): return body
		if body.value.parts.any(func(p: Dictionary) -> bool: return ("core" in p.functions or "locomotion" in p.functions) and (not mech.parts.has(p.id) or mech.parts[p.id].broken)): continue
		var abilities: Array = f.value.innateAbilities.duplicate()
		for part in body.value.parts:
			var state: Variant = mech.parts.get(part.id)
			if state == null or state.broken: continue
			var components: Array = []; var slots: Array = state.components.keys(); slots.sort()
			for slot in slots:
				var item: Variant = state.components[slot]
				if not item: continue
				var def: String = item
				for c in s.inventory.components:
					if c.id == item: def = c.def; break
				var cd: Variant = ctx.db.get_def("component", def)
				if cd != null: components.append(cd)
			var layer: int = state.layers.size() - components.filter(func(c: Dictionary) -> bool: return c.has("hp")).size()
			for c in components:
				var hp: Variant = null
				if c.has("hp"):
					hp = state.layers[layer] if layer < state.layers.size() else null; layer += 1
				if not c.has("hp") or hp != null and not hp.broken and hp.hp > 0: abilities.append_array(c.abilities)
		var armed := false
		for aid in abilities:
			var ability: Dictionary = ctx.db.require_def("ability", aid)
			if not Result.is_ok(ability): return ability
			var ammo: Array = [ability.value.ammoPool] if ability.value.get("ammoPool") else []
			for c in ability.value.costs:
				if c.pool.begins_with("ammo"): ammo.append(c.pool)
			if ability.value.mode == "activated" and ammo.all(func(pool: String) -> bool: return mech.pools.get(pool, {}).get("cur", 0) > 0): armed = true; break
		if not armed: continue
		var captured: bool = s.flags.get("captured:%s" % id) == 1 or ctx.db.all("species").any(func(sp: Dictionary) -> bool: return sp.capture.frame == f.value.id)
		var pilot: Variant = null
		for pid in crew:
			if assigned.has(pid): continue
			var pd: Dictionary = ctx.db.require_def("person", s.roster.persons[pid].def)
			if not Result.is_ok(pd): return pd
			var kind: String = "soul" if pd.value.kind == "soul" else "pilot"
			if body.value.parts.any(func(p: Dictionary) -> bool: return p.get("seats", []).any(func(seat: Dictionary) -> bool: return kind in seat.accepts)): pilot = pid; break
		if not captured and pilot == null: continue
		if not captured: assigned[pilot] = true
		var maximum := 0.0; var hp := 0.0
		for part in body.value.parts:
			var layers: Array = mech.parts.get(part.id, {}).get("layers", [])
			for i in layers.size():
				maximum += float(layers[i].get("maxHp", part.layers[i].hp if i < part.layers.size() else layers[i].hp)); hp += maxf(0, layers[i].hp)
		total += float(gp.get(f.value.grade, 0)) * (hp / maximum if maximum != 0 else 0)
	return Result.success(total)
