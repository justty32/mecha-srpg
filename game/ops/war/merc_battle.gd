extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Merc = preload("res://game/ops/war/merc.gd")
const Orders = preload("res://game/ops/war/merc_orders.gd")
const Forces = preload("res://game/ops/war/forces.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Drivers = preload("res://game/ops/war/drivers.gd")
const Resolve = preload("res://game/ops/war/resolve.gd")
const Outcome = preload("res://game/ops/sortie/outcome.gd")

static func apply_operation_battle(s: Dictionary, ctx: Dictionary, sortie: Dictionary, result: Dictionary) -> Dictionary:
	var c: Variant = s.contracts.get(sortie.get("contract", ""))
	var op: Variant = Merc.join_operation(s, c) if c != null else null
	if c == null or not c.has("merc") or op == null or c.get("settled", false): return Result.success(null)
	var m: Dictionary = c.merc
	var cfg: Dictionary = Merc.merc_rules(ctx, c)
	if not Result.is_ok(cfg): return cfg
	var power: Dictionary = Forces.model_power(ctx)
	var force: Dictionary = Merc.join_force(s, c, op)
	var briefing: Variant = ctx.db.get_def("effect", cfg.value.briefing) if cfg.value.get("briefing", "") != "" else null
	for person: Dictionary in s.roster.persons.values():
		var temporary: Array = person.effects.filter(func(e: Dictionary) -> bool: return e.source == sortie.id and e.effect == (briefing.id if briefing != null else null))
		var ids: Array = []
		for e: Dictionary in temporary: ids.append_array(e.contribIds)
		person["effects"] = person.effects.filter(func(e: Dictionary) -> bool:
			for expired: Dictionary in temporary:
				if is_same(e, expired): return false
			return true)
		person["contribs"] = person.contribs.filter(func(e: Dictionary) -> bool: return not ids.has(e.id))
	m["battles"] += 1; m["medicalUntil"] = s.clock.day + 1
	for u: Dictionary in result.units:
		if u.status != "dead": continue
		var decoded: Dictionary = Merc.force_unit_model(u.id)
		if not Result.is_ok(decoded): return decoded
		var model: Variant = decoded.value
		if u.id.contains("/force/friend/"):
			for entry: Dictionary in force.units:
				if entry.model == model: entry["count"] = max(0, entry.count - 1); break
			if u.id.ends_with("/attached"): m["attachedLoss"] += power.get(model if model != null else "", cfg.value.headPower) * cfg.value.lossPerPower
		elif u.state.owner == "enemy":
			var key: String = sortie.id + "/" + u.id
			if c.heads.get(key, 0): continue
			c.heads[key] = 1
			var killer: Variant = null
			for e: Dictionary in result.get("events", []):
				if e.type == "UnitDied" and e.payload.get("unit") == u.id: killer = e.payload.get("killer"); break
			for k: Dictionary in result.units:
				if k.id == killer and k.state.owner == "player": m["playerHeads"] += 1; break
			var amount: float = power.get(model if model != null else "", cfg.value.headPower)
			m["enemyPower"] += amount
			if c.get("side") == "target":
				for entry: Dictionary in op.force.units:
					if entry.model == model: entry["count"] = max(0, entry.count - 1); break
			else: op["enemyStr"] = max(0, op.enemyStr - amount)
	var classified: Dictionary = Outcome.classify_outcome(result, sortie)
	var outcome: String = classified.outcome
	var retreat: Dictionary = Outcome.retreat_rules(ctx)
	if not Result.is_ok(retreat): return retreat
	var friends: Array = result.units.filter(func(u: Dictionary) -> bool: return u.id.contains("/force/friend/"))
	var friend_withdrew: bool = result.get("withdrawn", []).has("ally") or (not friends.is_empty() and friends.all(func(u: Dictionary) -> bool: return ["dead", "retreated"].has(u.status)) and friends.any(func(u: Dictionary) -> bool: return u.status == "retreated"))
	var won: bool = not friend_withdrew and ["win", "repelled"].has(outcome)
	var own_withdrew: bool = outcome == "withdrew" or friend_withdrew
	var actor_withdrew: bool = outcome == "repelled" if c.get("side") == "target" else own_withdrew
	var target_withdrew: bool = own_withdrew if c.get("side") == "target" else outcome == "repelled"
	if actor_withdrew:
		op["progress"] = max(0, op.progress - retreat.value.progressLoss); op.force["morale"] = max(-2, op.force.morale - retreat.value.moraleLoss)
	elif won and c.get("side") != "target":
		var scale: float = min(1, max(cfg.value.allyFraction[0], float(m.enemyPower) / max(cfg.value.headPower, m.initialEnemy)))
		op["progress"] = min(1, op.progress + cfg.value.progress * scale)
	elif not won and c.get("side") == "target": op["progress"] = min(1, op.progress + cfg.value.progress)
	elif not won: force["morale"] = max(-2, force.morale - 1)
	else: op.force["morale"] = max(-2, op.force.morale - 1)
	if target_withdrew and op.target.has("faction"):
		var defender: Variant = s.factions.get(op.target.faction, {}).get("forces")
		if defender != null: defender["morale"] = max(-2, defender.morale - retreat.value.moraleLoss)
	if (actor_withdrew or target_withdrew) and op.target.has("faction"): Relations.change_relation(s, ctx, op.actor, op.target.faction, retreat.value.relationDelta, "operation-retreat")
	var terms: Dictionary = Merc.join_terms(ctx, c)
	if not Result.is_ok(terms): return terms
	for order: Dictionary in terms.value.orders:
		if not Orders.order_done(order, result):
			c["violations"] = c.get("violations", 0) + 1
			var changed: Dictionary = Merc.rep(s, ctx, c.issuer, -cfg.value.violationRep, "join-orders")
			if not Result.is_ok(changed): return changed
			var emitted: Dictionary = ctx.emit.call("OrderViolated", {"contract": c.id, "sortie": sortie.id, "violations": c.violations})
			if not Result.is_ok(emitted): return emitted
	var shell: Variant = s.get("shells", {}).get(op.target.get("shell", ""))
	if shell != null and result.winner == "player" and result.reason == "reachExit":
		shell["holder"] = "player"
		for id: Variant in [c.issuer, Relations.faction_id(s, ctx, "faction/selene-whitegloves"), Relations.faction_id(s, ctx, "faction/residual-league")]:
			if id != null and not shell.knownBy.has(id): shell.knownBy.append(id)
		var betrayed: Dictionary = Merc.betray(s, ctx, c, null, "shell-kept")
		if not Result.is_ok(betrayed): return betrayed
		for id: String in shell.knownBy:
			var faction: Variant = ctx.world.get_def("faction-ops", id)
			if (faction.get("stance", {}).get("ancient", 0) if faction != null else 0) <= -1:
				var changed: Dictionary = Merc.rep(s, ctx, id, -10, "player-shell")
				if not Result.is_ok(changed): return changed
		var emitted: Dictionary = ctx.emit.call("ShellSeized", {"shell": shell.id, "holder": "player", "operation": op.id})
		if not Result.is_ok(emitted): return emitted
	var def: Dictionary = ctx.world.require_def("operation", op.def)
	if not Result.is_ok(def): return def
	if def.value.get("covert", false) and not op.exposed:
		var exposed: int = result.units.filter(func(u: Dictionary) -> bool: return u.state.owner == "player" and u.status != "retreated").size()
		var probability: float = min(1, cfg.value.baseExposure + exposed * cfg.value.exposure)
		op["exposed"] = Rng.next_float(s.get("warRng", s.rng)) < probability
		op.log.append({"day": s.clock.day, "kind": "player-exposure", "v": probability})
		if op.exposed:
			var diplomacy: Dictionary = Merc.join_diplomacy(s, ctx, c, op)
			if not Result.is_ok(diplomacy): return diplomacy
			if op.target.has("faction"):
				var driven: Dictionary = Drivers.drive(s, ctx, "op-success-against", op.actor, op.target.faction)
				if not Result.is_ok(driven): return driven
			op.log.append({"day": s.clock.day, "kind": "proxy-accounted", "v": 1})
			var emitted: Dictionary = ctx.emit.call("ProxyExposed", {"operation": op.id, "contract": c.id, "employer": op.actor, "player": 1})
			if not Result.is_ok(emitted): return emitted
	op.force["supply"] = max(0, op.force.supply - 10); op["engagesLeft"] -= 1
	op.log.append({"day": s.clock.day, "kind": "player", "v": op.progress})
	var phase: Variant = Resolve.terminal_phase(op)
	if phase == null and op.engagesLeft <= 0: phase = "failed"
	if phase == "resolve": op["phase"] = "resolve"; op["phaseEnd"] = s.clock.day + 1
	elif phase != null:
		var ended: Dictionary = load("res://game/ops/war/operations.gd").end_operation(s, ctx, op, phase)
		if not Result.is_ok(ended): return ended
	if c.get("violations", 0) >= cfg.value.dismissal and not c.get("settled", false):
		s.factions[c.issuer].memory.append({"day": s.clock.day, "kind": "insubordinate", "ref": c.id})
		return Merc.drop_join(s, ctx, c)
	return Result.success(null)
