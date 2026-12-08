extends SceneTree
const Server = preload("res://game/mcp/server.gd")
var passed: int = 0
var failed: int = 0
var server: Variant

func check(condition: bool, label: String) -> void:
	if condition: passed += 1
	else: failed += 1; printerr("FAIL ", label)

func invoke(name: String, args: Dictionary, expect_error: bool = false) -> Dictionary:
	print("MCP_STEP begin ", name)
	var response: Variant = server.protocol.handle(JSON.stringify({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": name, "arguments": args}}))
	print("MCP_STEP end ", name)
	var decoded: Variant = JSON.parse_string(response)
	if not decoded is Dictionary or not decoded.has("result"):
		check(false, name + " returned protocol error")
		return {}
	check(decoded.result.get("isError", false) == expect_error, name + " error expectation: " + str(decoded.result.get("structuredContent", {}).get("error", "")))
	return decoded.result.get("structuredContent", {})

func _initialize() -> void:
	server = Server.new()
	var mode: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else "battle"
	var complete: bool
	if mode == "basic":
		complete = battle()
		if complete: complete = campaign()
	elif mode == "campaign-smoke": complete = campaign_smoke()
	else: complete = campaign() if mode == "campaign" else battle()
	check(complete, "test function completed")
	server.close()
	check(server.hub.battles.is_empty() and server.campaign.sessions.is_empty(), "server closes all sessions")
	print("RESULT ", passed, " passed ", failed, " failed")
	quit(1 if failed > 0 else 0)

func battle() -> bool:
	var listed := invoke("battle_list_scenarios", {})
	check(listed.get("scenarios", []).any(func(sc: Dictionary) -> bool: return sc.id.ends_with("scenario/skirmish-whitegloves")), "scenario list")
	var initial := invoke("battle_new", {"scenario":"scenario/skirmish-whitegloves","seed":1,"rounds":1,"autoAdvance":false})
	if not initial.has("id"): return false
	var id: String = initial.id
	var state: Dictionary = server.hub.battles[id].session.state
	var before := preload("res://game/sim/save_codec.gd").encode(state)
	if not before.ok: return false
	var hash_before: String = JSON.stringify(before.value)
	var observed := invoke("battle_observe", {"id":id,"detail":"full","map":true})
	check(observed.get("map", {}).get("rows", []).size() > 1, "structured map rows")
	check(observed.get("units", []).all(func(u: Dictionary) -> bool: return u.owner == "player" and u.has("parts")), "fog and full units")
	var legal := invoke("battle_legal_actions", {"id":id,"maxMoves":3,"maxTargets":2})
	check(legal.get("moves", []).size() <= 3 and legal.has("movesTotal"), "bounded legal moves")
	var after := preload("res://game/sim/save_codec.gd").encode(state)
	check(after.ok and hash_before == JSON.stringify(after.value), "observe/legal pure state incl RNG")
	invoke("battle_act", {"id":id,"action":{"kind":"move","to":{"x":9999,"y":9999}}}, true)
	var batch := invoke("battle_act_many", {"id":id,"actions":[{"kind":"move","to":{"x":9999,"y":9999}},{"kind":"end"}]})
	check(batch.get("stopped") == "rejected" and batch.get("remaining") == 1, "batch reject stops")
	var saved := invoke("battle_save", {"id":id})
	if not saved.has("save"): return false
	var restored := invoke("battle_load", {"save":saved.save})
	check(restored.get("hash") == saved.hash and restored.get("id") != id, "save/load replay hash")
	var damaged: Dictionary = JSON.parse_string(saved.save)
	damaged["hash"] = "bad"
	invoke("battle_load", {"save":JSON.stringify(damaged)}, true)
	invoke("battle_close", {"id":id})
	invoke("battle_observe", {"id":id}, true)
	return true

func campaign() -> bool:
	var initial := invoke("campaign_new", {"seed":3})
	if not initial.has("id"): return false
	var id: String = initial.id
	check(initial.has("prompt") and not initial.prompt.choices.is_empty(), "opening prompt")
	var initial_save := invoke("campaign_save", {"id":id})
	var session_count: int = server.campaign.sessions.size()
	var automatic := invoke("campaign_auto", {"seed":3,"months":0,"policy":"idle","battles":false})
	check(automatic.get("hash") is String and server.campaign.sessions.size() == session_count, "automatic zero months returns hash without an interactive session")
	check(invoke("campaign_save", {"id":id}).get("blob", {}).get("snapshotHash") == initial_save.get("blob", {}).get("snapshotHash"), "automatic run preserves existing campaign")
	invoke("campaign_act", {"id":id,"command":{"v":"board"}}, true)
	for choice: int in [2, 1]:
		invoke("campaign_act", {"id":id,"command":{"v":"choose","choice":choice}})
	check(not invoke("campaign_view", {"id":id,"log":0}).has("prompt"), "opening choices resolved")
	var actions := invoke("campaign_actions", {"id":id,"verbs":true})
	check(actions.has("catalog") and actions.has("verbs"), "catalog and verbs")
	var pending := invoke("campaign_new", {"seed":3})
	if not pending.has("id"): return false
	var paused := invoke("campaign_advance", {"id":pending.id,"days":1})
	check(paused.get("stoppedForChoice") == true and paused.get("advancedDays") == 0, "advance stops normally at an opening choice")
	invoke("campaign_close", {"id":pending.id})
	var saved := invoke("campaign_save", {"id":id})
	if not saved.has("blob"): return false
	var restored := invoke("campaign_load", {"blob":saved.blob})
	check(restored.has("id") and restored.id != id, "campaign replay load")
	var saved_again := invoke("campaign_save", {"id":restored.id}) if restored.has("id") else {}
	check(saved_again.get("blob", {}).get("snapshotHash") == saved.blob.snapshotHash, "campaign replay snapshot hash")
	invoke("campaign_close", {"id":id})
	invoke("campaign_view", {"id":id}, true)
	return true

func campaign_smoke() -> bool:
	var created := invoke("campaign_new", {"seed":3})
	if not created.has("id"): return false
	var id: String = created.id
	var observed := invoke("campaign_view", {"id":id,"log":0})
	check(observed.get("id") == id and observed.get("prompt") is Dictionary, "campaign pending-choice status")
	var stopped := invoke("campaign_advance", {"id":id,"days":1})
	check(stopped.get("stoppedForChoice") == true and stopped.get("advancedDays") == 0, "pending choice stops wait without consuming days")
	var saved := invoke("campaign_save", {"id":id})
	check(saved.get("blob") is Dictionary and saved.get("bytes", 0) > 0, "campaign save wire shape")
	if saved.get("blob") is Dictionary: check(saved.blob.get("snapshotHash") is String, "campaign snapshot hash wire shape")
	invoke("campaign_close", {"id":id})
	return true
