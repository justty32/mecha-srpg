extends RefCounted

const ModuleCache = preload("res://game/rules/module_cache.gd")

const Clone = preload("res://game/core/clone_state.gd")
const State = preload("res://game/rules/state.gd")
const Setup = preload("res://game/rules/battle_setup.gd")
const Pools = preload("res://game/rules/pools.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const Exits = preload("res://game/rules/exits.gd")
const Log = preload("res://game/core/eventlog.gd")
const Result = preload("res://game/core/result.gd")

static func create_battle(db: Variant, setup: Dictionary, seed: Variant) -> Dictionary:
	return Setup.create_battle(db, setup, seed)

static func _adjacent(ctx: Dictionary, cell: Dictionary) -> Variant:
	for delta: Array in [[0, -1], [1, -1], [1, 0], [1, 1], [0, 1], [-1, 1], [-1, 0], [-1, -1]]:
		var at := {"x": float(cell.x) + delta[0], "y": float(cell.y) + delta[1]}
		if State.in_bounds(ctx.s, at):
			var occupied: Variant = State.unit_at(ctx, at)
			if State.failed(occupied):
				return occupied
			if occupied == null:
				return at
	return null

static func eject(ctx: Dictionary, unit_id: String) -> Variant:
	if not ctx.s.units.has(unit_id):
		return {"code": "bad-actor"}
	var active: Variant = State.is_active(ctx, unit_id)
	if State.failed(active):
		return active
	if not active:
		return {"code": "not-active"}
	var u: Dictionary = ctx.s.units[unit_id]
	var seats: Variant = State.seats_of(ctx, unit_id)
	if State.failed(seats):
		return seats
	var commander: Variant = State.commander_of(ctx, unit_id)
	if State.failed(commander):
		return commander
	if commander == null or seats.is_empty():
		return {"code": "no-commander"}
	var infantry_def: Variant = ctx.db.get_def("frame", "frame/infantry")
	if infantry_def != null and u.frame == infantry_def.id:
		return {"code": "no-commander", "detail": "infantry"}
	var infantry := unit_id + "-inf"
	var pos: Variant = _adjacent(ctx, u.pos)
	if State.failed(pos):
		return pos
	if pos == null or ctx.s.units.has(infantry):
		return {"code": "no-space"}
	var amount: Variant = State.constant(ctx, "ejectApCost")
	if State.failed(amount):
		return amount
	var cost := [{"owner": "person", "pool": "ap", "amount": amount}]
	var payable: Variant = Pools.can_pay(ctx, unit_id, commander, cost)
	if State.failed(payable):
		return payable
	if not payable:
		return {"code": "cannot-pay"}
	var f := State.require_def(ctx, "frame", "frame/infantry")
	if State.failed(f):
		return f
	var body := State.require_def(ctx, "bodyplan", f.bodyPlan)
	if State.failed(body):
		return body
	var declarations := []
	for part: Dictionary in body.parts:
		declarations.append_array(part.get("seats", []))
	var occupied := {}
	var transfers := []
	for seat: Dictionary in seats:
		var transferred := false
		for decl: Dictionary in declarations:
			if not occupied.has(decl.id) and seat.role in decl.accepts:
				occupied[decl.id] = true
				var transfer := seat.duplicate()
				transfer["destination"] = decl.id
				transfers.append(transfer)
				transferred = true
				break
		if not transferred:
			return {"code": "no-space", "detail": "infantry seats"}
	var paid: Variant = Pools.pay(ctx, unit_id, commander, cost, "eject")
	if State.failed(paid):
		return paid
	var inf := State.make_unit(ctx, {"id": infantry, "frame": f.id, "owner": u.owner, "pos": pos})
	if State.failed(inf):
		return inf
	for transfer: Dictionary in transfers:
		inf.seats[transfer.destination] = transfer.person
		var person := State.person(ctx, transfer.person)
		if State.failed(person):
			return person
		person["seat"] = {"mech": infantry, "role": transfer.role}
		u.seats[transfer.seat] = null
	ctx.s.rt.commander[infantry] = commander
	var control: Variant = ModuleCache.resolve_module("control")
	var mode := "pilot" if seats.any(func(s: Dictionary) -> bool: return s.role == "pilot") else "soul"
	var changed: Variant = control.set_control(ctx, infantry, mode, "eject")
	if State.failed(changed):
		return changed
	ctx.s.rt.unitStatus[unit_id] = "active" if u.has("crew") else "derelict"
	changed = control.set_control(ctx, unit_id, "scripted" if u.has("crew") else "none", "eject")
	if State.failed(changed):
		return changed
	ctx.s.order.append(infantry)
	var event := State.emit(ctx, "Ejected", {"unit": unit_id, "infantry": infantry, "persons": seats.map(func(s: Dictionary) -> String: return s.person)})
	if State.failed(event):
		return event
	if not u.has("crew"):
		return Hooks.dispatch_signal(ctx, "unitRemoved", {"unit": unit_id, "status": "derelict"})
	return null

static func retreat(ctx: Dictionary, unit_id: String) -> Variant:
	if not ctx.s.units.has(unit_id):
		return {"code": "bad-actor"}
	var active: Variant = State.is_active(ctx, unit_id)
	if State.failed(active):
		return active
	if not active:
		return {"code": "not-active"}
	var runtime: Dictionary = ctx.s.rt
	var u: Dictionary = ctx.s.units[unit_id]
	if runtime.noRetreat:
		return {"code": "no-retreat"}
	if not Exits.retreat_cells_for(ctx.s, u.owner).any(func(c: Dictionary) -> bool: return State.distance(c, u.pos) == 0):
		return {"code": "not-at-exit"}
	runtime.unitStatus[unit_id] = "retreated"
	if ctx.s.factions.has(u.owner):
		ctx.s.factions[u.owner].retreated.append(unit_id)
	var event := State.emit(ctx, "Retreated", {"unit": unit_id})
	if State.failed(event):
		return event
	return Hooks.dispatch_signal(ctx, "unitRemoved", {"unit": unit_id, "status": "retreated"})

static func can_capture(ctx: Dictionary, target: String) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var monster: Variant = runtime.monsters.get(target)
	if monster == null or runtime.unitStatus.get(target) != "active":
		return false
	var tags: Variant = State.unit_tags(ctx, target)
	if State.failed(tags):
		return tags
	if "kaiju" not in tags:
		return false
	var presence: Variant = runtime.get("presences", {}).get(target)
	if presence != null and (not presence.get("engageable", false) or not presence.get("engaged", false) or presence.get("captureLocked", false)):
		return false
	var species := State.require_def(ctx, "species", monster.species)
	if State.failed(species):
		return species
	var parts: Variant = State.part_defs(ctx, target)
	if State.failed(parts):
		return parts
	var u: Dictionary = ctx.s.units[target]
	for state: String in ["requireIntact", "requireBroken"]:
		for function_name: String in species.capture[state]:
			var matches := false
			for part: Dictionary in parts:
				if function_name in part.functions:
					matches = true
					if u.parts[part.id].broken != (state == "requireBroken"):
						return false
			if not matches:
				return false
	return true

static func capture(ctx: Dictionary, actor: String, target: String) -> Variant:
	var capturable: Variant = can_capture(ctx, target)
	if State.failed(capturable):
		return capturable
	if not capturable:
		return null
	var runtime: Dictionary = ctx.s.rt
	var def := State.require_def(ctx, "species", runtime.monsters[target].species)
	if State.failed(def):
		return def
	var frame := State.require_def(ctx, "frame", def.capture.frame)
	if State.failed(frame):
		return frame
	var actor_unit := State.unit(ctx, actor)
	if State.failed(actor_unit):
		return actor_unit
	if runtime.get("presences", {}).has(target):
		runtime.presences[target]["captureLocked"] = true
	runtime.unitStatus[target] = "captured"
	var u: Dictionary = ctx.s.units[target]
	u["owner"] = actor_unit.owner
	u["frame"] = frame.id
	if runtime.monsters[target].has("def"):
		if not runtime.has("capturedMonsters"):
			runtime["capturedMonsters"] = {}
		runtime.capturedMonsters[target] = runtime.monsters[target].def
	runtime.monsters.erase(target)
	if ctx.s.factions.has(u.owner):
		ctx.s.factions[u.owner].captured.append(target)
	var event := State.emit(ctx, "Captured", {"unit": target, "by": actor, "frame": frame.id})
	if State.failed(event):
		return event
	return Hooks.dispatch_signal(ctx, "unitRemoved", {"unit": target, "status": "captured"})

static func battle_result(ctx: Dictionary) -> Variant:
	var runtime := State.rt(ctx.s)
	if State.failed(runtime):
		return runtime
	var outcome: Variant = runtime.outcome
	if outcome == null:
		return null
	var s: Dictionary = ctx.s
	var ids := State.sorted_keys(s.units)
	var units := []
	for id: String in ids:
		var u: Dictionary = s.units[id]
		var status: Variant = runtime.unitStatus.get(id)
		if status == "presence":
			continue
		if status == "derelict":
			status = "derelict-lost"
			if outcome.winner != null:
				for other: String in ids:
					if runtime.unitStatus.get(other) != "active" or s.units[other].owner != outcome.winner:
						continue
					var threshold: Variant = State.constant(ctx, "derelictRecoverRange")
					if State.failed(threshold):
						return threshold
					if State.distance(u.pos, s.units[other].pos) <= threshold:
						status = "derelict-recovered"
						break
		elif status == null or status == "active":
			status = "alive"
		var snapshot := Clone.clone_value(u)
		if not Result.is_ok(snapshot):
			return snapshot
		var entry := {"id": id, "status": status, "state": snapshot.value}
		var monster: Variant = runtime.monsters.get(id, {}).get("def", runtime.get("capturedMonsters", {}).get(id))
		if monster != null:
			entry["monster"] = monster
		units.append(entry)
	var persons := []
	for id: String in State.sorted_keys(s.persons):
		var p: Dictionary = s.persons[id]
		var dead: bool = p.pools.get("hp", {}).get("cur") == 0 or s.log.events.any(func(e: Dictionary) -> bool:
			return e.type == "PersonDied" and e.payload.get("person") == id)
		var snapshot := Clone.clone_value(p)
		if not Result.is_ok(snapshot):
			return snapshot
		persons.append({"id": id, "status": "dead" if dead else "alive", "state": snapshot.value, "xpGained": runtime.xpGained.get(id, 0)})
	var loot := []
	for entry: Dictionary in s.map.get("salvage", []):
		loot.append({"fromUnit": entry.get("fromUnit", entry.get("object")), "owner": entry.owner,
			"collected": true, "components": [], "materials": entry.materials.duplicate()})
	var hash := Log.hash_log(s.log)
	if not Result.is_ok(hash):
		return hash
	var result: Dictionary = outcome.duplicate()
	result.merge({"rounds": s.round, "units": units, "persons": persons, "loot": loot,
		"log": {"events": s.log.events.size(), "hash": hash.value}})
	return result

static func register(hooks: Dictionary) -> void:
	var script: Variant = ModuleCache.resolve_module("flow_hooks")
	script.register(hooks)

