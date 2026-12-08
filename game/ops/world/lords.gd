extends RefCounted
const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Rng = preload("res://game/core/rng.gd")
const Clock = preload("res://game/ops/state/clock.gd")
const Ids = preload("res://game/ops/state/ids.gd")
const NumberText = preload("res://game/core/number_text.gd")
const GRADES := ["D", "C", "B", "A", "S", "SS", "SSS"]

static func lord_scripts(ctx: Dictionary) -> Array:
	var result: Array = []
	for a in ctx.world.all("action"):
		if a.get("lordScript"): result.append(a.lordScript)
	return result

static func northward_candidates(ctx: Dictionary, script: Dictionary, cal: Dictionary, start_day: int = 0) -> Dictionary:
	var lo: Variant = script.windowMonths[0]; var hi: Variant = script.windowMonths[1]
	if not NumberText.is_safe_integer(lo) or not NumberText.is_safe_integer(hi) or lo < 0 or hi < lo or hi > 240: return Result.success([])
	var result: Array = []; var prior := false
	for day in range(start_day + 1, int((hi + 1) * cal.daysPerMonth)):
		var sky := Clock.sky_at(day, cal, ctx.world.all("omen"))
		if not Result.is_ok(sky): return sky
		if sky.value.clock.month >= lo and sky.value.clock.tide >= script.minTide and prior: result.append(day)
		if sky.value.clock.tide >= script.minTide: prior = true
	return Result.success(result)

static func init_named_lords(s: Dictionary, ctx: Dictionary, start_id: String, seed: Variant) -> Dictionary:
	for script in lord_scripts(ctx):
		if start_id not in script.startIds: continue
		var cal: Dictionary = ctx.world.require_def("calendar", s.calendar)
		if not Result.is_ok(cal): return cal
		var candidates := northward_candidates(ctx, script, cal.value, s.clock.day)
		if not Result.is_ok(candidates): return candidates
		if candidates.value.is_empty(): return Result.failure("empty named lord tide candidates")
		var rng := Rng.create_rng(seed)
		if not Result.is_ok(rng): return rng
		var selected := Rng.next_int(rng.value, candidates.value.size())
		if not Result.is_ok(selected): return selected
		if not s.has("namedLords"): s["namedLords"] = {}
		var cloned := Clone.clone_value(script.route[0].loc)
		if not Result.is_ok(cloned): return cloned
		s.namedLords[script.lord] = {"loc": cloned.value, "heading": "none", "sinceDay": s.clock.day, "status": "present", "northwardDay": candidates.value[selected.value], "routeIndex": 0, "moved": false, "visited": [0], "gate": "unseen", "captured": false, "battleFinished": false}
	return Result.success(null)

static func lord_trace(s: Dictionary, ctx: Dictionary) -> Array:
	var result: Array = []
	for script in lord_scripts(ctx):
		var lord: Variant = s.get("namedLords", {}).get(script.lord)
		if lord != null: result.append({"lord": script.lord, "text": script.trace[lord.status], "sinceDay": lord.sinceDay, "status": lord.status})
	return result

static func shift_blight(s: Dictionary, ctx: Dictionary, effect: Dictionary) -> Dictionary:
	return load("res://game/ops/world/lord_blight.gd").shift(s, ctx, effect)

static func route_grades(s: Dictionary, script: Variant, loc: Dictionary, grades: Array, source_rift: String = "") -> Array:
	if script == null: return grades
	var lord: Variant = s.get("namedLords", {}).get(script.lord)
	if source_rift != "" and lord != null and lord.get("northRift") == source_rift and lord.get("northBranch") == "raised": return grades
	if lord == null or not lord.get("routeBoosts", []).any(func(b: Dictionary) -> bool: return b.day == s.clock.day and b.map == loc.map and b.region == loc.region): return grades
	var top := -1
	for grade in grades: top = maxi(top, GRADES.find(grade))
	return GRADES.slice(0, mini(GRADES.find(script.gradeCap), top + int(script.routeDelta)) + 1)

static func _trace_changed(ctx: Dictionary, script: Dictionary, lord: Dictionary) -> Dictionary:
	var e: Dictionary = ctx.emit.call("WanchaoTrace", {"lord": script.lord, "text": script.trace[lord.status]})
	return Result.success(null) if Result.is_ok(e) else e

static func named_lords_daily2(s: Dictionary, ctx: Dictionary) -> Dictionary:
	for script in lord_scripts(ctx):
		var lord: Variant = s.get("namedLords", {}).get(script.lord)
		if lord == null: continue
		if not lord.moved and s.clock.day == lord.northwardDay:
			lord["routeBoosts"] = []
			for index in script.route.size():
				var stop: Dictionary = script.route[index]
				var cloned := Clone.clone_value(stop.loc)
				if not Result.is_ok(cloned): return cloned
				lord["loc"] = cloned.value; lord["routeIndex"] = index
				if index not in lord.visited: lord.visited.append(index)
				lord["sinceDay"] = s.clock.day; lord["heading"] = "north"
				if not lord.routeBoosts.any(func(b: Dictionary) -> bool: return b.map == stop.loc.map and b.region == stop.loc.region): lord.routeBoosts.append({"map": stop.loc.map, "region": stop.loc.region, "day": s.clock.day, "delta": script.routeDelta})
				var e: Dictionary = ctx.emit.call("WanchaoRoute", {"lord": script.lord, "index": index, "loc": stop.loc})
				if not Result.is_ok(e): return e
			var distance := func(r: Dictionary) -> float: return absf(r.at.cell.x - script.branchRiftAt.x) + absf(r.at.cell.y - script.branchRiftAt.y)
			var candidates: Array = s.rifts.values().filter(func(r: Dictionary) -> bool: return r.at.map == lord.loc.map and r.phase not in ["sealed", "receding", "closed"] and distance.call(r) <= script.branchRadius)
			candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return distance.call(a) < distance.call(b) or distance.call(a) == distance.call(b) and a.id < b.id)
			var rift: Variant = candidates[0] if not candidates.is_empty() else null
			lord["northBranch"] = "raised" if rift != null else "passed"
			if rift != null:
				rift["width"] = GRADES[mini(GRADES.find(script.gradeCap), GRADES.find(rift.width) + 1)]; lord["northRift"] = rift.id
			var shifted := shift_blight(s, ctx, script.blight)
			if not Result.is_ok(shifted): return shifted
			if not shifted.value: return Result.failure("invalid north coast blight shift")
			lord["moved"] = true; lord["status"] = "northward"
			var trace := _trace_changed(ctx, script, lord)
			if not Result.is_ok(trace): return trace
			var event: Dictionary = ctx.emit.call("WanchaoNorthward", {"lord": script.lord, "northBranch": lord.northBranch})
			if not Result.is_ok(event): return event
			for type in script.news:
				if type == "WanchaoSeventhNews" and not s.patches.has("event:%s" % script.blight.area): continue
				var e: Dictionary = ctx.emit.call(type, {"lord": script.lord})
				if not Result.is_ok(e): return e
			var contracts := Clone.clone_value(script.contracts)
			if not Result.is_ok(contracts): return contracts
			s.pendingContracts.append_array(contracts.value)
		if lord.status == "northward" and s.clock.day > lord.northwardDay + script.observationDays:
			lord["status"] = "gone"; lord["sinceDay"] = s.clock.day
			var trace := _trace_changed(ctx, script, lord)
			if not Result.is_ok(trace): return trace
			var scout: Variant = script.contracts[0].get("template") if not script.contracts.is_empty() else null
			for c in s.contracts.values():
				if c.template == scout and c.status == "offered":
					c["status"] = "expired"; c["settled"] = true
					var e: Dictionary = ctx.emit.call("ContractExpired", {"contract": c.id})
					if not Result.is_ok(e): return e
	return Result.success(null)

static func in_lord_bay(s: Dictionary, script: Dictionary) -> bool:
	return s.ship.pos.map == script.gate.map and s.ship.pos.region in script.gate.allowedRegions

static func named_lords_daily4(s: Dictionary, ctx: Dictionary) -> Dictionary:
	if not s.pendingChoices.is_empty() or s.get("pendingBattle"): return Result.success(null)
	for script in lord_scripts(ctx):
		var lord: Variant = s.get("namedLords", {}).get(script.lord)
		if lord == null: continue
		var gate: Dictionary = script.gate
		if lord.gate == "unseen" and (s.clock.month > gate.month or s.clock.month == gate.month and s.clock.dom > gate.dom): lord["gate"] = "closed"
		if lord.gate == "unseen" and s.clock.month == gate.month and s.clock.dom == gate.dom and s.flags.get("omen:%s" % gate.omen.get_slice("/", gate.omen.get_slice_count("/") - 1)):
			if not in_lord_bay(s, script): lord["gate"] = "closed"; continue
			lord["gate"] = "offered"; lord["gateDay"] = s.clock.day
			var cloned := Clone.clone_value(gate.choices)
			if not Result.is_ok(cloned): return cloned
			s.pendingChoices.append({"text": gate.text, "choices": cloned.value})
			var e: Dictionary = ctx.emit.call("WanchaoGateOffered", {"lord": script.lord})
			return Result.success(null) if Result.is_ok(e) else e
		if not lord.moved or s.clock.day > lord.northwardDay + script.observationDays: continue
		for index in script.routePrompts.size():
			var prompt: Dictionary = script.routePrompts[index]; var flag: String = "lordPrompt:%s:%s" % [script.lord, index]
			if s.flags.get(flag) or s.ship.pos.map != lord.loc.map or s.ship.pos.region not in prompt.regions: continue
			if index == 1 and not s.flags.get("blightShift:%s" % script.blight.area): continue
			s.flags[flag] = 1
			var cloned := Clone.clone_value(prompt.choices)
			if not Result.is_ok(cloned): return cloned
			s.pendingChoices.append({"text": prompt.text, "choices": cloned.value}); return Result.success(null)
	return Result.success(null)

static func apply_lord_choice(s: Dictionary, ctx: Dictionary, input: Dictionary) -> Dictionary:
	var script: Variant = null
	for c in lord_scripts(ctx):
		if c.lord == input.lord: script = c; break
	var lord: Variant = s.get("namedLords", {}).get(input.lord)
	if script == null or lord == null: return Result.success(false)
	if input.choice == "inquire":
		if not lord.moved or not lord.get("northBranch"): return Result.success(false)
		var e: Dictionary = ctx.emit.call("WanchaoBranchRaised" if lord.northBranch == "raised" else "WanchaoBranchPassed", {"lord": script.lord})
		return Result.success(true) if Result.is_ok(e) else e
	if lord.gate != "offered" or lord.get("gateDay") != s.clock.day or s.clock.month != script.gate.month or s.clock.dom != script.gate.dom or not in_lord_bay(s, script) or s.get("pendingBattle") or lord.battleFinished: return Result.success(false)
	if input.choice == "decline":
		lord["gate"] = "closed"; lord["status"] = "gone"; lord["sinceDay"] = s.clock.day
		var e: Dictionary = ctx.emit.call("WanchaoGateDeclined", {"lord": script.lord})
		return Result.success(true) if Result.is_ok(e) else e
	if input.choice != "accept": return Result.success(false)
	var id := Ids.next_id(s, "sortie")
	if not Result.is_ok(id): return id
	var loc: Dictionary = load("res://game/ops/war/loc.gd").place_loc(s, ctx, script.gate.place)
	if not Result.is_ok(loc): return loc
	lord["gate"] = "accepted"; lord["gateSortie"] = id.value
	s["pendingBattle"] = {"id": id.value, "day": s.clock.day, "trigger": "defend", "lordEncounter": {"lord": script.lord, "beat": "gate"}, "place": script.gate.place, "loc": loc.value, "units": [], "supplies": {"airstrikeTickets": 0, "restraintRounds": 0, "shipOverhead": false}, "injected": []}
	return Result.success(true)
