extends RefCounted

const Collation = preload("res://game/core/collation/collation.gd")
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Rng = preload("res://game/core/rng.gd")
const Grid = preload("res://game/ops/world/grid.gd")
const Places = preload("res://game/ops/world/places.gd")
const Move = preload("res://game/ops/world/move.gd")
const Blight = preload("res://game/ops/world/blight.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Events = preload("res://game/ops/state/events.gd")
const Ids = preload("res://game/ops/state/ids.gd")

static func actor_hostile(s: Dictionary, ctx: Dictionary, actor: Dictionary) -> bool:
	if actor.kind == "swarm": return true
	if actor.kind in ["caravan", "band"]: return actor.stance == "hostile"
	var relations: GDScript = load("res://game/ops/war/relations.gd")
	var faction: Variant = relations.faction_id(s, ctx, actor.faction); var player: Variant = relations.faction_id(s, ctx, "faction/migrant-crew")
	var rel: Variant = relations.relation(s, faction, player) if faction and player else null
	var rep: float = s.factions.get(faction, {}).get("rep", 0) if faction else 0
	if actor.kind == "patrol": return rep <= -30 or rel != null and rel.state == "war"
	return actor.stance == "hostile" or rep <= -30 or rel != null and rel.state in ["hostile", "war"]

static func estimate_ship_strength(s: Dictionary, ctx: Dictionary) -> Dictionary:
	return load("res://game/ops/world/ship_strength.gd").estimate(s, ctx)

static func settle_helpless_encounter(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var pending: Variant = s.get("pendingEncounter"); var battle: Variant = s.get("pendingBattle")
	if pending == null and (battle == null or battle.get("actors", []).is_empty() and battle.trigger not in ["ambush", "intercept"]): return Result.success(false)
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules): return rules
	var travel: Dictionary = rules.value.travel
	var fuel: float = maxf(0 if s.ship.hull.cur <= 0 else travel.fuelPerDay * 2, travel.retreatFuel) if pending != null else travel.retreatFuel
	if Move.available_fuel(s) >= fuel: return Result.success(false)
	var power := estimate_ship_strength(s, ctx)
	if not Result.is_ok(power): return power
	if power.value > 0: return Result.success(false)
	var actor: Variant = pending.actor if pending != null else battle.actors[0] if not battle.get("actors", []).is_empty() else null
	var amount: float = maxf(0, s.ledger.balances.cash) * rules.value.actors.plunder
	var payload := {"amount": amount, "loc": s.ship.pos}
	if actor != null: payload["actor"] = actor
	var event: Dictionary = ctx.emit.call("Plundered", payload)
	if not Result.is_ok(event): return event
	var posted := Ledger.post(s, ctx, {"account": "cash", "delta": -amount, "reason": "plunder", "ref": Events.event_ref(event.value)})
	if not Result.is_ok(posted): return posted
	s.erase("pendingEncounter"); s.erase("pendingBattle"); s.ship.erase("path"); s.ship["mpCarry"] = 0; s.ship["drifting"] = true; s.flags["lastPlunderDay"] = s.clock.day
	return Result.success(true)

static func actor_contact(ctx: Dictionary, actor: Dictionary) -> float:
	var def: Variant = ctx.world.get_def("actor", actor.get("def", "actor/%s" % actor.kind))
	return actor.get("contact", def.get("contact", 1) if def != null else 1)

static func in_ship_contact(s: Dictionary, ctx: Dictionary, actor: Dictionary) -> Dictionary:
	if actor.pos.map != s.ship.pos.map: return Result.success(false)
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules): return rules
	var moving := Move.ship_mover(s, ctx)
	if not Result.is_ok(moving): return moving
	return Result.success(Grid.chebyshev(actor.pos.cell, s.ship.pos.cell) <= maxf(rules.value.grid.contact[moving.value.layer], actor_contact(ctx, actor)))

static func check_actor_contacts(s: Dictionary, ctx: Dictionary, actor_id: String = "") -> Dictionary:
	var docked := Move.is_safely_docked(s, ctx)
	if not Result.is_ok(docked): return docked
	if docked.value or s.log.any(func(e: Dictionary) -> bool: return e.type == "CampaignEnd") or s.get("pendingEncounter") or s.get("pendingBattle") or not s.pendingChoices.is_empty() or s.ship.get("path", {}).get("lane"): return Result.success(null)
	for actor in s.actors.values():
		var contact := in_ship_contact(s, ctx, actor)
		if not Result.is_ok(contact): return contact
		if not contact.value: actor["flags"] = actor.flags.filter(func(f: String) -> bool: return f != "ship-contact")
	var actors: Array = [s.actors[actor_id]] if actor_id != "" and s.actors.has(actor_id) else [] if actor_id != "" else s.actors.values()
	if actor_id == "": Collation.stable_sort(actors, _collation_36)
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules): return rules
	for actor in actors:
		var contact := in_ship_contact(s, ctx, actor)
		if not Result.is_ok(contact): return contact
		if not contact.value: continue
		var entered: bool = "ship-contact" not in actor.flags
		if entered: actor.flags.append("ship-contact")
		var pursued: bool = s.ship.get("path", {}).get("to", {}).get("actor") == actor.id
		if actor.get("lastContactDay") == s.clock.day or not entered and not pursued: continue
		if not pursued and not actor_hostile(s, ctx, actor):
			if actor.get("lastSightedDay") != s.clock.day:
				actor["lastSightedDay"] = s.clock.day
				var e: Dictionary = ctx.emit.call("Sighted", {"actor": actor.id, "loc": actor.pos})
				if not Result.is_ok(e): return e
			continue
		if s.log.filter(func(e: Dictionary) -> bool: return e.day == s.clock.day and e.type == "EncounterOffered").size() >= rules.value.actors.maxEncountersPerDay: return Result.success(null)
		var def: Variant = ctx.world.get_def("actor", actor.get("def", "actor/%s" % actor.kind))
		var weights: Dictionary = def.get("aiChoice", {"fight": 1}) if def != null else {"fight": 1}; var choices: Array = []
		for choice in weights:
			if weights[choice] > 0 and (choice != "parley" or actor.kind != "swarm"): choices.append([choice, weights[choice]])
		var ai_choice := "fight"
		if not choices.is_empty():
			var picked := Rng.pick_weighted(s.rng, choices, func(e: Array) -> float: return e[1])
			if not Result.is_ok(picked): return picked
			ai_choice = picked.value[0]
		actor["lastContactDay"] = s.clock.day; actor["lastSeenByPlayer"] = s.clock.day; s.ship["mpCarry"] = 0
		var cloned := Clone.clone_value(s.ship.pos)
		if not Result.is_ok(cloned): return cloned
		s["pendingEncounter"] = {"actor": actor.id, "day": s.clock.day, "loc": cloned.value, "aiChoice": ai_choice, "initiator": "ship" if pursued else "actor"}
		var event: Dictionary = ctx.emit.call("EncounterOffered", {"actor": actor.id, "loc": s.ship.pos, "aiChoice": ai_choice})
		if not Result.is_ok(event): return event
		var helpless := settle_helpless_encounter(s, ctx)
		return Result.success(null) if Result.is_ok(helpless) else helpless
	return Result.success(null)

static func encounter_options(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var actor: Variant = s.actors.get(s.get("pendingEncounter", {}).get("actor", "")); var def: Variant = ctx.world.get_def("actor", actor.get("def", "actor/%s" % actor.kind)) if actor != null else null
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules): return rules
	var fuel: float = maxf(0 if s.ship.hull.cur <= 0 else rules.value.travel.fuelPerDay * 2, rules.value.travel.retreatFuel)
	var parley: Array = []
	for c in def.get("parley", []) if def != null else []:
		if not c.get("requires"): parley.append(c); continue
		var valid: Dictionary = load("res://game/ops/content/cond.gd").eval_ops_cond(s, ctx, c.requires, {"faction": actor.faction})
		if not Result.is_ok(valid): return valid
		if valid.value: parley.append(c)
	var options := [{"n": 1, "text": "迴避"}, {"n": 2, "text": "追擊／攔截"}, {"n": 3, "text": "交涉"}, {"n": 4, "text": "開打"}]
	if Move.available_fuel(s) < fuel: options[0]["disabled"] = "燃料不足"
	if s.get("pendingEncounter", {}).get("aiChoice") != "evade": options[1]["disabled"] = "對方沒有逃離"
	if actor != null and actor.kind == "swarm": options[2]["disabled"] = "裂獸無法交涉"
	elif parley.is_empty(): options[2]["disabled"] = "沒有可用的交涉選項"
	return Result.success(options)

static func speed_check(s: Dictionary, ctx: Dictionary, escaping: float, pursuing: float) -> Dictionary:
	var rules := Places.world_rules(ctx)
	if not Result.is_ok(rules): return rules
	var cfg: Dictionary = rules.value.actors
	if escaping >= pursuing * cfg.evadeSpeedRatio: return Result.success(true)
	var b := Blight.blight_at(s, ctx, s.ship.pos)
	if not Result.is_ok(b): return b
	var rolled := Rng.next_int(s.rng, 100)
	if not Result.is_ok(rolled): return rolled
	return Result.success(rolled.value < cfg.evadeBase + escaping - pursuing - (cfg.deepPenalty if b.value != null and b.value.depth in ["deep", "core"] else 0))

static func choose_encounter(s: Dictionary, ctx: Dictionary, choice: Variant) -> Dictionary:
	return load("res://game/ops/world/encounter_choice.gd").choose(s, ctx, choice)

static func settle_encounter_actors(s: Dictionary, ctx: Dictionary, sortie: Dictionary, result: Dictionary) -> Dictionary:
	return load("res://game/ops/world/encounter_settle.gd").run(s, ctx, sortie, result)


static func _collation_36(a: Dictionary, b: Dictionary) -> bool:
	return Collation.default_compare(a.id, b.id) < 0
