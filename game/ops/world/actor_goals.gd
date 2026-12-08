extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Actors = preload("res://game/ops/world/actors.gd")
const Plan = preload("res://game/ops/world/actor_plan.gd")
const Blight = preload("res://game/ops/world/blight.gd")
const Undefined = preload("res://game/core/undefined.gd")

static func _nullish(value: Variant) -> bool:
	return value == null or Undefined.is_undefined(value)

static func _nearest(a: Dictionary, locs: Array) -> Variant:
	var value: Variant = Plan.nearest(a, locs)
	return Undefined.value() if value == null else value

static func choose(a: Dictionary, s: Dictionary, ctx: Dictionary, rng: Dictionary, input: Dictionary) -> Dictionary:
	var def: Dictionary = input.def; var day: int = s.clock.day; var target: Variant = input.target
	var loc: GDScript = load("res://game/ops/war/loc.gd"); var encounters: GDScript = load("res://game/ops/world/encounter.gd")
	if a.kind == "force":
		var op: Variant = s.get("operations", {}).get(a.get("operation", ""))
		if op != null:
			var forces: GDScript = load("res://game/ops/war/forces.gd")
			a["str"] = forces.strength(op.force, op.get("power", forces.model_power(ctx))); a["goal"] = {"type": "goto" if op.phase == "march" else "idle", "target": op.target.loc}
		if op == null or op.phase != "march":
			a["path"] = []; a["lastPlanDay"] = day; return Result.success({"stop": true})
		target = op.target.loc
	elif a.kind == "patrol":
		var enemies: Array = s.actors.values().filter(func(b: Dictionary) -> bool: return Plan.hostile_between(s, ctx, a, b) and b.str < a.str and Plan.distance(a.pos, b.pos) <= def.behavior.wanderRadius)
		Collation.stable_sort(enemies, _collation_35.bind(a.pos))
		var chase := false
		if input.active and a.goal.type != "return" and input.hostile:
			var power: Dictionary = encounters.estimate_ship_strength(s, ctx)
			if not Result.is_ok(power):
				return power
			chase = a.str > power.value and Plan.distance(a.pos, s.ship.pos) <= def.behavior.wanderRadius
		if a.goal.type == "hunt" and a.goal.get("until", 0) > day:
			target = s.actors.get(a.goal.target, {}).get("pos") if a.goal.get("target") is String else s.ship.pos
		elif a.goal.type == "hunt":
			a["goal"] = {"type": "return", "target": a.home}; target = a.home
		elif chase:
			if "hunting-player" not in a.flags:
				a.flags.append("hunting-player")
			a["goal"] = {"type": "hunt", "target": s.ship.pos, "until": day + def.behavior.chaseDays}; target = s.ship.pos
		elif a.goal.type != "return" and not enemies.is_empty():
			a["goal"] = {"type": "hunt", "target": enemies[0].id, "until": day + def.behavior.chaseDays}; target = enemies[0].pos
		elif target == null or input.arrived or input.stale:
			var territory: Array = s.factions.get(a.faction, {}).get("territoryNow", []); var stops: Array = []
			for p in input.places:
				if p.id in territory and p.map == a.pos.map:
					var at: Dictionary = loc.place_loc(s, ctx, p.id)
					if not Result.is_ok(at):
						return at
					if Plan.distance(a.pos, at.value) > 0:
						stops.append(p)
			var chosen: Dictionary
			if not stops.is_empty():
				var pick := Rng.next_int(rng, stops.size())
				if not Result.is_ok(pick):
					return pick
				chosen = loc.place_loc(s, ctx, stops[pick.value].id)
			else:
				chosen = Plan.local_goal(a, s, ctx, rng, def.behavior.wanderRadius)
			if not Result.is_ok(chosen):
				return chosen
			target = chosen.value; a["goal"] = {"type": "patrol", "target": target}
	elif a.kind == "caravan":
		var threat: bool = s.actors.values().any(func(b: Dictionary) -> bool: return Plan.hostile_between(s, ctx, a, b) and Plan.distance(a.pos, b.pos) <= def.behavior.wanderRadius)
		if threat and a.goal.type != "flee":
			target = _nearest(a, input.cities); a["goal"] = {"type": "flee", "target": target}
		elif input.arrived:
			if not a.goal.has("until"): a.goal["until"] = day + def.behavior.stopDays
			if day < a.goal.until:
				a["path"] = []; a["lastPlanDay"] = day; return Result.success({"stop": true})
			target = a.get("destination", Undefined.value()) if Plan.distance(a.pos, a.home) == 0 else a.home; a["goal"] = {"type": "trade", "target": target}
		elif target == null or input.stale:
			target = a.get("destination")
			if _nullish(target): target = _nearest(a, input.cities)
			a["goal"] = {"type": "trade", "target": target}
	elif a.kind == "swarm":
		var family: Variant = a.get("swarm", {}).get("family")
		var blight := Blight.blight_at(s, ctx, a.pos)
		if not Result.is_ok(blight): return blight
		if family == "insect" and day - a.born >= def.behavior.returnDay:
			target = s.rifts.get(a.swarm.rift, {}).get("at")
			if _nullish(target): target = a.get("home", Undefined.value())
			if blight.value != null:
				var map := Grid.grid_of(ctx.world, a.pos.map)
				if not Result.is_ok(map): return map
				var home_cells: Array = []
				for c in Grid.neighbors(map.value, a.pos.cell):
					var passable := Actors.actor_passable(s, ctx, a, c)
					if not Result.is_ok(passable): return passable
					if not passable.value: continue
					var at: Dictionary = a.pos.duplicate(); at["cell"] = c
					var b := Blight.blight_at(s, ctx, at)
					if not Result.is_ok(b): return b
					if b.value != null: home_cells.append(c)
				if not home_cells.is_empty():
					var pick := Rng.next_int(rng, home_cells.size())
					if not Result.is_ok(pick): return pick
					var at: Dictionary = loc.loc_at(ctx, a.pos.map, home_cells[pick.value])
					if not Result.is_ok(at): return at
					target = at.value
			a["goal"] = {"type": "return", "target": target}
		elif family == "insect":
			var candidates: Array = input.cities.duplicate()
			for b in s.actors.values():
				if b.kind == "caravan": candidates.append(b.pos)
			target = _nearest(a, candidates); a["goal"] = {"type": "raid", "target": target}
		elif target == null or input.arrived or input.stale or family == "alien" and s.clock.dom == 1:
			var people: Array = s.actors.values().filter(func(b: Dictionary) -> bool: return b.kind != "swarm" and Plan.distance(a.pos, b.pos) <= def.behavior.wanderRadius * 2)
			var chosen := Result.success(Plan.nearest(a, people.map(func(b: Dictionary) -> Dictionary: return b.pos))) if family == "beast" and not people.is_empty() else Plan.local_goal(a, s, ctx, rng, def.behavior.wanderRadius)
			if not Result.is_ok(chosen): return chosen
			target = Undefined.value() if chosen.value == null else chosen.value; a["goal"] = {"type": "idle" if family == "alien" else "hunt", "target": target}
		if family == "insect" and blight.value == null: a["str"] *= 1 - def.behavior.decay
	else:
		var chase := false
		if input.active and a.stance == "hostile":
			var power: Dictionary = encounters.estimate_ship_strength(s, ctx)
			if not Result.is_ok(power): return power
			chase = a.str > power.value and Plan.distance(a.pos, s.ship.pos) <= def.behavior.wanderRadius
		if chase:
			if "hunting-player" not in a.flags: a.flags.append("hunting-player")
			target = s.ship.pos; a["goal"] = {"type": "hunt", "target": target}
		elif a.stance == "wary" and Plan.distance(a.pos, s.ship.pos) <= def.contact:
			var chosen := Plan.local_goal(a, s, ctx, rng, def.behavior.wanderRadius)
			if not Result.is_ok(chosen): return chosen
			target = chosen.value; a["goal"] = {"type": "flee", "target": target}
		elif input.arrived and a.goal.type == "hunt" and not a.goal.has("until"):
			var wait := Rng.roll_int(rng, 1, def.behavior.stopDays)
			if not Result.is_ok(wait): return wait
			a.goal["until"] = day + wait.value; a["path"] = []; a["lastPlanDay"] = day; return Result.success({"stop": true})
		elif input.arrived and a.goal.get("until", day) > day:
			a["path"] = []; a["lastPlanDay"] = day; return Result.success({"stop": true})
		elif target == null or input.arrived or input.stale:
			var forces: Array = ctx.world.all("forces"); var gp: Dictionary = forces[0].gp if not forces.is_empty() else {}; var contracts: Array = []
			for c in s.contracts.values():
				if c.status == "offered" and c.target.get("loc", {}).get("map") == a.pos.map and (not c.target.get("snapshot") or gp.get(c.target.snapshot.width, INF) <= a.str): contracts.append(c.target.loc)
			target = Plan.nearest(a, contracts)
			if target == null:
				var chosen := Plan.local_goal(a, s, ctx, rng, def.behavior.wanderRadius)
				if not Result.is_ok(chosen): return chosen
				target = chosen.value
			a["goal"] = {"type": "hunt", "target": target}
	return Result.success({"target": target})


static func _collation_35(x: Dictionary, y: Dictionary, origin: Dictionary) -> bool:
	if Plan.distance(origin,x.pos) < Plan.distance(origin,y.pos): return true
	if Plan.distance(origin,x.pos) > Plan.distance(origin,y.pos): return false
	return Collation.default_compare(x.id, y.id) < 0
