extends RefCounted

const Result = preload("res://game/core/result.gd")
const Rng = preload("res://game/core/rng.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func stage_ctx(ctx: Dictionary, stage: int) -> Dictionary:
	var out: Dictionary = ctx.duplicate()
	out["emit"] = func(type: String, payload: Dictionary = {}) -> Dictionary:
		var values: Dictionary = payload.duplicate()
		values["stage"] = stage
		return ctx.emit.call(type, values)
	return out

static func offer_event(s: Dictionary, ctx: Dictionary, id: String) -> Dictionary:
	var found: Dictionary = ctx.world.require_def("event", id)
	if not Result.is_ok(found): return found
	var event: Dictionary = found.value
	var choices:=Clone.clone_value(event.choices)
	if not choices.ok: return choices
	s.pendingChoices.append({"event": event.id, "text": event.text, "choices": choices.value})
	var node: Dictionary = load("res://game/ops/war/loc.gd").place_at(s, ctx, s.ship.pos)
	if not Result.is_ok(node): return node
	var emitted: Dictionary = ctx.emit.call("EventOffered", {"event": event.id, "node": node.value if node.value != null else ""})
	if not Result.is_ok(emitted): return emitted
	return Result.success(null)

static func queued_events(s: Dictionary, ctx: Dictionary) -> Dictionary:
	while s.pendingChoices.is_empty() and not s.pendingEvents.is_empty():
		var offered := offer_event(s, ctx, s.pendingEvents.pop_front())
		if not Result.is_ok(offered): return offered
	return Result.success(null)

static func _events_daily4(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var named: Dictionary = load("res://game/ops/world/lords.gd").named_lords_daily4(s, ctx)
	if not Result.is_ok(named): return named
	var queued := queued_events(s, ctx)
	if not Result.is_ok(queued): return queued
	if not s.pendingChoices.is_empty(): return Result.success(null)
	var all: Array = ctx.world.all("event")
	var chained := {}
	for event: Dictionary in all:
		if event.get("next"): chained[event.next] = true
		for choice: Dictionary in event.choices:
			if choice.get("next"): chained[choice.next] = true
	var node_result: Dictionary = load("res://game/ops/war/loc.gd").place_at(s, ctx, s.ship.pos)
	if not Result.is_ok(node_result): return node_result
	var node: Variant = node_result.value
	var path: Dictionary = s.ship.get("path", {})
	var where := "lane" if path.get("lane") else "place" if node and path.is_empty() else "field"
	var scope := {"node": node if node != null else ""}
	var cards: Array = []
	var cond: Script = load("res://game/ops/content/cond.gd")
	for event: Dictionary in all:
		if chained.has(event.id) or not event.where in ["ship", where]: continue
		var valid: Dictionary = cond.eval_ops_cond(s, ctx, event.when, scope)
		if not Result.is_ok(valid): return valid
		if not valid.value: continue
		var weight: Dictionary = cond.eval_ops_num(s, ctx, event.weight, scope)
		if not Result.is_ok(weight): return weight
		if weight.value > 0: cards.append({"event": event, "weight": weight.value})
	if not cards.is_empty():
		var draw := Rng.pick_weighted(s.rng, cards, func(card: Dictionary) -> float: return card.weight)
		if not Result.is_ok(draw): return draw
		return offer_event(s, ctx, draw.value.event.id)
	return Result.success(null)

static func daily_summary(s: Dictionary, _ctx: Dictionary) -> Dictionary:
	var summary := {"cash":s.ledger.balances.cash,"debt":s.ledger.balances.debt,"persons":s.roster.persons.size(),"beasts":s.restraint.beasts.size(),"actors":s.actors.size(),"encounters":s.log.filter(func(e: Dictionary) -> bool: return e.type == "EncounterOffered").size(),"blighted":load("res://game/ops/world/blight.gd").blighted_cells(s),"rifts":s.rifts.values().filter(func(r: Dictionary) -> bool: return r.phase != "closed").size()}
	if s.has("operations"):
		summary["operations"] = s.operations.values().filter(func(o: Dictionary) -> bool: return not o.phase in ["done","failed","aborted"]).size()
		summary["war"] = s.get("relations",{}).values().filter(func(r: Dictionary) -> bool: return r.state == "war").size()
		summary["allied"] = s.get("relations",{}).values().filter(func(r: Dictionary) -> bool: return r.state == "allied").size()
		summary["released"] = s.get("models",{}).values().filter(func(m: Dictionary) -> bool: return m.has("releasedDay")).size()
		summary["joins"] = s.log.filter(func(e: Dictionary) -> bool: return e.type == "ContractAccepted" and e.payload.get("kind") == "join").size()
	return summary

static func _stages(s: Dictionary, ctx: Dictionary, tasks: Array) -> Dictionary:
	for task: Array in tasks:
		var output: Dictionary = load("res://game/ops/" + task[0] + ".gd").call(task[1], s, stage_ctx(ctx, task[2]))
		if not Result.is_ok(output): return output
	return Result.success(null)

static func _finish_day(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var stages := _stages(s, ctx, [["crew/index","ship_daily5",5],["crew/index","restraint_daily5",5],["crew/index","ledger_daily6",6],["contracts/index","contracts_daily7",7],["world/index","markets_daily7",7],["world/index","resupply_daily7",7],["crew/index","recruits_daily7",7],["crew/index","roster_daily7",7]])
	if not Result.is_ok(stages): return stages
	var has_pilot := false
	for p: Dictionary in s.roster.persons.values():
		if s.roster.dead.any(func(d: Dictionary) -> bool: return d.person == p.id) or p.pools.has("hp") and p.pools.hp.cur <= 0: continue
		var definition: Dictionary = ctx.db.require_def("person", p.def)
		if not Result.is_ok(definition): return definition
		if definition.value.kind == "soul" or definition.value.kind == "human" and s.roster.employment.get(p.id,{}).get("role") == "pilot": has_pilot = true
	var last := stage_ctx(ctx, 8)
	if not has_pilot and not s.log.any(func(e: Dictionary) -> bool: return e.type == "CampaignEnd"):
		var ended: Dictionary = last.emit.call("CampaignEnd", {"reason":"no-pilots"})
		if not Result.is_ok(ended): return ended
	s.erase("time")
	var emitted: Dictionary = last.emit.call("DaySummary", daily_summary(s, ctx))
	if not Result.is_ok(emitted): return emitted
	if ctx.get("onDay") is Callable:
		var callback: Variant=ctx.onDay.call(s)
		if callback is Dictionary and callback.get("ok")==false: return callback
	return Result.success(null)

static func tick(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var started := Time.get_ticks_msec()
	var output := _tick_daily(s, ctx)
	if ctx.get("onTick") is Callable: ctx.onTick.call(Time.get_ticks_msec() - started)
	return output

static func _tick_daily(s: Dictionary, ctx: Dictionary) -> Dictionary:
	if not s.pendingChoices.is_empty() or s.get("pendingBattle") or s.get("pendingEncounter"): return Result.success(null)
	if s.has("time"):
		if s.time.resume == 4:
			var events := _events_daily4(s, stage_ctx(ctx,4))
			if not Result.is_ok(events): return events
			s.time["resume"] = 5
		return _finish_day(s,ctx) if s.pendingChoices.is_empty() else Result.success(null)
	var calendar: Dictionary = ctx.world.require_def("calendar",s.calendar)
	if not Result.is_ok(calendar): return calendar
	var sky: Dictionary = load("res://game/ops/state/clock.gd").sky_at(s.clock.day+1,calendar.value,ctx.world.all("omen"))
	if not Result.is_ok(sky): return sky
	s["clock"] = sky.value.clock
	load("res://game/ops/state/omens.gd").sync_omen_flags(s.flags,sky.value.omens)
	s.flags["anchorable"] = 1 if s.clock.phase == "spring" else 0
	var emitted: Dictionary = stage_ctx(ctx,1).emit.call("DayStart",{"month":s.clock.month,"dom":s.clock.dom})
	if not Result.is_ok(emitted): return emitted
	var stages := _stages(s,ctx,[["world/index","world_daily2",2],["world/lords","named_lords_daily2",2],["contracts/index","contracts_daily2",2],["world/actors","actors_daily2c",2],["world/index","move_daily3",3],["world/actors","actors_daily3",3],["world/fog","refresh_fog",3]])
	if not Result.is_ok(stages): return stages
	if s.get("pendingEncounter"):
		s["time"] = {"resume":4}
		return Result.success(null)
	var events := _events_daily4(s,stage_ctx(ctx,4))
	if not Result.is_ok(events): return events
	s["time"] = {"resume":5}
	return _finish_day(s,ctx) if s.pendingChoices.is_empty() and not s.get("pendingBattle") else Result.success(null)

static func safe_integer(value: Variant) -> bool:
	return preload("res://game/core/number_text.gd").is_safe_integer(value)

static func advance_days(s: Dictionary, ctx: Dictionary, n: Variant) -> Dictionary:
	if not safe_integer(n) or n < 0 or not safe_integer(float(s.pendingTicks)+float(n)): return Result.failure("invalid-days")
	s["waitRemaining"] = s.get("waitRemaining",0) + n
	while s.pendingChoices.is_empty() and not s.get("pendingBattle") and not s.get("pendingEncounter") and (s.has("time") or s.waitRemaining > 0):
		if not s.has("time"):
			s["waitRemaining"] -= 1
			if s.ship.get("path"): s["pendingTicks"] = maxi(0,s.pendingTicks-1)
		var advanced := tick(s,ctx)
		if not Result.is_ok(advanced): return advanced
		if s.log.any(func(e: Dictionary) -> bool: return e.type == "CampaignEnd"):
			s["pendingTicks"] = 0
			s["waitRemaining"] = 0
			break
	if s.waitRemaining == 0: s.erase("waitRemaining")
	return Result.success(null)
