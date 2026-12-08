extends RefCounted
const Text = preload("res://game/ops/text/index.gd")
const Commands = preload("res://game/ops/time/commands.gd")
const Actors = preload("res://game/ops/world/actors.gd")
const Places = preload("res://game/ops/world/places.gd")
const Move = preload("res://game/ops/world/move.gd")
const Formation = preload("res://game/ui/ops/formation.gd")
const Labels = preload("res://game/ui/ops/labels.gd")
const TABS: Array = ["ship","world","contracts","roster","mechs","ledger","market","calendar"]
const TITLES: Array = ["船艙","世界圖","契約","名冊","機體","帳本","市場","蝕曆"]

static func button(c: RefCounted, title: String, cmd: Dictionary, disabled: String = "") -> Dictionary:
	# 預覽不執行日循環/戰鬥，其他交易使用正式 rollback 複本並釋快取。
	var reason: String = disabled
	# 原snapshot.ts最終鎖優先於既有reason；choice仍走真正預覽（含name-required）。
	if not c._state.pendingChoices.is_empty() and cmd.v != "choose": reason = "先回應事件"
	if reason.is_empty() and not cmd.v in ["wait","sortie"]:
		var trial: Dictionary = Commands.apply_command(c._state,c.db,c.world,cmd,{"releaseTransientCache":true})
		if not trial.result.ok: reason = Labels.rejection(str(trial.result.error))
		if not is_same(trial.state,c._state): Actors.forget_state_cache(trial.state,c.world)
	return {"id":title+str(cmd),"label":title,"action":{"type":"cmd","cmd":cmd},"disabled":reason}

static func name(c: RefCounted, id: Variant) -> String:
	if id == null: return "無"
	var key: String = str(id)
	if not c._state.roster.names.get(key,[]).is_empty(): return Text.entity_name(key,c._state,c.world)
	var person: Variant = c._state.roster.persons.get(key)
	var mech: Variant = c._state.mechs.get(key)
	if person != null: return str(c.db.get_def("person",person.def).name)
	if mech != null: return str(c.db.get_def("frame",mech.frame).name)
	for kind: String in ["person","frame","component","faction","species","monster"]:
		var def: Variant = c.db.get_def(kind,key)
		if def != null and def.has("name"): return str(def.name)
	return Labels.label(Text.entity_name(key,c._state,c.world))

static func open_button(c: RefCounted, contract: String = "") -> Dictionary:
	# 原snapshot.ts優先鎖住非選項按鈕；modal期間不建立不可用的編成預覽。
	if not c._state.pendingChoices.is_empty():
		return {"id":"sortie:"+contract,"label":"出戰編成","action":{"type":"sortieOpen","contract":contract},"disabled":"先回應事件"}
	var draft: Dictionary = Formation.draft(c._state,c._ctx(),contract)
	var checker: Callable = func(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary:
		var error: String = Formation.error(s,ctx,sortie)
		return {"ok":true} if error.is_empty() else {"ok":false,"error":error}
	var trial: Dictionary = Commands.apply_command(c._state,c.db,c.world,{"v":"sortie","sortie":draft},{"battle":checker,"releaseTransientCache":true})
	if not is_same(trial.state,c._state): Actors.forget_state_cache(trial.state,c.world)
	var reason: String = "" if trial.result.ok else str(trial.result.error)
	return {"id":"sortie:"+contract,"label":"出戰編成","action":{"type":"sortieOpen","contract":contract},"disabled":Labels.ERRORS.get(reason,reason)}

static func build(c: RefCounted) -> Dictionary:
	var s: Dictionary = c._state; var ctx: Dictionary = c._ctx()
	var rendered: Dictionary = Text.render(s,[],c.world,c.db)
	if not rendered.ok: return {"error":str(rendered.error),"tab":c.ui.tab,"rows":[],"roomButtons":[]}
	var screen: Dictionary = rendered.value
	var here: Dictionary = load("res://game/ops/war/loc.gd").place_at(s,ctx,s.ship.pos)
	var docked: Dictionary = Move.is_docked(s,ctx); var safe: Dictionary = Move.is_safely_docked(s,ctx)
	var out: Dictionary = {"tab":c.ui.tab,"tabs":[],"room":screen.room,"roomButtons":screen.actions,"rows":[],"message":c.ui.message,"report":c.ui.report,"draft":{},"help":c.ui.help,"prompt":screen.get("prompt",{}),"logFilter":c.ui.logFilter,"logFilters":Text.OPS_LOG_FILTERS,"log":Text.events_log(Text.filter_log_events(s.log,s,c.ui.logFilter,c.world),s,c.world,200),"header":{"date":"第 %d 蝕月 · 第 %d 日" % [s.clock.month+1,s.clock.dom],"location":"航行中" if s.ship.get("path") else name(c,here.get("value")),"cash":s.ledger.balances.cash,"debt":s.ledger.balances.debt,"fuel":s.ship.fuel,"hull":s.ship.hull,"pressure":s.pressure,"unsafe":docked.get("value",false) and not safe.get("value",false)},"detail":{},"ended":c.ended()}
	for i: int in TABS.size(): out.tabs.append({"id":TABS[i],"label":TITLES[i],"active":TABS[i] == c.ui.tab})
	var sortie_key: String = "genericSortie:"+str(c.ui.contract)
	if not c.row_cache.has(sortie_key): c.row_cache[sortie_key] = open_button(c,c.ui.contract)
	out["sortieButton"] = c.row_cache[sortie_key]
	out.header["route"] = null; out.header["docked"] = docked.get("value",false)
	if s.ship.get("path"):
		var to: Dictionary = s.ship.path.to
		var target: String = name(c,to.place) if to.has("place") else name(c,to.actor) if to.has("actor") else "%s,%s" % [to.get("cell",{}).get("x","?"),to.get("cell",{}).get("y","?")]
		var remaining: Variant = load("res://game/ui/ops/travel.gd").remaining(s,ctx)
		out.header.route = {"to":target,"daysLeft":remaining if remaining != null else s.pendingTicks}
		out.header.location = "航向 %s · 約 %s 天" % [target,out.header.route.daysLeft]
	elif out.header.docked: out.header.location += "（停泊）"
	elif s.ship.drifting: out.header.location += "（懸停）"
	if s.get("pendingBattle") != null and str(out.message).is_empty(): out.message = "待命戰鬥：請先開啟出戰編成。"
	if not s.pendingChoices.is_empty() and s.pendingChoices[0].has("naming"): out.prompt["naming"] = true
	if c.ui.tab != "world" and c.row_cache.has(c.ui.tab): out.rows = c.row_cache[c.ui.tab]
	else:
		match c.ui.tab:
			"ship":
				out.rows.append({"id":"room","title":screen.room.title,"lines":screen.room.desc,"buttons":screen.actions.map(func(a: Dictionary) -> Dictionary: return {"id":a.id,"label":a.label,"action":{"type":"cmd","cmd":a.cmd},"disabled":a.get("disabled","")})})
				for j: Dictionary in s.jobs: out.rows.append({"id":j.id,"title":"%s · %s" % [j.kind,name(c,j.target)],"lines":["工時 %s / %s" % [j.doneHours,j.needHours]],"buttons":[button(c,"移至最前",{"v":"reorder","job":j.id,"priority":0})]})
				for id: String in s.research:
					if not s.research[id].done: out.rows.append({"id":"research:"+id,"title":"研究 · "+name(c,id),"lines":["工時 %s" % s.research[id].hoursDone],"buttons":[button(c,"排入研究",{"v":"queue","job":{"kind":"research","target":id}})]})
			"contracts":
				var contracts: Array = s.contracts.values().duplicate()
				contracts.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
					var rank_a: int = 0 if a.status in ["active","stage"] else 1 if a.status == "offered" else 2
					var rank_b: int = 0 if b.status in ["active","stage"] else 1 if b.status == "offered" else 2
					return rank_a < rank_b if rank_a != rank_b else a.deadlineDay < b.deadlineDay if a.deadlineDay != b.deadlineDay else a.id < b.id)
				for contract: Dictionary in contracts:
					var definition: Variant = c.world.get_def("contract",contract.template)
					var buttons: Array = [button(c,"接約",{"v":"accept","contract":contract.id}),button(c,"放棄",{"v":"drop","contract":contract.id}),button(c,"航向目標",{"v":"sail","to":contract.target.place})]
					for ask: String in ["total","advance","perHead"]: buttons.append(button(c,{"total":"談總價","advance":"談預付","perHead":"談按頭"}[ask],{"v":"accept","contract":contract.id,"ask":ask}))
					buttons.append(open_button(c,contract.id))
					out.rows.append({"id":contract.id,"title":definition.get("name",contract.id) if definition != null else contract.id,"lines":["%s · %s · 到期第 %d 日" % [contract.status,name(c,contract.target.place),contract.deadlineDay],definition.get("text","") if definition != null else "","報酬 %s · 預付 %s" % [contract.terms.get("total",0),contract.terms.get("advance",0)]],"buttons":buttons,"history":not contract.status in ["offered","active","stage"]})
				if contracts.is_empty(): out.rows.append({"id":"empty","title":"目前沒有契約","lines":["推進一天，等候艦橋收到新的委託。"],"buttons":[{"id":"next","label":"推進一天","action":{"type":"advance","until":"day"},"disabled":""}]})
			"roster", "mechs", "ledger", "market", "calendar": out.rows = load("res://game/ui/ops/details.gd").rows(c,c.ui.tab)
			"world": out["world"] = load("res://game/ui/ops/world.gd").build(c)
		if c.ui.tab != "world": c.row_cache[c.ui.tab] = out.rows
	if not c.ui.draft.is_empty():
		out.draft = {"error":Formation.error(s,ctx,c.ui.draft),"units":[],"title":"出戰編成"}
		for id: String in Formation.candidates(s):
			var selected: Dictionary = {}
			for u: Dictionary in c.ui.draft.units:
				if u.mech == id: selected = u
			var used: Array = []
			for u: Dictionary in c.ui.draft.units: used.append_array(u.seats.values())
			var preview: Dictionary = selected if not selected.is_empty() else Formation.unit(s,ctx,id,used)
			var choices: Array = []
			for seat: Dictionary in Formation.seats(s,ctx,id): choices.append({"id":seat.id,"person":preview.seats.get(seat.id),"options":Formation.options(s,ctx,id,seat).map(func(pid: String) -> Dictionary: return {"id":pid,"name":name(c,pid)})})
			var test: Dictionary = c.ui.draft.duplicate(true); test.units = [preview]
			var valid: Dictionary = load("res://game/ops/sortie/validate.gd").validate_sortie(s,ctx,test)
			var reason: String = "機體尚未整備完成" if not Formation.ready(s,ctx,id) else Labels.rejection(str(valid.error)) if not valid.ok else ""
			out.draft.units.append({"id":id,"name":name(c,id),"included":not selected.is_empty(),"ai":preview.get("crew") == "ai","seats":choices,"enabled":reason.is_empty(),"reason":reason})
	for row: Dictionary in out.rows:
		row["selected"] = row.id == c.ui.get("selections",{}).get(c.ui.tab,"") or row.id == c.ui.contract
		if row.selected: out.detail = row
	if c.ui.tab == "mechs" and out.detail.is_empty() and not out.rows.is_empty(): out.detail = out.rows[0]
	return out
