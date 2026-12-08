extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")

const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Merc = preload("res://game/ops/war/merc.gd")
const Forces = preload("res://game/ops/war/forces.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Blight = preload("res://game/ops/world/blight.gd")
const Cond = preload("res://game/ops/content/cond.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func on_muster(s: Dictionary, ctx: Dictionary, op: Dictionary) -> Dictionary:
	var found: Dictionary = ctx.world.require_def("operation", op.def)
	if not Result.is_ok(found): return found
	var merc: Variant = found.value.get("merc")
	if merc == null or merc.slots <= 0 or not op.mercSlots.is_empty(): return Result.success(null)
	var template: Variant = ctx.world.get_def("contract", "contract/op-join-" + merc.supply)
	if template == null or not template.has("join"): return Result.success(null)
	var sides: Array = ["actor", "target"] if merc.sides == "both" and op.target.has("faction") else ["actor"]
	for side: String in sides:
		var issuer: String = op.actor if side == "actor" else op.target.faction
		if not s.factions.get(issuer, {}).get("alive", false) or s.factions[issuer].rep < max(template.requiresRep, merc.minRep): continue
		var identity: Dictionary = Ids.next_id(s, "contract")
		if not Result.is_ok(identity): return identity
		var id: String = identity.value
		var rift: Variant = s.rifts.get(op.target.get("rift", ""))
		var family: Variant = ctx.world.get_def("rift", rift.family) if rift != null else null
		if rift != null and family == null:
			for f: Dictionary in ctx.world.all("rift"):
				if f.family == rift.family: family = f; break
		var at: Dictionary = Loc.place_at(s, ctx, op.target.loc)
		if not Result.is_ok(at): return at
		var target: Dictionary = {"place": at.value if at.value != null else ""}
		if rift != null:
			var patch: Dictionary = Blight.blight_at(s, ctx, op.target.loc)
			if not Result.is_ok(patch): return patch
			target["rift"] = rift.id
			target["snapshot"] = {"family": family.family if family != null else rift.family, "width": rift.width, "depth": patch.value.depth if patch.value != null else "shallow", "anchorAge": rift.anchorAge, "phase": rift.phase, "monsters": family.get("monsters", Undefined.value()) if family != null else Undefined.value()}
		var total: Dictionary = Cond.eval_ops_num(s, ctx, template.pay.base, {"faction": issuer})
		if not Result.is_ok(total): return total
		var configs: Array = ctx.world.all("forces")
		var copied: Dictionary = Clone.clone_value(template.join)
		if not Result.is_ok(copied): return copied
		var terms: Dictionary = copied.value.duplicate(); terms["share"] = merc.share
		var c: Dictionary = {"id": id, "template": template.id, "issuer": issuer, "operation": op.id, "side": side, "loans": [], "violations": 0, "target": target, "status": "offered", "terms": {"total": total.value, "advance": 0, "perHead": 0}, "paidAdvance": false, "heads": {}, "offeredDay": s.clock.day, "deadlineDay": op.startDay + (configs[0].get("maxDays", 45) if not configs.is_empty() else 45) + 1, "stageIdx": 0, "annoyance": 0, "merc": {"terms": terms, "initialEnemy": op.enemyStr if side == "actor" else Forces.strength(op.force, Forces.model_power(ctx)), "playerHeads": 0, "enemyPower": 0, "battles": 0, "attachedLoss": 0, "loans": {}}}
		s.contracts[id] = c; op.mercSlots.append({"contract": id, "side": side})
		var emitted: Dictionary = ctx.emit.call("ContractOffered", {"contract": id, "issuer": issuer, "node": c.target.place, "operation": op.id, "kind": "join", "side": side})
		if not Result.is_ok(emitted): return emitted
	return Result.success(null)

static func join_rejection(s: Dictionary, ctx: Dictionary, c: Dictionary) -> Dictionary:
	var op: Variant = Merc.join_operation(s, c)
	var terms: Dictionary = Merc.join_terms(ctx, c)
	if not Result.is_ok(terms): return terms
	if op == null or not ["muster", "march", "engage"].has(op.phase) or not s.factions.get(c.issuer, {}).get("alive", false): return Result.success("operation-unavailable")
	var def: Dictionary = ctx.world.require_def("operation", op.def)
	if not Result.is_ok(def): return def
	var template: Dictionary = ctx.world.require_def("contract", c.template)
	if not Result.is_ok(template): return template
	if s.factions[c.issuer].rep < max(template.value.requiresRep, def.value.get("merc", {}).get("minRep", 0)): return Result.success("join-reputation")
	var power: Dictionary = Merc.player_strength(s, ctx)
	if not Result.is_ok(power): return power
	var minimum: Dictionary = Cond.eval_ops_num(s, ctx, terms.value.minStrength)
	if not Result.is_ok(minimum): return minimum
	if power.value < minimum.value: return Result.success("join-strength")
	if s.flags.get("blacklist:" + c.issuer, 0) > s.clock.day: return Result.success("join-blacklist")
	var opponent: Variant = op.actor if c.get("side") == "target" else op.target.get("faction")
	for other: Dictionary in s.contracts.values():
		if other.id == c.id or not other.has("operation") or other.issuer != opponent or not ["active", "stage"].has(other.status): continue
		if terms.value.exclusive: return Result.success("join-exclusive")
		var other_terms: Dictionary = Merc.join_terms(ctx, other)
		if not Result.is_ok(other_terms): return other_terms
		if other_terms.value.exclusive: return Result.success("join-exclusive")
	return Result.success(null)

static func accept_join(s: Dictionary, ctx: Dictionary, c: Dictionary, ask: Variant = null) -> Dictionary:
	var rejected: Dictionary = join_rejection(s, ctx, c)
	if not Result.is_ok(rejected): return rejected
	if rejected.value != null: return {"ok": false, "error": rejected.value}
	if ask != null and ask != "": return {"ok": false, "error": "join-fixed-terms"}
	var op: Dictionary = Merc.join_operation(s, c)
	var cfg: Dictionary = Merc.merc_rules(ctx, c)
	if not Result.is_ok(cfg): return cfg
	c["status"] = "active"; c["paidAdvance"] = true
	var emitted: Dictionary = ctx.emit.call("ContractAccepted", {"contract": c.id, "operation": op.id, "kind": "join", "side": c.side})
	if not Result.is_ok(emitted): return emitted
	for other: Dictionary in s.contracts.values():
		if other.get("operation") == op.id and other.get("side") != c.side and other.status == "offered":
			other["status"] = "expired"; s.factions[other.issuer].memory.append({"day": s.clock.day, "kind": "refused-us", "ref": c.id})
			emitted = ctx.emit.call("ContractExpired", {"contract": other.id, "reason": "side-chosen"})
			if not Result.is_ok(emitted): return emitted
		if other.issuer == (op.actor if c.side == "target" else op.target.get("faction")) and other.get("merc", {}).has("droppedDay") and s.clock.day - other.merc.droppedDay <= cfg.value.betrayalDays and not other.merc.get("betrayed", false):
			var betrayed: Dictionary = Merc.betray(s, ctx, other, c.issuer, "switch-side")
			if not Result.is_ok(betrayed): return betrayed
	var lent: Dictionary = load("res://game/ops/war/merc_supply.gd").lend_mechs(s, ctx, c)
	if not Result.is_ok(lent): return lent
	var def: Dictionary = ctx.world.require_def("operation", op.def)
	if not Result.is_ok(def): return def
	if not def.value.get("covert", false):
		var diplomacy: Dictionary = Merc.join_diplomacy(s, ctx, c, op)
		if not Result.is_ok(diplomacy): return diplomacy
	return {"ok": true}

static func merc_daily(s: Dictionary, ctx: Dictionary) -> Dictionary:
	for key: String in s.flags.keys():
		if key.begins_with("blacklist:") and s.flags[key] <= s.clock.day: s.flags.erase(key)
	var contracts: Array = s.contracts.values(); Collation.stable_sort(contracts, _collation_24)
	for c: Dictionary in contracts:
		if c.has("operation") and c.status == "active":
			var supplied: Dictionary = load("res://game/ops/war/merc_supply.gd").supply_daily(s, ctx, c)
			if not Result.is_ok(supplied): return supplied
	return Result.success(null)

static func player_engages(s: Dictionary, ctx: Dictionary, op: Dictionary) -> Dictionary:
	if op.phase != "engage" or s.ship.has("path"): return Result.success(false)
	var c: Variant = null
	for slot: Dictionary in op.mercSlots:
		var contract: Dictionary = s.contracts[slot.contract]
		if contract.status == "active": c = contract; break
	if c == null or not Loc.same_region(s.ship.pos, Merc.join_force(s, c, op).pos): return Result.success(false)
	if s.has("pendingBattle"): return Result.success(s.pendingBattle.get("operation") == op.id)
	var identity: Dictionary = Ids.next_id(s, "sortie")
	if not Result.is_ok(identity): return identity
	var copied: Dictionary = Clone.clone_value(Merc.join_force(s, c, op).pos)
	if not Result.is_ok(copied): return copied
	var at: Dictionary = Loc.place_at(s, ctx, Merc.join_force(s, c, op).pos)
	if not Result.is_ok(at): return at
	var sortie: Dictionary = {"id": identity.value, "day": s.clock.day, "loc": copied.value, "place": at.value if at.value != null else Undefined.value(), "trigger": "operation", "operation": op.id, "contract": c.id, "rift": op.target.get("rift", Undefined.value()), "units": [], "supplies": {"airstrikeTickets": 0, "restraintRounds": 0, "shipOverhead": false}, "injected": []}
	var supplied: Dictionary = load("res://game/ops/war/merc_supply.gd").supply_battle(s, ctx, c, sortie)
	if not Result.is_ok(supplied): return supplied
	s["pendingBattle"] = sortie
	var emitted: Dictionary = ctx.emit.call("OperationEngaged", {"operation": op.id, "contract": c.id, "sortie": sortie.id, "player": 1})
	return Result.success(true) if Result.is_ok(emitted) else emitted


static func _collation_24(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.id, b.id) < 0
