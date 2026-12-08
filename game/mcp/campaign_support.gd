extends RefCounted
const Results = preload("res://game/mcp/result.gd")
const Text = preload("res://game/ops/text/index.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const View = preload("res://game/mcp/campaign_view.gd")

static func recording_battle(record: Dictionary, runner: Variant = null) -> Callable:
	var execute: Callable = runner if runner is Callable else preload("res://game/ops/sim/battle.gd").default_battle_runner
	return func(state: Dictionary, ctx: Dictionary, sortie: Dictionary) -> Dictionary:
		var outcome: Dictionary = execute.call(state, ctx, sortie)
		var battle := {"sortie": sortie.duplicate(true), "outcome": {"ok": true} if outcome.ok else {"ok": false, "error": outcome.error}, "rng": state.rng.duplicate(), "effectCounter": state.effectCounter}
		if outcome.ok and outcome.has("result"):
			var result: Dictionary = outcome.result.duplicate(true)
			for entry: Dictionary in result.units + result.persons:
				for pool: Dictionary in entry.state.pools.values():
					if pool.max == INF: pool["max"] = 9007199254740991
			battle["result"] = result
		record["battle"] = battle
		return outcome

static func battle_summary(record: Dictionary) -> Dictionary:
	var b: Dictionary = record.battle
	var r: Dictionary = b.result
	var units: Array = b.sortie.units.map(func(u: Dictionary) -> Variant: return u.mech)
	var people: Array = []
	for u: Dictionary in b.sortie.units: people.append_array(u.seats.values())
	return {"winner": r.get("winner", "none"), "outcome": "勝利" if r.get("winner") == "player" else "敗北" if r.get("winner") != null else "未分勝負", "rounds": r.rounds, "losses": {"mechs": r.units.filter(func(u: Dictionary) -> bool: return u.id in units and u.status in ["dead", "derelict-lost"]).map(func(u: Dictionary) -> Variant: return u.id), "persons": r.persons.filter(func(p: Dictionary) -> bool: return p.id in people and (p.status == "dead" or p.state.pools.get("hp", {}).get("cur") == 0)).map(func(p: Dictionary) -> Variant: return p.id)}}

static func available_ids(context: Dictionary, state: Dictionary, text: String) -> Array:
	var matched := RegEx.create_from_string("^\\S+").search(text.strip_edges())
	var word: String = matched.get_string() if matched != null else ""
	var verb := ""
	for definition: Dictionary in Text.VERBS:
		if definition.v == word or definition.zh == word: verb = definition.v; break
	var ids: Array = []
	var here := Loc.place_at(state, {"world":context.world}, state.ship.pos)
	if not here.ok: return ids
	if verb == "trade" or word in ["買", "賣"]:
		for market: Dictionary in context.world.all("market"):
			if market.place != here.value: continue
			ids.append(market.id)
			for list: Dictionary in market.lists:
				for item: Dictionary in list.items: ids.append(item.def)
		for component: Dictionary in state.inventory.components: ids.append(component.id)
	elif verb == "hire":
		for candidate: Dictionary in state.get("crew", {}).get("candidates", {}).values():
			if candidate.place == here.value: ids.append(candidate.id)
	elif word == "研" or verb == "queue":
		ids = context.world.all("research").map(func(r: Dictionary) -> String: return r.id)
	elif verb in ["sail", "explore"]:
		ids = preload("res://game/ops/world/places.gd").all_places(state, {"world":context.world}).map(func(n: Dictionary) -> String: return n.id)
		if verb == "sail": ids.append_array(preload("res://game/ops/world/fog.gd").known_actors(state).map(func(k: Dictionary) -> String: return k.actor.id))
	elif verb in ["board", "accept", "drop"]: ids = state.contracts.keys()
	elif verb == "go": ids = context.world.all("room").map(func(r: Dictionary) -> String: return r.id)
	else: ids = state.mechs.keys() + state.roster.persons.keys() + state.contracts.keys()
	var unique: Array = []
	for id: String in ids:
		if id not in unique: unique.append(id)
	return unique.slice(0, 10)

static func sortie_options(s: Dictionary, world: Variant) -> Array:
	var units: Array = []
	for id: Variant in s.hangar.bays:
		var mech: Dictionary = s.mechs.get(id, {})
		if mech.is_empty() or not (mech.seats.get("pilot") or mech.get("crew") == "ai"): continue
		var row := {"mech": mech.id, "seats": mech.seats.duplicate(), "controlMode": "pilot" if mech.seats.get("pilot") else mech.controlMode if mech.seats.values().any(func(p: Variant) -> bool: return p != null and p != "") else "scripted"}
		if mech.get("crew") == "ai": row["crew"] = "ai"
		units.append(row)
	if s.get("pendingBattle") != null:
		var selected: Array = s.pendingBattle.units if not s.pendingBattle.units.is_empty() else units
		var row := {"sortie": {"units": selected}, "label": "出戰"}
		if selected.is_empty(): row["disabled"] = "機庫沒有已派駕駛的機甲；先 assign"
		return [row]
	var here := Loc.place_at(s, {"world": world}, s.ship.pos)
	var options: Array = []
	if not here.ok: return options
	for c: Dictionary in s.contracts.values():
		if c.status not in ["active", "stage"] or c.target.place != here.value: continue
		var row := {"sortie": {"contract": c.id, "place": c.target.place, "loc": s.ship.pos.duplicate(true), "units": units}, "label": "出戰契約 %s（%s 台）" % [c.id, units.size()]}
		if units.is_empty(): row["disabled"] = "機庫沒有已派駕駛的機甲；先 assign"
		options.append(row)
	return options

static func actions(owner: Variant, context: Dictionary, session: Dictionary, args: Dictionary) -> Dictionary:
	if session.has("pending"):
		return Results.success("出戰進行中：戰鬥 %s" % session.pending.battle, {"id": session.id, "actions": [{"label": "回寫戰果（campaign_sortie_finish）", "tool": "campaign_sortie_finish", "args": {"id": session.id}}, {"label": "取消出戰（campaign_sortie_cancel）", "tool": "campaign_sortie_cancel", "args": {"id": session.id}}]})
	var rendered := Text.render(session.state, [], context.world, context.db)
	if not rendered.ok: return Results.failure(rendered.error)
	var actions: Array = []
	for action: Dictionary in rendered.value.actions:
		var row := {"label": action.label, "cmd": action.cmd}
		for key: String in ["key", "disabled"]:
			if action.has(key): row[key] = action[key]
		actions.append(row)
	for contract: Dictionary in session.state.contracts.values():
		if contract.status == "offered":
			var offered := {"label": "承接契約 " + contract.id, "cmd": {"v": "accept", "contract": contract.id}}
			if rendered.value.get("prompt") is Dictionary: offered["disabled"] = "要先 choose"
			actions.append(offered)
	for option: Dictionary in sortie_options(session.state, context.world):
		var preview: Dictionary = preload("res://game/mcp/campaign_sortie.gd").preview(owner, context, session, {"v": "sortie", "sortie": option.sortie})
		var auto := {"label": option.label + "（AI 自動結算）", "cmd": {"v": "sortie", "sortie": option.sortie}, "preview": preview}
		var manual := {"label": "互動" + option.label + "（campaign_sortie_begin）", "tool": "campaign_sortie_begin", "args": {"id": session.id, "sortie": option.sortie}, "preview": preview}
		if option.has("disabled"): auto["disabled"] = option.disabled; manual["disabled"] = option.disabled
		actions.append_array([auto, manual])
	var catalog: Dictionary = preload("res://game/mcp/campaign_catalog.gd").build(context, session.state)
	if not catalog.ok: return Results.failure(catalog.error)
	for group: String in ["market", "recruits", "research"]: actions.append_array(catalog.value[group])
	var data := {"id": session.id, "actions": actions, "catalog": catalog.value}
	if args.get("verbs", false): data["verbs"] = Text.VERBS.duplicate(true)
	return Results.success("\n".join(actions.map(func(a: Dictionary) -> String: return a.label)), data)
