extends RefCounted

const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Merc = preload("res://game/ops/war/merc.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Events = preload("res://game/ops/state/events.gd")

static func hp(mech: Dictionary) -> float:
	var value: float = 0
	for p: Dictionary in mech.parts.values():
		var part: float = 0
		for layer: Dictionary in p.layers: part += layer.hp
		value += part
	return value

static func lend_mechs(s: Dictionary, ctx: Dictionary, c: Dictionary) -> Dictionary:
	var terms: Dictionary = Merc.join_terms(ctx, c)
	if not Result.is_ok(terms): return terms
	var loan: Variant = terms.value.get("loan")
	if loan == null or Undefined.is_undefined(loan) or not ["full", "arsenal"].has(terms.value.supply) or not c.get("loans", []).is_empty(): return Result.success(null)
	var models: Array = []
	for id: String in loan.models:
		var model: Dictionary = ctx.world.require_def("model", id)
		if not Result.is_ok(model): return model
		if (["D", "C", "B"] if terms.value.supply == "arsenal" else ["D", "C"]).has(model.value.tier): models.append(model.value)
	var maximum: float = min(1, loan.max) if terms.value.supply == "full" else loan.max
	var i: int = 0
	while i < maximum and not models.is_empty():
		var bay: int = s.hangar.bays.find(null)
		if bay < 0: break
		var model: Dictionary = models[i % models.size()]
		var identity: Dictionary = Ids.next_id(s, "loan")
		if not Result.is_ok(identity): return identity
		var id: String = identity.value
		var created: Dictionary = load("res://game/ops/content/instantiate.gd").instantiate_mech(ctx.db, id, model.frame)
		if not Result.is_ok(created): return created
		var mech: Dictionary = created.value; mech["owner"] = "faction"; mech["loaned"] = c.id
		s.mechs[id] = mech; s.hangar.bays[bay] = id; s.inventory.mechs.append(id)
		if not c.has("loans"): c["loans"] = []
		c.loans.append(id); c.merc.loans[id] = {"model": model.id, "hp": hp(mech)}
		var emitted: Dictionary = ctx.emit.call("MechLoaned", {"contract": c.id, "mech": id, "model": model.id})
		if not Result.is_ok(emitted): return emitted
		i += 1
	return Result.success(null)

static func return_loans(s: Dictionary, ctx: Dictionary, c: Dictionary, ref: String) -> Dictionary:
	var losses: float = 0
	for id: String in c.get("loans", []):
		var record: Dictionary = c.merc.loans[id]
		var mech: Variant = s.mechs.get(id)
		var present: bool = mech != null and s.hangar.bays.has(id) and not record.get("lost", false)
		var model: Dictionary = ctx.world.require_def("model", record.model)
		if not Result.is_ok(model): return model
		var cfg: Dictionary = Merc.merc_rules(ctx, c)
		if not Result.is_ok(cfg): return cfg
		var price: float = model.value.cost * cfg.value.loanPrice
		var loss: float = price * max(0, 1 - hp(mech) / max(1, record.hp)) if present else price
		if loss != 0:
			losses += loss
			var posted: Dictionary = Ledger.post(s, ctx, {"account": "cash", "delta": -loss, "reason": "loan-loss", "ref": ref})
			if not Result.is_ok(posted): return posted
		if not present and not record.get("destroyed", false):
			var changed: Dictionary = Merc.rep(s, ctx, c.issuer, -20, "loan-loss")
			if not Result.is_ok(changed): return changed
		for p: Dictionary in s.roster.persons.values():
			if p.get("seat", {}).get("mech") == id: p.erase("seat")
		for e: Dictionary in s.roster.employment.values():
			if e.get("seat") == id: e.erase("seat")
		s.hangar["bays"] = s.hangar.bays.map(func(m: Variant) -> Variant: return null if m == id else m)
		s.hangar["dormant"] = s.hangar.dormant.filter(func(m: String) -> bool: return m != id)
		s.inventory["mechs"] = s.inventory.mechs.filter(func(m: String) -> bool: return m != id)
		s["jobs"] = s.jobs.filter(func(j: Dictionary) -> bool: return j.target != id)
		for component: Dictionary in s.inventory.components:
			if component.get("boundTo") == id: component.erase("boundTo")
		s.mechs.erase(id)
		var emitted: Dictionary = ctx.emit.call("MechReturned", {"contract": c.id, "mech": id, "loss": loss})
		if not Result.is_ok(emitted): return emitted
	return Result.success(losses)

static func supply_daily(s: Dictionary, ctx: Dictionary, c: Dictionary) -> Dictionary:
	if not c.has("merc") or c.get("settled", false) or c.merc.get("suppliedDay") == s.clock.day: return Result.success(null)
	var terms: Dictionary = Merc.join_terms(ctx, c)
	if not Result.is_ok(terms): return terms
	var tier: String = terms.value.supply
	c.merc["suppliedDay"] = s.clock.day
	if tier == "none": return Result.success(null)
	if tier == "field":
		if c.merc.get("medicalUntil") == s.clock.day: return load("res://game/ops/war/merc_heal.gd").heal(s, ctx, c, 1.5, false)
		return Result.success(null)
	var cfg: Dictionary = Merc.merc_rules(ctx, c)
	if not Result.is_ok(cfg): return cfg
	var base_hours: float = 0
	for j: Dictionary in ctx.world.all("job"):
		if j.get("technicianHours", 0) != 0: base_hours = j.technicianHours; break
	var hours: float = base_hours * cfg.value.technicianCount
	var work: float = 0
	for j: Dictionary in s.jobs: work += max(0, j.needHours - j.doneHours)
	var supplied_hours: float = max(hours, work) if tier == "arsenal" else hours
	var emitted: Dictionary = ctx.emit.call("AllySupplied", {"contract": c.id, "operation": c.operation, "tier": tier, "techHours": supplied_hours})
	if not Result.is_ok(emitted): return emitted
	var ref: String = Events.event_ref(emitted.value)
	s["techHours"] += supplied_hours
	var needed: float = 0
	for j: Dictionary in s.jobs:
		if not j.paid: needed += j.materials.get("stock:scrap", 0)
	var scrap: float = needed if tier == "arsenal" else min(cfg.value.scrapLimit, needed)
	if scrap > 0:
		var posted: Dictionary = Ledger.post(s, ctx, {"account": "stock:scrap", "delta": scrap, "reason": "faction-supply", "ref": ref})
		if not Result.is_ok(posted): return posted
	return load("res://game/ops/war/merc_heal.gd").heal(s, ctx, c, 2, true)

static func supply_battle(s: Dictionary, ctx: Dictionary, c: Dictionary, sortie: Dictionary) -> Dictionary:
	var terms: Dictionary = Merc.join_terms(ctx, c)
	if not Result.is_ok(terms): return terms
	var tier: String = terms.value.supply
	if tier == "none": return Result.success(null)
	var emitted: Dictionary = ctx.emit.call("AllySupplied", {"contract": c.id, "operation": c.operation, "tier": tier, "sortie": sortie.id})
	if not Result.is_ok(emitted): return emitted
	var ref: String = Events.event_ref(emitted.value)
	for id: Variant in s.hangar.bays:
		if id == null or id == "" or not s.mechs.has(id): continue
		for pool: String in s.mechs[id].pools:
			if not pool.begins_with("ammo"): continue
			var value: Dictionary = s.mechs[id].pools[pool]
			var amount: float = max(0, value.max - value.cur)
			if amount == 0: continue
			for delta: float in [amount, -amount]:
				var posted: Dictionary = Ledger.post(s, ctx, {"account": "stock:" + pool, "delta": delta, "reason": "faction-supply", "ref": ref})
				if not Result.is_ok(posted): return posted
			value["cur"] = value.max
			emitted = ctx.emit.call("Resupplied", {"mech": id, "pool": pool, "amount": amount, "reason": "faction-supply", "ref": ref})
			if not Result.is_ok(emitted): return emitted
	if tier == "arsenal":
		var cfg: Dictionary = Merc.merc_rules(ctx, c)
		if not Result.is_ok(cfg): return cfg
		var rounds: float = max(0, cfg.value.restraintRounds - s.inventory.tickets.restraint)
		if rounds != 0:
			for delta: float in [rounds, -rounds]:
				var posted: Dictionary = Ledger.post(s, ctx, {"account": "stock:restraint", "delta": delta, "reason": "faction-supply", "ref": ref})
				if not Result.is_ok(posted): return posted
			s.inventory.tickets["restraint"] += rounds
		cfg = Merc.merc_rules(ctx, c)
		if not Result.is_ok(cfg): return cfg
		var effect: String = cfg.value.get("briefing", "")
		if effect != "":
			for id: String in s.roster.persons: sortie.injected.append({"target": "person", "id": id, "effect": effect})
	return Result.success(null)
