extends RefCounted
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Cond = preload("res://game/ops/content/cond.gd")
const Places = preload("res://game/ops/world/places.gd")

static func apply(s: Dictionary, ctx: Dictionary, effect: Dictionary, scope: Dictionary) -> Dictionary:
	var rel: GDScript = load("res://game/ops/war/relations.gd")
	if effect.has("blightShift"): return load("res://game/ops/world/lords.gd").shift_blight(s, ctx, effect.blightShift)
	if effect.has("lordChoice"): return load("res://game/ops/world/lords.gd").apply_lord_choice(s, ctx, effect.lordChoice)
	if effect.has("reveal"): return load("res://game/ops/world/fog.gd").reveal(s, ctx, effect.reveal)
	if effect.has("setGoal"):
		var actor: Variant = s.actors.get(effect.setGoal.actor)
		if actor == null: return Result.success(false)
		var cloned := Clone.clone_value(effect.setGoal.goal)
		if not Result.is_ok(cloned): return cloned
		actor["goal"] = cloned.value; actor.erase("path"); return Result.success(true)
	if effect.has("spawnActor"):
		var e: Dictionary = effect.spawnActor; var faction: Variant = e.get("faction", scope.get("faction")); var place: Variant = e.get("place", scope.get("place", scope.get("node")))
		var territory: Variant = null
		if faction:
			var fid: Variant = rel.faction_id(s, ctx, faction); var list: Array = s.factions.get(fid if fid != null else faction, {}).get("territoryNow", [])
			if not list.is_empty(): territory = list[0]
		var rift: Variant = s.rifts.get(e.get("rift", scope.get("rift", ""))); var at: Variant = null
		if e.get("at") is Dictionary: at = e.at
		elif e.get("at") == "rift": at = rift.get("at") if rift != null else null
		else:
			var id: Variant = territory if e.get("at") == "territory" else place
			if id:
				var loc: Dictionary = load("res://game/ops/war/loc.gd").place_loc(s, ctx, id)
				if not Result.is_ok(loc): return loc
				at = loc.value
		if at == null: return Result.success(false)
		var input := {"kind": e.kind, "at": at}
		if faction: input["faction"] = faction
		if e.get("def"): input["def"] = e.def
		if rift != null and e.kind == "swarm": input["swarm"] = {"rift": rift.id, "family": rift.family, "grades": [rift.width]}
		var spawned: Dictionary = load("res://game/ops/world/actors.gd").spawn_actor(s, ctx, input)
		return Result.success(spawned.value != null) if Result.is_ok(spawned) else spawned
	if effect.has("startOperation"):
		var started: Dictionary = load("res://game/ops/war/operations.gd").start_operation(s, ctx, effect.get("actor", scope.get("faction", "")), effect.startOperation, effect.get("target"))
		return Result.success(started.value != null) if Result.is_ok(started) else started
	if effect.has("opProgress"):
		var target: Variant = s.get("operations", {}).get(effect.opProgress.get("operation", scope.get("operation", "")))
		if target == null: return Result.success(false)
		var delta := Cond.eval_ops_num(s, ctx, effect.opProgress.delta, scope)
		if not Result.is_ok(delta): return delta
		target["progress"] = clampf(target.progress + delta.value, 0, 1); return Result.success(true)
	if effect.has("relation"):
		var e: Dictionary = effect.relation; var delta := Cond.eval_ops_num(s, ctx, e.delta, scope)
		if not Result.is_ok(delta): return delta
		return Result.success(rel.change_relation(s, ctx, e.a, e.b, delta.value, e.reason))
	if effect.has("declareWar"): return rel.declare_war(s, ctx, effect.declareWar.a, effect.declareWar.b)
	if effect.has("treaty"): return load("res://game/ops/war/treaties.gd").sign_treaty(s, ctx, effect.treaty.a, effect.treaty.b, effect.treaty.def)
	if effect.has("leakModel"):
		var leaked: Dictionary = load("res://game/ops/war/rnd.gd").leak_model(s, ctx, effect.leakModel.model, effect.leakModel.by)
		return Result.success(true) if Result.is_ok(leaked) else leaked
	if effect.has("forceLoss"):
		var e: Dictionary = effect.forceLoss
		var target: Variant = s.get("operations", {}).get(e.operation, {}).get("force") if e.get("operation") else s.factions.get(e.get("faction", scope.get("faction", "")), {}).get("forces")
		if target == null: return Result.success(false)
		var amount := Cond.eval_ops_num(s, ctx, e.fraction, scope)
		if not Result.is_ok(amount): return amount
		var loss: float = clampf(amount.value, 0, 1)
		for u in target.units: u["count"] = maxf(0, floor(u.count * (1 - loss) + 0.5)); u["readiness"] *= 1 - loss
		return Result.success(true)
	if effect.has("transferPlace"):
		var p := Places.require_place(s, ctx, effect.transferPlace.place)
		if not Result.is_ok(p): return p
		var node: String = p.value.id; var to: Variant = rel.faction_id(s, ctx, effect.transferPlace.to)
		if not to or not s.places.has(node): return Result.success(false)
		var from := "none"; var keys: Array = s.factions.keys(); keys.sort()
		for id in keys:
			if node in s.factions[id].territoryNow: from = id; break
		for f in s.factions.values(): f["territoryNow"] = f.territoryNow.filter(func(id: String) -> bool: return id != node)
		s.factions[to].territoryNow.append(node); s.factions[to].territoryNow.sort()
		var cleared: Dictionary = load("res://game/ops/world/patches.gd").clear_place_blight(s, ctx, node)
		if not Result.is_ok(cleared): return cleared
		var def: Dictionary = ctx.world.require_def("faction-ops", to)
		if not Result.is_ok(def): return def
		s.places[node]["ownerOverride"] = def.value.faction
		if "blight-lost" in s.places[node].flags: s.places[node]["blightOwnerBefore"] = def.value.faction
		var updated := Places.places_daily2(s, ctx)
		if not Result.is_ok(updated): return updated
		var event: Dictionary = ctx.emit.call("PlaceTransferred", {"node": node, "from": from, "to": to})
		return Result.success(true) if Result.is_ok(event) else event
	if effect.has("transferShell"):
		var shell: Variant = s.get("shells", {}).get(effect.transferShell.shell); var to: Variant = "player" if effect.transferShell.to == "player" else rel.faction_id(s, ctx, effect.transferShell.to)
		if shell == null or not to: return Result.success(false)
		var from: String = shell.holder if shell.holder is String else shell.holder.ruin
		for f in s.factions.values():
			if f.has("shells"): f["shells"] = f.shells.filter(func(id: String) -> bool: return id != shell.id)
		shell["holder"] = to
		if to not in shell.knownBy: shell.knownBy.append(to)
		if s.factions.has(to) and s.factions[to].has("shells"): s.factions[to].shells.append(shell.id)
		var event: Dictionary = ctx.emit.call("ShellSeized", {"shell": shell.id, "from": from, "to": to})
		if not Result.is_ok(event): return event
		if to != "player":
			var driven: Dictionary = load("res://game/ops/war/drivers.gd").drive(s, ctx, "shell-envy", to, to)
			if not Result.is_ok(driven): return driven
		return Result.success(true)
	return Result.failure("未知 OpsEffect")
