extends RefCounted
const Commands = preload("res://game/ops/time/commands.gd")
const Run = preload("res://game/ops/sortie/run.gd")
const Formation = preload("res://game/ui/ops/formation.gd")
const Session = preload("res://game/sim/session.gd")
const Canonical = preload("res://game/core/canonical_json.gd")
const Actors = preload("res://game/ops/world/actors.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func launch(c: RefCounted, mode: String) -> void:
	if c.ui.draft.is_empty(): c.ui.message = "請先開啟出戰編成"; return
	var error: String = Formation.error(c._state,c._ctx(),c.ui.draft)
	if not error.is_empty(): c.ui.message = error; return
	var input: Dictionary = c.ui.draft.duplicate(true)
	if not c._state.get("pendingBattle"): input.erase("id")
	var cmd: Dictionary = {"v":"sortie","sortie":input}
	if mode == "auto":
		var out: Dictionary = c._execute(cmd,null,true)
		if out.result.ok and out.result.has("result"): c.ui.report = report(c,out.before,out.result.result); c.ui.draft = {}
		if out.beforeOwned and not is_same(out.before,c._state): Actors.forget_state_cache(out.before,c.world)
		return
	var captured: Dictionary = {}
	# 僅持有 setup 純資料與 clone sortie，不保留工作 state 或 ctx。
	var defer_battle: Callable = func(s: Dictionary, ctx: Dictionary, sortie: Dictionary) -> Dictionary:
		var setup: Dictionary = Run.sortie_battle_setup(s,ctx,sortie)
		if not setup.ok: return setup
		var isolated: Dictionary = Clone.clone_value({"setup":setup,"sortie":sortie})
		if not isolated.ok: return isolated
		captured.merge(isolated.value,true)
		return {"ok":false,"error":"ui-deferred"}
	var prepared: Dictionary = Commands.apply_command(c._state,c.db,c.world,cmd,{"battle":defer_battle,"releaseTransientCache":true})
	# ui-deferred 的 rollback copy 沒有供外部讀取。
	if not is_same(prepared.state,c._state): Actors.forget_state_cache(prepared.state,c.world)
	if captured.is_empty(): c.ui.message = str(prepared.result.get("error","無法建立戰場")); return
	var setup: Dictionary = captured.setup
	var created: Dictionary = Session.create_session({"db":c.db,"sim":setup.sim,"seed":setup.seed,"human":[] if c.spectate else ["player"]})
	if not created.ok: c.ui.message = str(created.error); return
	c.live = {"session":created.value,"cmd":cmd,"sortie":captured.sortie,"title":"艦隊出戰"}

static func finish(c: RefCounted) -> void:
	if c.live.is_empty(): c.ui.message = "沒有待回寫戰鬥"; return
	var live: Dictionary = c.live
	if live.session.outcome() == null: c.ui.message = "戰鬥尚未分出勝負"; return
	var result: Variant = live.session.result()
	if result == null or result is Dictionary and result.get("ok") == false: c.ui.message = "戰果尚未產生"; return
	var copied: Dictionary = result.duplicate(true)
	copied["events"] = live.session.state.log.events.duplicate(true)
	var apply: Callable = func(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary:
		var a: Dictionary = Canonical.canonical_json(sortie)
		var b: Dictionary = Canonical.canonical_json(live.sortie)
		if not a.ok or not b.ok or a.value != b.value: return {"ok":false,"error":"sortie-mismatch"}
		var valid: Dictionary = load("res://game/ops/sortie/validate.gd").validate_sortie(s,ctx,sortie)
		if not valid.ok: return valid
		# 與自動出戰相同地消費 scenario RNG/effectCounter；戰鬥 RNG 獨立。
		var scenario: Dictionary = load("res://game/ops/sortie/scenario.gd").generate_scenario(s,ctx,sortie)
		if not scenario.ok: return scenario
		for u: Dictionary in copied.units:
			if s.mechs.has(u.id) and sortie.units.any(func(own: Dictionary) -> bool: return own.mech == u.id and own.controlMode == "instinct"): u.state.frame = s.mechs[u.id].frame
		var applied: Dictionary = Run.apply_sortie_result(s,ctx,sortie,copied)
		return {"ok":true,"result":copied} if applied.ok else applied
	var out: Dictionary = c._execute(live.cmd,apply,true,true)
	if out.result.ok:
		c.ui.report = report(c,out.before,copied); c.live = {}; c.ui.draft = {}
	if out.beforeOwned and not is_same(out.before,c._state): Actors.forget_state_cache(out.before,c.world)

static func report(c: RefCounted, before: Dictionary, result: Dictionary) -> Dictionary:
	var cash: Variant = c._state.ledger.balances.cash - before.ledger.balances.cash
	var lines: Array = ["現金變化：%+d" % cash]
	for unit: Dictionary in result.units: lines.append("%s：%s" % [unit.id,unit.status])
	for person: Dictionary in result.persons: lines.append("%s：%s" % [person.id,person.status])
	lines.append("戰利品：%d 筆" % result.loot.size())
	return {"title":"戰果報告","winnerText":"我方勝利" if result.get("winner") == "player" else "平局" if result.get("winner") == null else "我方戰敗","rounds":result.rounds,"cashDelta":cash,"lines":lines}
