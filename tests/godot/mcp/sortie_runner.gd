extends SceneTree
const Collation = preload("res://game/core/collation/collation.gd")
var server: Variant
var passed := 0
var failed := 0

func check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else: failed += 1; printerr("FAIL ", message)

func invoke(name: String, args: Dictionary, error := false) -> Dictionary:
	if failed > 0: return {}
	var reply: Variant = JSON.parse_string(server.protocol.handle(JSON.stringify({"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":name,"arguments":args}})))
	if not reply is Dictionary or not reply.has("result"):
		check(false, name + " protocol result missing"); return {}
	check(reply.result.get("isError", false) == error, name + " error expectation")
	if not error: check(reply.result.get("structuredContent") is Dictionary, name + " structured data")
	return reply.result.get("structuredContent", {})

func _initialize() -> void:
	var script: Script = load("res://game/mcp/server.gd")
	if script == null or not script.can_instantiate(): printerr("FAIL server cannot instantiate"); quit(1); return
	server = script.new()
	if server.protocol == null: printerr("FAIL protocol missing"); quit(1); return
	var fixture := setup()
	check(not fixture.is_empty(), "source contract fixture ready")
	if not fixture.is_empty() and failed == 0:
		var mode: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else "cancel"
		match mode:
			"cancel": cancel(fixture)
			"auto": automated(fixture)
			"manual": manual(fixture)
			_: check(false, "unknown test mode")
	server.close()
	check(server.hub.battles.is_empty() and server.campaign.sessions.is_empty(), "all owned sessions closed")
	print("RESULT ", passed, " passed ", failed, " failed")
	quit(1 if failed > 0 else 0)

func setup() -> Dictionary:
	var loaded: Dictionary = server.env.world()
	if not loaded.ok: check(false, "world load"); return {}
	var world: Variant = loaded.value.world
	for seed: int in range(1, 8):
		var created := invoke("campaign_new", {"seed":seed})
		if not created.has("id"): return {}
		var id: String = created.id
		var assigned := false
		var accepted: Variant = null
		for step: int in range(121):
			var view := invoke("campaign_view", {"id":id})
			var actions := invoke("campaign_actions", {"id":id})
			if failed > 0: return {}
			var enabled: Array = []
			for action: Dictionary in actions.get("actions", []):
				if not action.get("disabled") and not action.get("preview", {}).get("error") and action.get("cmd") is Dictionary: enabled.append(action.cmd)
			var choices: Array = enabled.filter(func(c: Dictionary) -> bool: return c.v == "choose")
			var choice: Variant = choices[0] if not choices.is_empty() else null
			if view.get("pendingEncounter"):
				choice = null
				for number: int in [1, 3]:
					for c: Dictionary in choices:
						if c.get("choice") == number: choice = c
			if view.get("pendingBattle") and not view.pendingBattle.get("contract"): break
			var sortie: Variant = null
			for c: Dictionary in enabled:
				if c.v == "sortie" and c.sortie.get("contract"): sortie = c; break
			if not view.get("prompt") and assigned and sortie != null:
				return {"id":id,"command":sortie,"before":invoke("campaign_save", {"id":id}).get("blob")}
			if step == 120: break
			var command: Dictionary = {"v":"wait","days":1}
			if view.get("prompt"):
				if choice == null: check(false, "prompt has no enabled choice"); return {}
				command = choice
			elif not assigned:
				var hangar: Array = view.panels.hangar
				var roster: Array = view.panels.roster
				var free: Array = hangar.filter(func(m: Dictionary) -> bool: return not m.dormant and m.seats.has("pilot") and not m.seats.pilot)
				Collation.stable_sort(free, func(a: Dictionary, b: Dictionary) -> bool: return Collation.default_compare(a.id, b.id) < 0)
				var seated: Array = []
				for mech: Dictionary in hangar: seated.append_array(mech.seats.values())
				var pilots: Array = roster.filter(func(p: Dictionary) -> bool: return p.role == "pilot" and not p.id in seated)
				Collation.stable_sort(pilots, func(a: Dictionary, b: Dictionary) -> bool: return Collation.default_compare(a.id, b.id) < 0)
				if free.is_empty() or pilots.is_empty(): check(false, "fixture has no available mech/pilot"); return {}
				command = {"v":"assign","person":pilots[0].id,"seat":{"mech":free[0].id,"seat":"pilot"}}
				assigned = free.size() == 1
			elif accepted == null:
				var accepts: Array = []
				for c: Dictionary in enabled:
					if c.v != "accept": continue
					for contract: Dictionary in view.panels.contracts:
						if contract.id != c.contract: continue
						var definition: Dictionary = world.require_def("contract", contract.template)
						if definition.ok and definition.value.kind != "join": accepts.append(c)
				Collation.stable_sort(accepts, func(a: Dictionary, b: Dictionary) -> bool: return Collation.default_compare(a.contract, b.contract) < 0)
				if not accepts.is_empty(): command = accepts[0]; accepted = command.contract
			else:
				for contract: Dictionary in view.panels.contracts:
					if contract.id != accepted: continue
					var ship: Dictionary = view.panels.ship[0]
					if ship.place != contract.target and not ship.get("destination"):
						command = {"v":"sail","to":contract.target}
						for c: Dictionary in enabled:
							if c.v == "sail" and c.to == contract.target: command = c; break
			invoke("campaign_act", {"id":id,"command":command})
		invoke("campaign_close", {"id":id})
	check(false, "contract fixture not ready in source seeds1-7/120 steps")
	return {}

func cancel(f: Dictionary) -> void:
	var before := invoke("campaign_save", {"id":f.id})
	invoke("campaign_sortie_preview", {"id":f.id,"sortie":f.command.sortie})
	if failed > 0: return
	check(invoke("campaign_save", {"id":f.id}).blob.snapshotHash == before.blob.snapshotHash, "preview preserves campaign hash")
	invoke("campaign_sortie_begin", {"id":f.id,"sortie":f.command.sortie,"autoAdvance":false})
	invoke("campaign_act", {"id":f.id,"command":{"v":"look"}}, true)
	invoke("campaign_advance", {"id":f.id,"days":1}, true)
	invoke("campaign_sortie_finish", {"id":f.id}, true)
	invoke("campaign_sortie_cancel", {"id":f.id})
	if failed > 0: return
	check(invoke("campaign_save", {"id":f.id}).blob.snapshotHash == f.before.snapshotHash, "cancel preserves campaign hash")

func automated(f: Dictionary) -> void:
	var other := invoke("campaign_load", {"blob":f.before})
	check(other.has("id"), "loaded campaign id")
	if failed > 0: return
	var automatic := invoke("campaign_act", {"id":f.id,"command":f.command})
	check(automatic.has("battle"), "automatic battle result")
	if failed > 0: return
	var observed := invoke("campaign_sortie_begin", {"id":other.id,"sortie":f.command.sortie,"spectate":true,"autoAdvance":false})
	check(observed.has("battle"), "spectator battle id")
	if failed > 0: return
	var battle: String = observed.battle
	for _guard: int in range(100):
		if observed.get("outcome"): break
		observed = invoke("battle_step_ai", {"id":battle,"until":"end"})
		if failed > 0: return
	check(bool(observed.get("outcome")), "spectated battle completed")
	var finished := invoke("campaign_sortie_finish", {"id":other.id})
	if failed > 0: return
	check(finished.battle.winner == automatic.battle.winner and finished.battle.rounds == automatic.battle.rounds, "automatic and spectated outcome/rounds")
	check(invoke("campaign_save", {"id":other.id}).blob.snapshotHash == invoke("campaign_save", {"id":f.id}).blob.snapshotHash, "automatic and spectated campaign hash")

func manual(f: Dictionary) -> void:
	var observed := invoke("campaign_sortie_begin", {"id":f.id,"sortie":f.command.sortie})
	check(observed.has("battle") and observed.has("sortie"), "manual battle metadata")
	if failed > 0: return
	var battle: String = observed.battle
	var sortie_id: String = observed.sortie.id
	var sent := 0
	for _guard: int in range(2000):
		if observed.get("outcome"): break
		if observed.get("current", {}).get("playerTurn"):
			var legal := invoke("battle_legal_actions", {"id":battle})
			if failed > 0: return
			var action: Variant = null
			for ability: Dictionary in legal.get("abilities", []):
				for target: Dictionary in ability.get("targets", []):
					if str(target.action.get("target", {}).get("unit", "")).begins_with(sortie_id + "/"): action = target.action; break
				if action != null: break
			if action == null:
				for option: Dictionary in legal.get("options", []):
					if option.action.kind == "end": action = option.action; break
			if action == null: check(false, "manual battle has no end action"); break
			observed = invoke("battle_act", {"id":battle,"action":action})
			sent += 1
		else: observed = invoke("battle_step_ai", {"id":battle,"until":"human"})
		if failed > 0: return
	check(sent > 0 and bool(observed.get("outcome")), "manual battle completed with human commands")
	invoke("campaign_sortie_finish", {"id":f.id})
	var saved := invoke("campaign_save", {"id":f.id})
	if failed > 0: return
	var loaded := invoke("campaign_load", {"blob":JSON.stringify(saved.blob)})
	if failed > 0: return
	check(invoke("campaign_save", {"id":loaded.id}).blob.snapshotHash == saved.blob.snapshotHash, "manual campaign save/load hash")
