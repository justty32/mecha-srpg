extends RefCounted
const Results = preload("res://game/mcp/result.gd")
const Commands = preload("res://game/ops/time/commands.gd")
const Sortie = preload("res://game/ops/sortie/index.gd")
const Actors = preload("res://game/ops/world/actors.gd")
const View = preload("res://game/mcp/campaign_view.gd")
const Canonical = preload("res://game/core/canonical_json.gd")

static func input(session: Dictionary, context: Dictionary, args: Dictionary) -> Dictionary:
	var sortie: Variant = args.get("sortie")
	if sortie == null:
		var options: Array = load("res://game/mcp/campaign_support.gd").sortie_options(session.state, context.world).filter(func(o: Dictionary) -> bool: return not o.has("disabled"))
		if options.size() != 1: return {"ok": false, "error": "有多個可出戰契約，請明給 sortie。" if options.size() > 1 else "沒有可出戰項目，請查看 campaign_actions 或明給 sortie。"}
		sortie = options[0].sortie
	return {"ok": true, "value": {"v": "sortie", "sortie": sortie.duplicate(true)}}

static func capture(context: Dictionary, session: Dictionary, cmd: Dictionary) -> Dictionary:
	var captured: Dictionary = {}
	var runner: Callable = func(state: Dictionary, ctx: Dictionary, sortie: Dictionary) -> Dictionary:
		var setup := Sortie.sortie_battle_setup(state, ctx, sortie)
		if not setup.ok: return setup
		captured["setup"] = setup
		captured["sortie"] = sortie.duplicate(true)
		return {"ok": false, "error": "mcp-deferred"}
	var output := Commands.apply_command(session.state, context.db, context.world, cmd, {"battle": runner, "releaseTransientCache": true})
	if not is_same(output.state, session.state): Actors.forget_state_cache(output.state, context.world)
	if not captured.has("setup"): return {"ok": false, "error": output.result.get("error", "無法建立戰場")}
	return {"ok": true, "value": captured}

static func preview(_owner: Variant, context: Dictionary, session: Dictionary, cmd: Dictionary) -> Dictionary:
	var captured := capture(context, session, cmd)
	if not captured.ok: return {"error": captured.error, "summary": "無法預覽：" + str(captured.error)}
	var setup: Dictionary = captured.value.setup
	var sc: Dictionary = setup.scenario
	var enemies: Array = []
	for u: Dictionary in sc.slots.get("enemy", {}).get("units", []):
		var id: String = u.get("monster", u.get("mech", ""))
		var monster: Variant = context.db.get_def("monster", id)
		var def: Variant = monster
		if def == null: def = context.db.get_def("frame", id)
		var unit_name: String = def.get("name", id) if def != null else id
		if monster != null and not monster.has("name"):
			var species: Variant = context.db.get_def("species", monster.species)
			if species != null: unit_name = species.name
		var grade: String = def.get("grade", u.get("grade", "未知")) if def != null else u.get("grade", "未知")
		var matches: Array = enemies.filter(func(e: Dictionary) -> bool: return e.id == id and e.grade == grade)
		if matches.is_empty(): enemies.append({"id": id, "name": unit_name, "grade": grade, "count": 1})
		else: matches[0]["count"] += 1
	var sortie: Dictionary = captured.value.sortie
	var map_name: String = View.name(context, session.state, sortie.place) if sortie.has("place") else "%s,%s" % [sortie.loc.cell.x, sortie.loc.cell.y]
	var map := {"id": sc.map, "name": map_name + "戰場", "width": sc.ops.map.width, "height": sc.ops.map.height}
	var objectives: Array = []
	for o: Dictionary in sc.objectives:
		if o["for"] != "player": continue
		var ids: Array = [o.params.get("unit")] + o.params.get("units", [])
		var target: String = "、".join(ids.filter(func(v: Variant) -> bool: return v is String))
		var text: String = {"eliminate":"殲滅敵軍","survive":"存活至第 %s 輪" % o.params.get("rounds", sc.rounds),"hold":"控制指定區域 %s 輪" % o.params.get("rounds", "指定"),"escort":"護送%s到出口" % (target if not target.is_empty() else "指定單位"),"capture":"捕獲%s" % (target if not target.is_empty() else "指定目標"),"reachExit":"%s到達出口" % (target if not target.is_empty() else "指定單位"),"killTarget":"擊毀%s" % (target if not target.is_empty() else "指定目標")}.get(o.kind, o.kind)
		objectives.append(text + "（" + ("達成獲勝" if o.onComplete == "win" else "達成戰敗" if o.onComplete == "lose" else "支線目標") + "）")
	var objective: String = "；".join(objectives) + "。"
	var summary := "%s %s×%s｜敵方：%s\n目標：%s 輪數上限 %s。" % [map.name, map.width, map.height, "、".join(enemies.map(func(e: Dictionary) -> String: return "%s %s級×%s" % [e.name, e.grade, e.count])), objective, sc.rounds]
	var rift_id: Variant = sortie.get("rift", session.state.contracts.get(sortie.get("contract", ""), {}).get("target", {}).get("rift", ""))
	var rift: Variant = session.state.rifts.get(rift_id)
	var rift_info: Variant = null
	if rift != null:
		var family: Variant = context.world.get_def("rift", rift.family)
		if family == null:
			for candidate: Dictionary in context.world.all("rift"):
				if candidate.family == rift.family: family = candidate; break
		var anchor_id: Variant = rift.get("anchor")
		if anchor_id == null and family != null: anchor_id = family.get("anchor")
		var anchor: Variant = context.db.get_def("monster", anchor_id if anchor_id != null else "")
		var anchor_name: Variant = anchor.get("name") if anchor != null else null
		if anchor != null and anchor_name == null:
			var species: Variant = context.db.get_def("species", anchor.species)
			if species != null: anchor_name = species.name
		rift_info = {"id":rift.id,"phase":rift.phase,"anchor":anchor_name,"anchorGrade":anchor.get("grade") if anchor != null else null}
		summary += "\n裂縫 %s；錨 %s（%s級）" % [rift.phase, anchor_name if anchor_name != null else "無", rift_info.anchorGrade if rift_info.anchorGrade != null else "無"]
	else: summary += "\n此出戰沒有關聯裂縫。"
	return {"map": map, "enemies": enemies, "objective": objective, "maxRounds": sc.rounds, "rift": rift_info, "summary": summary}

static func call_tool(owner: Variant, context: Dictionary, name: String, args: Dictionary, s: Dictionary) -> Dictionary:
	if name == "campaign_sortie_cancel":
		if not s.has("pending"): return Results.failure("沒有進行中的互動出戰。")
		var battle: String = s.pending.battle
		owner.hub.close(battle)
		s.erase("pending")
		return Results.success("已取消 %s；戰役 %s 狀態不變。" % [battle, s.id], {"id": s.id, "battle": battle, "cancelled": true})
	if name == "campaign_sortie_finish": return finish(owner, context, s)
	var cmd := input(s, context, args)
	if not cmd.ok: return Results.failure(cmd.error)
	if name == "campaign_sortie_preview":
		var info := preview(owner, context, s, cmd.value)
		return Results.failure(info.summary, {"error": info.error}) if info.has("error") else Results.success(info.summary, {"id": s.id, "preview": info})
	if s.has("pending"): return Results.failure("出戰進行中：先 campaign_sortie_finish 或 campaign_sortie_cancel")
	var captured := capture(context, s, cmd.value)
	if not captured.ok: return Results.failure(captured.error, {"error": captured.error})
	var setup: Dictionary = captured.value.setup
	var built: Dictionary = owner.hub.build(setup.sim, setup.seed, "player", args.get("spectate", false), args.get("autoAdvance", true))
	if not built.ok: return Results.failure(built.error)
	built.value["campaign"] = true
	if built.value.autoAdvance:
		var advanced: Dictionary = owner.hub.advance(built.value, "human", 9007199254740991)
		if not advanced.ok: built.value.view.close(); return Results.failure(advanced.error)
	var observed: Dictionary = owner.hub.register(built.value)
	var battle: String = observed.structuredContent.id
	s["pending"] = {"battle": battle, "cmd": cmd.value, "sortie": captured.value.sortie}
	var data: Dictionary = observed.structuredContent.duplicate(true)
	data.merge({"campaign": s.id, "battle": battle, "sortie": captured.value.sortie.duplicate(true)})
	return Results.success("戰役 %s 互動出戰：%s\n%s" % [s.id, battle, observed.content[0].text], data)

static func finish(owner: Variant, _context: Dictionary, s: Dictionary) -> Dictionary:
	if not s.has("pending"): return Results.failure("沒有進行中的互動出戰；已回寫的戰鬥不能再次 finish。")
	var pending: Dictionary = s.pending
	var found: Dictionary = owner.hub.get_battle(pending.battle)
	if not found.ok: return Results.failure("戰鬥 %s 已關閉；請 campaign_sortie_cancel 解除出戰。" % pending.battle)
	var b: Dictionary = found.value
	if b.get("applied", false): return Results.failure("此戰鬥已回寫，不能再次 finish。")
	if b.session.outcome() == null: return Results.failure("戰鬥尚未結束：第 %s 輪" % b.session.state.round)
	var result: Variant = b.session.result()
	if result == null: return Results.failure("戰果尚未產生。")
	if result is Dictionary and result.has("error"): return Results.failure(result.error)
	var runner: Callable = func(state: Dictionary, ctx: Dictionary, sortie: Dictionary) -> Dictionary:
		var left := Canonical.canonical_json(sortie)
		var right := Canonical.canonical_json(pending.sortie)
		if not left.ok or not right.ok or left.value != right.value: return {"ok": false, "error": "sortie-mismatch"}
		var valid := Sortie.validate_sortie(state, ctx, sortie)
		if not valid.ok: return valid
		var generated := Sortie.generate_scenario(state, ctx, sortie)
		if not generated.ok: return generated
		var copy: Dictionary = result.duplicate(true)
		copy["events"] = b.session.state.log.events.duplicate(true)
		for u: Dictionary in copy.units:
			if state.mechs.has(u.id) and sortie.units.any(func(own: Dictionary) -> bool: return own.mech == u.id and own.get("controlMode") == "instinct"): u.state["frame"] = state.mechs[u.id].frame
		var applied: Dictionary = load("res://game/ops/sortie/run.gd").apply_sortie_result(state, ctx, sortie, copy)
		return {"ok": true, "result": copy} if applied.ok else applied
	var output: Dictionary = owner.execute(s, pending.cmd, false, runner)
	if not output.get("isError", false): b["applied"] = true; s.erase("pending")
	return output
