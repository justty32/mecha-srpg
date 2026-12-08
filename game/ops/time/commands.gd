extends RefCounted

const Result = preload("res://game/core/result.gd")
const Tick = preload("res://game/ops/time/tick.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Optional = preload("res://game/ops/sortie/outcome.gd")

static func _choose(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	if s.get("pendingEncounter"):
		var chosen: Dictionary = load("res://game/ops/world/encounter.gd").choose_encounter(s,ctx,cmd.choice)
		if chosen.ok and not s.get("pendingBattle") and s.pendingChoices.is_empty():
			var days := Tick.advance_days(s,ctx,chosen.get("days",0))
			if not Result.is_ok(days): return days
		return {"ok":true} if chosen.ok else chosen
	var index: Variant = cmd.choice - 1
	if not Tick.safe_integer(index) or s.pendingChoices.is_empty() or index < 0 or index >= s.pendingChoices[0].choices.size(): return Result.failure("invalid-choice")
	var prompt: Dictionary = s.pendingChoices[0]
	var choice: Dictionary = prompt.choices[index]
	var place: Dictionary = load("res://game/ops/war/loc.gd").place_at(s,ctx,s.ship.pos)
	if not Result.is_ok(place): return place
	var scope := {"node":place.value if place.value != null else ""}
	for key in ["person","faction"]:
		if prompt.get(key): scope[key] = prompt[key]
	if choice.get("requires"):
		var enabled: Dictionary = load("res://game/ops/content/cond.gd").eval_ops_cond(s,ctx,choice.requires,scope)
		if not Result.is_ok(enabled): return enabled
		if not enabled.value: return Result.failure("choice-disabled")
	if prompt.get("naming",{}).get("customChoice") == index: return Result.failure("name-required")
	var fourth := Tick.stage_ctx(ctx,4)
	var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effects(s,fourth,choice.effects,scope)
	if not Result.is_ok(applied): return applied
	if not applied.value: return Result.failure("effect-rejected")
	s.pendingChoices.pop_front()
	var payload := {"choice":cmd.choice}
	if prompt.get("event"): payload["event"] = prompt.event
	var emitted: Dictionary = fourth.emit.call("Chosen",payload)
	if not Result.is_ok(emitted): return emitted
	var event: Variant = ctx.world.get_def("event",prompt.event) if prompt.get("event") else null
	var next: Variant = choice.get("next")
	if next==null or Undefined.is_undefined(next): next=event.get("next") if event!=null else null
	if next:
		var offered := Tick.offer_event(s,fourth,next)
		if not Result.is_ok(offered): return offered
	var queued := Tick.queued_events(s,fourth)
	if not Result.is_ok(queued): return queued
	if s.pendingChoices.is_empty():
		var advanced := Tick.advance_days(s,ctx,0)
		if not Result.is_ok(advanced): return advanced
	return {"ok":true}

static func _text_command(s: Dictionary,ctx: Dictionary,cmd: Dictionary) -> Dictionary:
	var rooms: Script = load("res://game/ops/text/rooms.gd")
	if cmd.v == "go":
		var definition: Variant = rooms.room_definition(cmd.room,ctx.world)
		var room: Variant = definition.id.split("/")[-1] if definition != null else null
		var described: Dictionary = rooms.describe_room(rooms.current_room(s),s,ctx.world,ctx.db)
		if not Result.is_ok(described): return described
		if room == null or not room in described.value.exits: return Result.failure("no-exit")
		if not s.has("text"): s["text"] = {}
		s.text["room"] = room
		return {"ok":true}
	if cmd.v == "look":
		if not cmd.get("target") or rooms.room_definition(cmd.target,ctx.world) != null or s.roster.persons.has(cmd.target) or s.mechs.has(cmd.target) or s.contracts.has(cmd.target) or load("res://game/ops/world/places.gd").place_def(s,ctx,cmd.target) != null: return {"ok":true}
		return Result.failure("unknown-target")
	var person: Variant = s.roster.persons.get(cmd.who)
	if person == null: return Result.failure("unknown-person")
	if not cmd.who in s.ship.rooms.get(rooms.current_room(s),{}).get("persons",[]): return Result.failure("person-not-here")
	var topic: Variant = null
	for dialogue: Dictionary in ctx.world.all("dialogue"):
		if dialogue.person != person.def: continue
		for entry: Dictionary in dialogue.topics:
			if cmd.get("topic") and entry.topic != cmd.topic: continue
			var valid: Dictionary = load("res://game/ops/content/cond.gd").eval_ops_cond(s,ctx,entry.when,{"person":cmd.who})
			if not Result.is_ok(valid): return valid
			if valid.value:
				topic = entry
				break
		if topic != null: break
	if topic == null: return Result.failure("no-topic")
	var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effects(s,ctx,topic.get("effects",[]),{"person":cmd.who})
	if not Result.is_ok(applied): return applied
	if not applied.value: return Result.failure("effect-rejected")
	if not topic.get("choices",[]).is_empty():
		var choices:=Clone.clone_value(topic.choices)
		if not choices.ok: return choices
		s.pendingChoices.append({"text":"\n".join(topic.lines),"choices":choices.value,"person":cmd.who})
	var emitted: Dictionary = ctx.emit.call("Talked",{"person":cmd.who})
	return {"ok":true} if Result.is_ok(emitted) else emitted

static func _dispatch(s: Dictionary,ctx: Dictionary,cmd: Dictionary,opts: Dictionary) -> Dictionary:
	if cmd.v in ["drift","sortie"]:
		var settled: Dictionary = load("res://game/ops/world/encounter.gd").settle_helpless_encounter(s,ctx)
		if not Result.is_ok(settled): return settled
		if settled.value: return {"ok":true}
	if s.get("pendingEncounter") and not cmd.v in ["choose","look","save","load","help","map"]: return Result.failure("pending-choice")
	if not s.pendingChoices.is_empty() and not cmd.v in ["choose","wait","look","save","load","help"]: return Result.failure("pending-choice")
	if cmd.v == "wait":
		if not Tick.safe_integer(cmd.days) or cmd.days < 0 or not Tick.safe_integer(float(s.pendingTicks)+float(cmd.days)): return Result.failure("invalid-days")
		if cmd.days == 0 and (not s.has("time") or not s.pendingChoices.is_empty() or s.get("pendingEncounter") or s.get("pendingBattle")): return Result.failure("invalid-days")
		var advanced := Tick.advance_days(s,ctx,cmd.days)
		return {"ok":true} if Result.is_ok(advanced) else advanced
	if cmd.v == "choose": return _choose(s,ctx,cmd)
	var world_verbs := ["sail","map","dock","drift","trade","explore"]
	var contract_verbs := ["board","accept","drop"]
	var crew_verbs := ["assign","queue","reorder","accompany","hire","fire","wake","pay","devour"]
	if cmd.v in world_verbs: return load("res://game/ops/world/index.gd").call("cmd_"+cmd.v,s,ctx,cmd)
	if cmd.v in contract_verbs: return load("res://game/ops/contracts/index.gd").call("cmd_"+cmd.v,s,ctx,cmd)
	if cmd.v in crew_verbs: return load("res://game/ops/crew/index.gd").call("cmd_"+cmd.v,s,ctx,cmd)
	if cmd.v == "borrow": return load("res://game/ops/crew/debt.gd").cmd_borrow(s,ctx,cmd)
	if cmd.v in ["go","look","talk"]: return _text_command(s,ctx,cmd)
	if cmd.v == "sortie":
		if not opts.get("battle") is Callable: return Result.failure("no-battle-runner")
		var input: Dictionary = s.get("pendingBattle",{}).duplicate()
		input.merge(cmd.sortie,true)
		var id: Variant = Optional.nullish(input,"id")
		if id == null:
			var generated: Dictionary = load("res://game/ops/state/ids.gd").next_id(s,"sortie")
			if not Result.is_ok(generated): return generated
			id = generated.value
		var loc: Variant = Optional.nullish(input,"loc")
		if loc == null and Optional.nullish(input,"place"):
			var located: Dictionary = load("res://game/ops/war/loc.gd").place_loc(s,ctx,input.place)
			if not Result.is_ok(located): return located
			loc = located.value
		if loc == null:
			var position:=Clone.clone_value(s.ship.pos)
			if not position.ok: return position
			loc=position.value
		var place: Variant = Optional.nullish(input,"place")
		if place == null:
			var located: Dictionary = load("res://game/ops/war/loc.gd").place_at(s,ctx,s.ship.pos)
			if not Result.is_ok(located): return located
			place = located.value
		var sortie := {"id":id,"day":s.clock.day,"loc":loc,"trigger":Optional.nullish(input,"trigger","contract" if Optional.nullish(input,"contract") else "ambush"),"units":Optional.nullish(input,"units",[]),"supplies":Optional.nullish(input,"supplies",{"airstrikeTickets":0,"restraintRounds":0,"shipOverhead":s.ship.hull.cur>0}),"injected":Optional.nullish(input,"injected",[])}
		# 原JS物件總有此own-key；海上值為undefined，JSON/canonical才省略。
		sortie["place"] = place if place!=null else Undefined.value()
		for key in ["contract","rift","lordEncounter","operation","actors"]:
			if not Optional.nullish(input,key): continue
			if key=="lordEncounter":
				var encounter:=Clone.clone_value(input[key])
				if not encounter.ok: return encounter
				sortie[key]=encounter.value
			else: sortie[key]=input[key]
		if input.get("ambush"): sortie["ambush"] = true
		return opts.battle.call(s,ctx,sortie)
	if cmd.v == "save":
		var saved: Dictionary = ctx.emit.call("SaveRequested",{})
		return {"ok":true} if Result.is_ok(saved) else saved
	if cmd.v == "load":
		if not Tick.safe_integer(cmd.slot) or cmd.slot < 0: return Result.failure("invalid-slot")
		var loaded: Dictionary = ctx.emit.call("LoadRequested",{"slot":cmd.slot})
		return {"ok":true} if Result.is_ok(loaded) else loaded
	return {"ok":true}

static func apply_command(input: Dictionary, db: Variant, world: Variant, cmd: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var cloned:=Clone.clone_value(input)
	if not cloned.ok: return {"state":input,"events":[],"result":cloned}
	var state: Dictionary = cloned.value
	var ctx: Dictionary = load("res://game/ops/content/start.gd").create_ops_ctx(state,db,world)
	for key in ["onDay","onTick"]:
		if opts.has(key): ctx[key] = opts[key]
	var result := _dispatch(state,ctx,cmd,opts)
	if result.ok: return {"state":state,"events":state.log.slice(input.log.size()),"result":result}
	var release_transient: Variant=opts.get("releaseTransientCache",false)
	if release_transient is bool and release_transient:
		load("res://game/ops/world/actors.gd").forget_state_cache(state,world)
	var rollback:=Clone.clone_value(input)
	return {"state":rollback.value,"events":[],"result":result} if rollback.ok else {"state":input,"events":[],"result":rollback}
