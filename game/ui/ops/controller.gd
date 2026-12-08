extends RefCounted
const Start = preload("res://game/ops/content/start.gd")
const Commands = preload("res://game/ops/time/commands.gd")
const Save = preload("res://game/ops/sim/save.gd")
const Actors = preload("res://game/ops/world/actors.gd")
const Text = preload("res://game/ops/text/index.gd")
const Formation = preload("res://game/ui/ops/formation.gd")
const Sortie = preload("res://game/ui/ops/sortie.gd")
const Vm = preload("res://game/ui/ops/viewmodel.gd")
const Keymap = preload("res://game/ui/ops/keymap.gd")
const Labels = preload("res://game/ui/ops/labels.gd")
var db: RefCounted
var world: RefCounted
var start_id: String = "start/default"
var seed: Variant = 3
var spectate: bool = false
var _state: Dictionary = {}
var commands: Array = []
var live: Dictionary = {}
var custom_named: bool = false
var bindings: Array = []
var ui: Dictionary = {"tab":"ship","selected":"","contract":"","draft":{},"report":{},"message":"","help":false,"logFilter":"important"}
var _cache: Dictionary = {}
var map_cache: Dictionary = {}
var row_cache: Dictionary = {}
var _owns_current_cache: bool = true

static func create(options: Dictionary) -> Dictionary:
	if not options.get("errors",[]).is_empty(): return {"ok":false,"error":"營運內容載入失敗","details":options.errors}
	if not options.get("db") is RefCounted or not options.get("world") is RefCounted: return {"ok":false,"error":"缺少 db/world"}
	var c := new()
	c.db = options.db; c.world = options.world
	c.start_id = options.get("start", "start/default"); c.seed = options.get("seed", 3)
	c.spectate = options.get("spectate", false)
	var begun: Dictionary = Start.begin_campaign(c.db, c.world, c.start_id, c.seed)
	if not begun.ok: begun["stage"] = "begin_campaign"; return begun
	c._state = begun.value
	var keys: Dictionary = Keymap.merged(c.world)
	if not keys.ok: c.close(); keys["stage"] = "keymap"; return keys
	c.bindings = keys.value
	return {"ok":true,"value":c}

static func from_save(options: Dictionary, source: String) -> Dictionary:
	if not options.get("errors",[]).is_empty(): return {"ok":false,"error":"營運內容載入失敗","details":options.errors}
	if not options.get("db") is RefCounted or not options.get("world") is RefCounted: return {"ok":false,"error":"缺少 db/world"}
	var c := new(); c.db = options.db; c.world = options.world; c.spectate = options.get("spectate",false)
	var keys: Dictionary = Keymap.merged(c.world)
	if not keys.ok: return keys
	c.bindings = keys.value
	var restored: Dictionary = c.import_save(source)
	if not restored.ok: c.close(); return restored
	return {"ok":true,"value":c}

func state() -> Dictionary:
	return _state.duplicate(true)

func _ctx() -> Dictionary:
	return Start.create_ops_ctx(_state, db, world)

func _replace(next: Dictionary, own_next: bool = true) -> void:
	var old: Dictionary = _state
	var release_old: bool = _owns_current_cache
	_state = next
	_owns_current_cache = own_next and (release_old or not is_same(old,next))
	_cache = {}; map_cache = {}; row_cache = {}
	# 外界只取得深複本；沒有 undo，也沒有未知 callback 持有工作狀態。
	if release_old and own_next and not is_same(old, next): Actors.forget_state_cache(old, world)

func close() -> void:
	live = {}; _cache = {}; map_cache = {}; row_cache = {}
	if _owns_current_cache and not _state.is_empty(): Actors.forget_state_cache(_state, world)
	_state = {}

func snapshot() -> Dictionary:
	if _cache.is_empty(): _cache = Vm.build(self)
	return _cache.duplicate(true)

func _execute(cmd: Dictionary, battle: Variant = null, keep_before: bool = false, audited_callback: bool = false) -> Dictionary:
	var record: Dictionary = cmd.duplicate(true)
	var runner: Callable = func(s: Dictionary, ctx: Dictionary, sortie: Dictionary) -> Dictionary:
		var out: Dictionary = battle.call(s,ctx,sortie) if battle is Callable else load("res://game/ops/sortie/run.gd").run_sortie(s,ctx,sortie)
		var saved: Dictionary = {"sortie":sortie.duplicate(true),"outcome":{"ok":out.ok},"rng":s.rng.duplicate(true),"effectCounter":s.effectCounter}
		if out.ok and out.has("result"):
			saved["result"] = out.result.duplicate(true)
			for entry: Dictionary in saved.result.units+saved.result.persons:
				for pool: Dictionary in entry.state.pools.values():
					if pool.get("max") == INF: pool.max = 9007199254740991.0
		if not out.ok: saved.outcome["error"] = out.error
		record["battle"] = saved
		return out
	var before: Dictionary = _state
	var own: bool = battle == null or audited_callback
	var old_owned: bool = _owns_current_cache
	var out: Dictionary = Commands.apply_command(before,db,world,cmd,{"battle":runner,"releaseTransientCache":own})
	commands.append(record)
	# 報告需要 before，必須由呼叫端讀完後 release；普通指令直接換狀態。
	if keep_before:
		_state = out.state; _owns_current_cache = own and (old_owned or not is_same(before,out.state)); _cache = {}; map_cache = {}; row_cache = {}; out["before"] = before; out["beforeOwned"] = old_owned and own
	else: _replace(out.state,own)
	if not out.result.ok: ui.message = Labels.rejection(str(out.result.error))
	return out

func serialize() -> Dictionary:
	if custom_named: return {"ok":false,"error":"自填命名尚無指令形式，本局無法存檔"}
	if not live.is_empty(): return {"ok":false,"error":"請先完成戰鬥並返回營運再存檔"}
	var blob: Dictionary = Save.create_campaign_blob(start_id,seed,commands,_state)
	return Save.serialize_campaign(blob.value) if blob.ok else blob

func import_save(source: String) -> Dictionary:
	if not live.is_empty(): return {"ok":false,"error":"戰鬥進行中"}
	var parsed: Dictionary = Save.parse_campaign(source)
	if not parsed.ok: return parsed
	var restored: Dictionary = Save.load_campaign(db,world,source)
	if not restored.ok: return restored
	_replace(restored.value); start_id = parsed.value.start; seed = parsed.value.seed
	commands = parsed.value.commands.duplicate(true); custom_named = false
	ui = {"tab":"ship","selected":"","contract":"","draft":{},"report":{},"message":"","help":false,"logFilter":"important"}
	return {"ok":true}

func advance(until: String) -> void:
	for _day: int in range(1 if until == "day" else 28):
		if blocked(): return
		var old_day: Variant = _state.clock.day
		var old_log: int = _state.log.size()
		var offered: Array = _state.contracts.keys()
		var phases: Dictionary = {}
		for r: Dictionary in _state.rifts.values(): phases[r.id] = r.phase
		if not _execute({"v":"wait","days":1}).result.ok: return
		if blocked() or _state.clock.day == old_day: return
		if _state.log.slice(old_log).any(func(e: Dictionary) -> bool: return e.type in ["Arrived","CampaignEnd"]): return
		if _state.contracts.keys().any(func(id: String) -> bool: return not id in offered): return
		if _state.rifts.values().any(func(r: Dictionary) -> bool: return phases.get(r.id) != r.phase): return

func blocked() -> bool:
	return not _state.pendingChoices.is_empty() or _state.get("pendingBattle") != null or _state.get("pendingEncounter") != null or ended()

func ended() -> bool:
	return _state.log.any(func(e: Dictionary) -> bool: return e.type == "CampaignEnd")

func dispatch(action: Dictionary) -> Dictionary:
	var kind: String = action.get("type","")
	if kind in ["select","selectContract"] and not _cache.is_empty() and _state.pendingChoices.is_empty() and live.is_empty():
		ui.selected = action.id
		if not ui.has("selections"): ui["selections"] = {}
		ui.selections[ui.tab] = action.id
		if kind == "selectContract" or ui.tab == "contracts": ui.contract = action.id
		ui.message = ""; _cache.message = ""; _cache.detail = {}
		for row: Dictionary in _cache.rows:
			row["selected"] = row.id == action.id
			if row.id == action.id:
				_cache.detail = row
				for b: Dictionary in row.get("buttons",[]):
					if b.action.type == "sortieOpen": _cache.sortieButton = b
		return snapshot()
	_cache = {}
	var type: String = action.get("type", "")
	if type == "logFilter":
		if Text.OPS_LOG_FILTERS.any(func(f: Dictionary) -> bool: return f.id == action.filter): ui.logFilter = action.filter
		return snapshot()
	ui.message = ""
	if not live.is_empty() and type != "battleDone": ui.message = "戰鬥進行中"; return snapshot()
	if not _state.pendingChoices.is_empty() and not (type == "nameSubmit" or type == "cmd" and action.cmd.v == "choose"):
		ui.message = "先回應事件"; return snapshot()
	if ended() and type in ["cmd","advance","sortieOpen","sortieLaunch","nameSubmit"]:
		ui.message = "戰役已結束"; return snapshot()
	match type:
		"tab":
			if action.tab in Vm.TABS: ui.tab = action.tab
		"select":
			ui.selected = action.id
			if not ui.has("selections"): ui["selections"] = {}
			ui.selections[ui.tab] = action.id
			if ui.tab == "contracts": ui.contract = action.id
		"selectContract":
			ui.contract = action.id; ui.selected = action.id
			if not ui.has("selections"): ui["selections"] = {}
			ui.selections.contracts = action.id
		"cmd":
			var out: Dictionary = _execute(action.cmd)
			if out.result.ok:
				match action.cmd.v:
					"map": ui.tab = "world"
					"board": ui.tab = "contracts"; ui.contract = action.cmd.get("contract", "")
		"advance": advance(action.get("until", "day"))
		"sortieOpen": ui.draft = Formation.draft(_state,_ctx(),action.get("contract",ui.contract))
		"sortieToggle": Formation.toggle(_state,_ctx(),ui.draft,action.mech)
		"sortieSeat": ui.message = Formation.set_seat(_state,_ctx(),ui.draft,action)
		"sortieAi": Formation.set_ai(_state,_ctx(),ui.draft,action)
		"sortieLaunch": Sortie.launch(self,action.get("mode","command"))
		"battleDone": Sortie.finish(self)
		"nameSubmit": _name(action.get("name",""))
		"toggleHelp": ui.help = not ui.help
		"sortieCancel", "cancel": ui.draft = {}; ui.report = {}; ui.help = false
		"dismissReport": ui.report = {}
	return snapshot()

func _name(value: String) -> void:
	if _state.pendingChoices.is_empty() or not _state.pendingChoices[0].has("naming"): return
	var copy: Dictionary = _state.duplicate(true)
	var naming: Dictionary = copy.pendingChoices[0].naming
	var out: Dictionary = load("res://game/ops/crew/names.gd").apply_name(copy,Start.create_ops_ctx(copy,db,world),naming.mech,naming.by,value)
	if out.ok:
		if copy.pendingChoices.is_empty():
			var resumed: Dictionary = load("res://game/ops/time/tick.gd").advance_days(copy,Start.create_ops_ctx(copy,db,world),0)
			if not resumed.ok: ui.message = str(resumed.error)
		custom_named = true; _replace(copy); ui.message = "自填命名尚無指令形式，本局無法存檔"
	else:
		Actors.forget_state_cache(copy,world)
		ui.message = Labels.rejection(str(out.error))

func key(event: InputEventKey) -> Dictionary:
	return {} if not live.is_empty() else Keymap.resolve(self,event)
