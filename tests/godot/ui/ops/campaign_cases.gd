extends RefCounted
const Controller = preload("res://game/ui/ops/controller.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Save = preload("res://game/ops/sim/save.gd")

static func prompts(t: SceneTree, page: Control) -> bool:
	for _i: int in 30:
		var prompt: Dictionary = page.controller.snapshot().get("prompt",{})
		if prompt.is_empty(): return true
		var chosen: Button
		for node: Node in page._overlay.get_children():
			if node is Button and not node.disabled:
				if chosen == null or node.text.contains("交涉"): chosen = node
		if chosen == null: return false
		chosen.pressed.emit(); await t.process_frame
	return false

static func press_row(page: Control, id: String, label: String) -> bool:
	if not page._list.cards.has(id): return false
	var card: VBoxContainer = page._list.cards[id].get_child(0)
	for node: Button in card.get_node("Actions").get_children():
		if node.text == label and not node.disabled: node.pressed.emit(); return true
	return false

static func run(t: SceneTree, page: Control, loaded: Dictionary) -> void:
	var c: RefCounted = page.controller
	print("OPS_CAMPAIGN opening")
	t.check(await prompts(t,page),"campaign opening real prompt Buttons")
	var contract: Dictionary = {}
	for day: int in 20:
		page.send({"type":"tab","tab":"contracts"})
		for row: Dictionary in c.snapshot().rows:
			for b: Dictionary in row.get("buttons",[]):
				if b.action.type == "cmd" and b.action.cmd.v == "accept" and not b.action.cmd.has("ask") and str(b.disabled).is_empty(): contract = c.state().contracts[row.id]; break
			if not contract.is_empty(): break
		if not contract.is_empty(): break
		page._time.get_child(0).pressed.emit(); await t.process_frame
		if not await prompts(t,page): break
		print("OPS_CAMPAIGN seeking-contract day=",c.state().clock.day," step=",day)
	t.check(not contract.is_empty(),"campaign has reachable offered contract")
	if contract.is_empty(): return
	print("OPS_CAMPAIGN accept ",contract.id)
	var heading: Button = page._list.cards[contract.id].get_child(0).get_node("Heading")
	heading.grab_focus(); heading.pressed.emit()
	t.check(page.get_viewport().gui_get_focus_owner() == heading,"contract select retains row focus")
	t.check(press_row(page,contract.id,"接約"),"contract real accept Button")
	t.check(c.state().contracts[contract.id].status in ["active","stage"],"contract accepted")
	t.check(press_row(page,contract.id,"航向目標"),"contract real sail Button")
	var arrived: bool = false
	for day: int in 60:
		if not await prompts(t,page): break
		var s: Dictionary = c.state(); var here: Dictionary = Loc.place_at(s,{"world":c.world,"db":c.db},s.ship.pos)
		if here.ok and here.value == contract.target.place: arrived = true; break
		if not s.ship.get("path"): press_row(page,contract.id,"航向目標")
		page._time.get_child(0).pressed.emit(); await t.process_frame
		print("OPS_CAMPAIGN travel day=",c.state().clock.day," step=",day)
	t.check(arrived,"campaign arrives at contract target")
	if not arrived: return
	if not await prompts(t,page): t.check(false,"arrival prompts resolve"); return
	var before: Dictionary = c.serialize(); t.check(before.ok,"pre-sortie codec export")
	if not before.ok: return
	var restored: Dictionary = Controller.from_save({"db":loaded.db,"world":loaded.world,"spectate":true},before.value)
	t.check(restored.ok,"auto comparator created through formal replay")
	if not restored.ok: return
	var auto: RefCounted = restored.value
	auto.dispatch({"type":"sortieOpen","contract":contract.id})
	auto.dispatch({"type":"sortieLaunch","mode":"auto"})
	t.check(not auto.ui.report.is_empty(),"formal automatic sortie result")
	page.send({"type":"sortieOpen","contract":contract.id})
	t.check(c.snapshot().draft.error == "","interactive formation is valid")
	var launch: Button
	for node: Node in page._overlay.find_children("*","Button",true,false):
		if node.text == "親自指揮": launch = node
	if launch == null or launch.disabled: t.check(false,"interactive launch Button available"); auto.close(); return
	launch.pressed.emit(); await t.process_frame
	t.check(not c.live.is_empty() and page._battle_page != null,"real battle page embeds formal session")
	if c.live.is_empty(): auto.close(); return
	t.check(not c.serialize().ok,"mid-battle save rejected")
	var count: int = c.commands.size(); page.complete_battle()
	t.check(c.commands.size() == count,"unfinished return never records result")
	print("OPS_CAMPAIGN battle")
	for step: int in 100:
		if c.live.session.outcome() != null: break
		var before_events: int = c.live.session.state.log.events.size()
		page._battle_page._action({"type":"skip"}); await t.process_frame
		if c.live.session.outcome() == null and before_events == c.live.session.state.log.events.size(): break
		if step % 10 == 0: print("OPS_CAMPAIGN battle batch=",step)
	t.check(c.live.session.outcome() != null,"formal battle session reaches outcome")
	if c.live.session.outcome() == null: auto.close(); return
	t.check(not page._return_button.disabled,"battle finished signal enables return")
	page._return_button.pressed.emit(); await t.process_frame
	t.check(c.live.is_empty() and not c.ui.report.is_empty(),"real return Button writes battle report")
	var after: int = c.commands.size(); page.complete_battle()
	t.check(c.commands.size() == after,"battle return records exactly once")
	var last: Dictionary = c.commands[-1]
	t.check(not last.get("battle",{}).get("result",{}).get("events",[]).is_empty(),"ISS-042 complete battle events recorded")
	var equal: bool = Save.campaign_hash(c.state()) == Save.campaign_hash(auto.state())
	t.check(equal,"interactive and auto campaign full state hashes agree")
	if not equal: printerr("CAMPAIGN_FIRST_DIFF "+str(first_difference(c.state(),auto.state())))
	var saved: Dictionary = c.serialize(); t.check(saved.ok,"post-battle codec exports")
	if saved.ok:
		var imported: Dictionary = Controller.from_save({"db":loaded.db,"world":loaded.world,"spectate":true},saved.value)
		t.check(imported.ok,"post-battle recorded result replays")
		if imported.ok: t.check(Save.campaign_hash(imported.value.state()) == Save.campaign_hash(c.state()),"post-battle replay preserves state hash"); imported.value.close()
	auto.close()

static func first_difference(a: Variant, b: Variant, path: String = "$") -> Dictionary:
	if a is Dictionary and b is Dictionary:
		var keys: Array = a.keys(); keys.sort()
		for key: Variant in keys:
			if not b.has(key): return {"path":path+"."+str(key),"actual":"present","expected":"missing"}
			var diff: Dictionary = first_difference(a[key],b[key],path+"."+str(key))
			if not diff.is_empty(): return diff
		for key: Variant in b:
			if not a.has(key): return {"path":path+"."+str(key),"actual":"missing","expected":"present"}
		return {}
	if a is Array and b is Array:
		if a.size() != b.size(): return {"path":path+".length","actual":a.size(),"expected":b.size()}
		for i: int in a.size():
			var diff: Dictionary = first_difference(a[i],b[i],path+"["+str(i)+"]")
			if not diff.is_empty(): return diff
		return {}
	if (a is int or a is float) and (b is int or b is float) and float(a) == float(b): return {}
	return {} if a == b else {"path":path,"actual":str(a).left(300),"expected":str(b).left(300)}
