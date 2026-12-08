extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Targets = preload("res://game/ops/war/targets.gd")
const Flow = preload("res://game/ops/war/operation_flow.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Forces = preload("res://game/ops/war/forces.gd")
const Resolve = preload("res://game/ops/war/resolve.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Treaties = preload("res://game/ops/war/treaties.gd")
const Drivers = preload("res://game/ops/war/drivers.gd")
const Rnd = preload("res://game/ops/war/rnd.gd")
const Places = preload("res://game/ops/world/places.gd")
const Blight = preload("res://game/ops/world/blight.gd")

static func operations_daily2c(s: Dictionary, ctx: Dictionary) -> Dictionary:
	if not s.has("operations") or not s.has("warRng"): return Result.success(null)
	var merc: Variant = load("res://game/ops/war/merc.gd")
	var supplied: Dictionary = merc.merc_daily(s, ctx)
	if not Result.is_ok(supplied): return supplied
	var max_days: float = ctx.world.all("forces")[0].maxDays
	var ids: Array = s.operations.keys(); ids.sort()
	for id: String in ids:
		var op: Dictionary = s.operations[id]
		if not Targets.active_operation(op): continue
		var found: Dictionary = ctx.world.require_def("operation", op.def)
		if not Result.is_ok(found): return found
		var def: Dictionary = found.value
		if s.clock.day - op.startDay >= max_days:
			var ended: Dictionary = Flow.end_operation(s, ctx, op, "aborted")
			if not Result.is_ok(ended): return ended
			continue
		if op.phase == "muster" and s.clock.day >= op.phaseEnd:
			var phased: Dictionary = Flow.set_phase(s, ctx, op, "march")
			if not Result.is_ok(phased): return phased
		if op.phase == "march":
			var actor: Variant = s.actors.get("force:" + op.id)
			var arrived: bool = actor != null and actor.has("destination") and actor.has("lastPlanDay") and actor.get("path", []).is_empty() and actor.pos.map == actor.destination.map and actor.pos.cell.x == actor.destination.cell.x and actor.pos.cell.y == actor.destination.cell.y
			if arrived and (def.kind != "contain" or s.clock.phase == "spring"):
				var phased: Dictionary = Flow.set_phase(s, ctx, op, "engage")
				if not Result.is_ok(phased): return phased
		if op.phase == "engage":
			if def.kind == "contain" and s.clock.phase == "spring":
				op["containedPlaces"] = []
				for e: Dictionary in s.log:
					if e.day == s.clock.day and e.type == "PlaceBlighted" and e.payload.get("rift") == op.target.get("rift"): op.containedPlaces.append(str(e.payload.patch))
			if def.kind == "siege":
				var factions: Array = s.factions.keys(); factions.sort()
				for faction: String in factions:
					if faction == op.actor or faction == op.target.get("faction"): continue
					var nearby: bool = false
					for n: String in s.factions[faction].territoryNow:
						var at: Dictionary = Loc.place_at(s, ctx, op.target.loc)
						if not Result.is_ok(at): return at
						var near: Dictionary = Places.nearby_places(s, ctx, at.value if at.value != null else "")
						if not Result.is_ok(near): return near
						if near.value.has(n): nearby = true; break
					if nearby:
						var scope: Dictionary = Flow.operation_scope(s, ctx, op)
						if not Result.is_ok(scope): return scope
						var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effects(s, ctx, [{"relation": {"a": op.actor, "b": faction, "delta": -1, "reason": "siege-trade"}}], scope.value)
						if not Result.is_ok(applied): return applied
			if op.target.has("rift") and s.clock.phase == "spring":
				var r: Variant = s.rifts.get(op.target.rift)
				if r != null and r.phase == "anchored":
					var power: Dictionary = Forces.rift_strength(s, ctx, r)
					if not Result.is_ok(power): return power
					op["enemyStr"] = max(op.enemyStr, power.value)
			var player: Dictionary = merc.player_engages(s, ctx, op)
			if not Result.is_ok(player): return player
			if player.value: continue
			var resolved: Dictionary = Resolve.resolve_engage(op, s.warRng)
			if not Result.is_ok(resolved): return resolved
			var result: Dictionary = resolved.value
			Rng.next_float(s.warRng)
			var next: String = result.phase
			result["phase"] = "engage"; s.operations[id] = result; op = result
			op.log.append({"day": s.clock.day, "kind": "engage", "v": op.progress})
			var emitted: Dictionary = ctx.emit.call("OperationEngaged", {"operation": id, "progress": op.progress, "enemyStr": op.enemyStr})
			if not Result.is_ok(emitted): return emitted
			if ["failed", "aborted"].has(next):
				var ended: Dictionary = Flow.end_operation(s, ctx, op, next)
				if not Result.is_ok(ended): return ended
			elif next == "resolve":
				var phased: Dictionary = Flow.set_phase(s, ctx, op, "resolve")
				if not Result.is_ok(phased): return phased
			continue
		if op.phase == "resolve" and s.clock.day >= op.phaseEnd:
			var resolved: Dictionary = _resolve(s, ctx, op, def)
			if not Result.is_ok(resolved): return resolved
		elif op.phase == "aftermath" and s.clock.day >= op.phaseEnd:
			var ended: Dictionary = Flow.end_operation(s, ctx, op, "done")
			if not Result.is_ok(ended): return ended
	return Result.success(null)

static func _resolve(s: Dictionary, ctx: Dictionary, op: Dictionary, def: Dictionary) -> Dictionary:
	var player_exposure: bool = false
	var proxy_accounted: bool = false
	for e: Dictionary in op.log:
		if e.kind == "player-exposure": player_exposure = true
		if e.kind == "proxy-accounted": proxy_accounted = true
	if def.get("covert", false) and not player_exposure: op["exposed"] = Rng.next_float(s.warRng) < 0.3 or op.exposed
	var at: Dictionary = Loc.place_at(s, ctx, op.target.loc)
	if not Result.is_ok(at): return at
	var target_place: Variant = at.value
	var cell_clear: bool = false
	var effects: Array = []
	for e: Dictionary in def.onSuccess:
		if e.get("setPlace", {}).get("clearBlight", false) and target_place == null: cell_clear = true
		if e.has("transferShell") and s.get("shells", {}).get(op.target.get("shell", ""), {}).get("holder") == "player": continue
		if e.get("setPlace", {}).get("clearBlight", false) and (target_place == null or def.kind == "contain"): continue
		effects.append(e)
	var scope: Dictionary = Flow.operation_scope(s, ctx, op)
	if not Result.is_ok(scope): return scope
	var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effects(s, ctx, effects, scope.value)
	if not Result.is_ok(applied): return applied
	var patches: Variant = load("res://game/ops/world/patches.gd")
	if cell_clear and def.kind != "contain":
		var blight: Dictionary = Blight.blight_at(s, ctx, op.target.loc)
		if not Result.is_ok(blight): return blight
		if blight.value != null and blight.value.depth != "core":
			var removed: Dictionary = patches.remove_patch(s, ctx, blight.value.patch)
			if not Result.is_ok(removed): return removed
	if def.kind == "contain":
		for id: String in op.get("containedPlaces", []):
			var patch: Variant = s.patches.get(id)
			var rift: Variant = s.rifts.get(patch.rift) if patch != null else null
			if patch != null and patch.rift == op.target.get("rift") and (rift == null or rift.patches.is_empty() or rift.patches[0] != id):
				var removed: Dictionary = patches.remove_patch(s, ctx, id)
				if not Result.is_ok(removed): return removed
	if def.get("covert", false) and op.exposed and op.target.has("faction"):
		var r: Variant = Relations.relation(s, op.actor, op.target.faction)
		if r != null:
			for t: Dictionary in r.treaties:
				var treaty: Dictionary = ctx.world.require_def("treaty", t.def)
				if not Result.is_ok(treaty): return treaty
				if treaty.value.kind == "nonaggression":
					var broken: Dictionary = Treaties.break_treaty(s, ctx, r, t, op.actor)
					if not Result.is_ok(broken): return broken
	if not proxy_accounted:
		var driven: Dictionary = Drivers.operation_diplomacy(s, ctx, op)
		if not Result.is_ok(driven): return driven
	if op.has("reliefOf") and s.operations.has(op.reliefOf) and Targets.active_operation(s.operations[op.reliefOf]):
		var ended: Dictionary = Flow.end_operation(s, ctx, s.operations[op.reliefOf], "failed")
		if not Result.is_ok(ended): return ended
	s.factions[op.actor]["prestige"] = s.factions[op.actor].get("prestige", 0) + 1
	var succeeded: Dictionary = Rnd.on_operation_success(s, ctx, op)
	if not Result.is_ok(succeeded): return succeeded
	return Flow.set_phase(s, ctx, op, "aftermath")
