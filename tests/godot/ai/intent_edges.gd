extends RefCounted

const Intent = preload("res://game/ai/intent.gd")
const Knowledge = preload("res://game/ai/knowledge.gd")
const Score = preload("res://game/ai/score.gd")
const Oracle = preload("res://tests/godot/ai/oracle.gd")
const Query = preload("res://game/ai/rules_query.gd")
const Files = preload("res://game/platform/content_files.gd")
const Stub = preload("res://tests/godot/ai/stub_rules.gd")
const Result = preload("res://game/core/result.gd")

static func run(t: RefCounted) -> bool:
	var source := Oracle.read("turns")
	var defs := Files.read_json("res://tests/godot/fixtures/ai/abilities.json")
	if not Result.is_ok(source) or not Result.is_ok(defs):
		return false
	var q := Stub.new(defs.value)
	var initial: Dictionary = source.value[0].before
	_time_and_force(t, _context(q, initial))
	_goals(t, _context(q, initial))
	_exit_routes(t, _context(q, initial, true))
	_leadership(t, _context(q, initial, true))
	_individual(t, _context(q, initial))
	_damage_smoothing(t, _context(q, initial))
	return true


static func _context(q: Variant, state: Dictionary, group: bool = false) -> Dictionary:
	var s := state.duplicate(true)
	s["round"] = 12
	s.rt["maxRounds"] = 13
	s.rt["exits"] = [{"x": 0, "y": 2}]
	if not group:
		s.units.erase("mate")
		s.rt.unitStatus.erase("mate")
		s.order.erase("mate")
	for id: String in ["a", "b"]:
		s.stub.units[id]["abilities"] = ["stub:ability/rifle"]
	s.units.a["controlMode"] = "pilot"
	s.rt.commander["a"] = "pa"
	s.persons["pa"] = {"morale": "steady", "attrsBase": {"resolve": 20}, "level": 1, "pools": {}, "contribs": []}
	return {"q": q, "s": s, "view": s, "slot": "blue", "params": {}, "know": Knowledge.empty_knowledge(),
		"danger": {}, "assignment": null}


static func _hurt(ctx: Dictionary, id: String, ratio: float) -> void:
	for part: Dictionary in ctx.q.part_defs(ctx.s, id):
		for i: int in part.layers.size():
			ctx.s.units[id].parts[part.id].layers[i]["hp"] = part.layers[i].hp * ratio


static func _objective(kind: String, params: Dictionary) -> Dictionary:
	return {"kind": kind, "for": "blue", "params": params, "onComplete": "win"}


static func _decide(t: RefCounted, ctx: Dictionary, memory: Dictionary, label: String) -> Array:
	var assignments: Array = []
	for id: String in Knowledge.own_units(ctx.q, ctx.s, ctx.slot):
		assignments.append({"unit": id, "stance": "hold", "allowRetreat": false})
	var reply: Variant = Intent.plan_intent(ctx, memory, assignments)
	t.eq(reply, null, label + " 規劃")
	return assignments


static func _mode(assignments: Array, id: String = "a") -> Variant:
	for entry: Dictionary in assignments:
		if entry.unit == id:
			return entry.get("intentMode")
	return null


static func _time_and_force(t: RefCounted, ctx: Dictionary) -> void:
	t.eq(Intent.infer_intent(ctx).kind, "eliminate", "陣營預設")
	ctx.params["intent"] = 1
	t.eq(Intent.infer_intent(ctx).kind, "hunt", "數值 profile 意圖")
	ctx.params.erase("intent")
	var s: Dictionary = ctx.s
	var memory := {"stalled": 6}
	var ratio: float = Score.force_ratio(ctx.q, s, ctx.view, ctx.slot)
	ctx.params = {"intentGiveUpRatio": ratio, "intentGiveUpLoss": 1}
	t.eq(_mode(_decide(t, ctx, memory, "ratio 邊界")), null, "ratio 相等不可撤")
	ctx.params.intentGiveUpRatio += 0.001
	t.eq(_mode(_decide(t, ctx, memory, "ratio 嚴格小於")), "retreat", "不可達且劣勢")
	s.rt["maxRounds"] = 30
	s.rt["objectives"] = [_objective("survive", {"rounds": s.round})]
	t.eq(_mode(_decide(t, ctx, {}, "可達存活目標")), null, "目標可達不撤")
	t.eq(_mode(_decide(t, ctx, memory, "已撤決定")), "retreat", "撤退意圖跨輪保留")
	ctx.params = {"intentGiveUpRatio": 0, "intentGiveUpLoss": 0.5}
	s.rt["objectives"] = []
	s.rt["maxRounds"] = 13
	_hurt(ctx, "a", 0.5)
	t.eq(_mode(_decide(t, ctx, {"stalled": 6}, "損失邊界")), "retreat", "損失等於門檻即撤")
	ctx.params.intentGiveUpLoss = 0.501
	t.eq(_mode(_decide(t, ctx, {"stalled": 6}, "損失未達")), null, "低於損失門檻不撤")
	ctx.params = {"intentGiveUpRatio": 100, "intentMinRound": 13}
	t.eq(_mode(_decide(t, ctx, {"stalled": 6}, "早於最低輪")), null, "早於最低輪不撤")
	ctx.params.intentMinRound = 12
	s.rt["noRetreat"] = true
	t.eq(_mode(_decide(t, ctx, {"stalled": 6}, "禁撤")), null, "禁撤不寫記憶")
	s.rt["noRetreat"] = false
	s.rt["exitsBySlot"] = {"blue": []}
	t.eq(_mode(_decide(t, ctx, {"stalled": 6}, "明列空出口")), null, "空 slot 出口沒有假退路")
	s.rt.erase("exitsBySlot")
	var hold := _objective("hold", {"rounds": 5})
	s.rt["maxRounds"] = 15
	s.rt["objectives"] = [_objective("killTarget", {"unit": "b"}), hold]
	var key := '{"kind":"hold","for":"blue","params":{"rounds":5},"onComplete":"win"}'
	s.rt["holdProgress"] = {key: {"round": 12, "count": 2}}
	t.eq(_mode(_decide(t, ctx, {"stalled": 6}, "替代守區")), null, "多目標擇一達成")
	s.rt.holdProgress[key]["count"] = 1
	t.eq(_mode(_decide(t, ctx, {"stalled": 6}, "守區進度不足")), "retreat", "守區進度使用完整 JSON 鍵")


static func _goals(t: RefCounted, ctx: Dictionary) -> void:
	ctx.params = {"intentGiveUpRatio": 100}
	ctx.s.rt["maxRounds"] = 17
	var unit: Dictionary = ctx.s.units.b
	unit.parts = {
		"first": {"broken": false, "layers": [{"hp": 20, "broken": false}]},
		"second": {"broken": false, "layers": [{"hp": 20, "broken": false}, {"hp": 200, "broken": false}]},
		"trunk": {"broken": false, "layers": [{"hp": 1000, "broken": false}]},
	}
	ctx.s.stub.units.b["parts"] = [
		{"id": "first", "functions": ["core"], "layers": [{"type": "structure", "hp": 20}]},
		{"id": "second", "functions": ["core"], "layers": [{"type": "structure", "hp": 20}, {"type": "component", "hp": 200}]},
		{"id": "trunk", "functions": [], "layers": [{"type": "structure", "hp": 1000}]},
	]
	for kind: String in ["killTarget", "capture"]:
		ctx.s.rt["objectives"] = [_objective(kind, {"unit": "b"})]
		t.eq(_mode(_decide(t, ctx, {"lastRound": 12, "damageRate": 15}, kind)), null, "只估兩核心至末結構層")
		t.eq(_mode(_decide(t, ctx, {"lastRound": 12, "damageRate": 10}, kind)), "retreat", "合計兩核心")
	ctx.s.rt["objectives"] = [_objective("eliminate", {"unit": "b"})]
	t.eq(_mode(_decide(t, ctx, {"lastRound": 12, "damageRate": 15}, "殲滅")), "retreat", "殲滅估全身")
	ctx.s.rt["objectives"] = [_objective("killTarget", {"unit": "b"})]
	ctx["view"] = ctx.s.duplicate(true)
	ctx.view.units.b.parts.first["broken"] = true
	t.eq(_mode(_decide(t, ctx, {"lastRound": 12, "damageRate": 10}, "已毀核心")), null, "快照已毀核心略過")
	ctx.view.units.b.parts.erase("second")
	t.eq(_mode(_decide(t, ctx, {"lastRound": 12, "damageRate": 15}, "核心缺快照")), "retreat", "缺部位情報退回全身估算")
	ctx.view.units.erase("b")
	t.eq(_mode(_decide(t, ctx, {"lastRound": 12, "damageRate": 0}, "目標隱藏")), null, "隱藏斬首目標不能宣告不可達")


static func _exit_routes(t: RefCounted, ctx: Dictionary) -> void:
	var s: Dictionary = ctx.s
	s.units.a["pos"] = {"x": 9, "y": 2}
	s.units.mate["pos"] = {"x": 0, "y": 2}
	s.rt["maxRounds"] = 16
	ctx.params = {"intentGiveUpRatio": 100, "intentTravelPerRound": 1, "intentExitReserve": 0}
	for kind: String in ["escort", "reachExit"]:
		s.rt["objectives"] = [_objective(kind, {"unit": "a"})]
		s.rt["exitsBySlot"] = {"blue": [{"x": 10, "y": 2}], "red": [{"x": 0, "y": 2}]}
		t.eq(_mode(_decide(t, ctx, {}, kind + " 近出口")), null, "用任務出入口及受護者位置")
		s.rt.exitsBySlot["blue"] = [{"x": 0, "y": 2}]
		t.eq(_mode(_decide(t, ctx, {}, kind + " 遠出口")), "retreat", "最近友軍不可冒當目標")
	s.units.mate["owner"] = "ally"
	s.units.mate["pos"] = {"x": 11, "y": 2}
	s.rt["exits"] = []
	s.rt["exitsBySlot"] = {"ally": [{"x": 11, "y": 2}]}
	s.rt["objectives"] = [_objective("escort", {"unit": "mate"})]
	t.eq(_mode(_decide(t, ctx, {}, "跨 owner")), null, "owner 合法撤離完成 escort")
	s.rt.exitsBySlot["ally"] = []
	t.eq(_mode(_decide(t, ctx, {}, "跨 owner 空出口")), "retreat", "無合法出口則不可達")
	s.rt.unitStatus["mate"] = "retreated"
	t.eq(_mode(_decide(t, ctx, {}, "跨 owner 已撤離")), null, "已撤離不需出口")
	s.rt.objectives[0]["kind"] = "reachExit"
	t.eq(_mode(_decide(t, ctx, {}, "reachExit 不同 owner")), "retreat", "reachExit 必須同 owner")
	s.rt.objectives[0] = _objective("escort", {"units": ["b", "mate"]})
	ctx.params["intentGiveUpLoss"] = 0
	ctx["view"] = s.duplicate(true)
	ctx.view.units.erase("b")
	ctx.view.rt.unitStatus.erase("b")
	s.rt.unitStatus["b"] = "dead"
	t.eq(_mode(_decide(t, ctx, {}, "隱藏退場")), null, "不偷讀 s 中死亡")
	ctx.view.rt.unitStatus["mate"] = "dead"
	t.eq(_mode(_decide(t, ctx, {}, "可見死亡")), "retreat", "可見死亡不被未知目標掩蓋")
	s.units.erase("mate")
	ctx.view.units.erase("mate")
	ctx.view.rt.unitStatus.erase("mate")
	t.eq(_mode(_decide(t, ctx, {}, "目標不存在")), "retreat", "不存在 ID 公開判不可達")


static func _leadership(t: RefCounted, ctx: Dictionary) -> void:
	var s: Dictionary = ctx.s
	var memory: Dictionary = {}
	s.units.mate["controlMode"] = "pilot"
	s.rt.commander["mate"] = "p-mate"
	s.persons["p-mate"] = {"morale": "steady", "attrsBase": {"resolve": 90}, "level": 1, "pools": {}, "contribs": []}
	t.eq(Intent.select_commander(ctx), "mate", "人類指揮順位")
	_hurt(ctx, "a", 0.25)
	s.rt["maxRounds"] = 30
	t.eq(_mode(_decide(t, ctx, memory, "輪替")), "regroup", "有友軍頂上才輪替")
	s["round"] += 2
	_hurt(ctx, "a", 1)
	t.eq(_mode(_decide(t, ctx, memory, "輪替結束")), null, "恢復後回前線")
	s.rt.unitStatus["mate"] = "dead"
	ctx.params["humanCommanderScatter"] = 1
	t.eq(_mode(_decide(t, ctx, memory, "指揮陣亡")), "retreat", "指揮失落依散兵參數")
	ctx.params.humanCommanderScatter = 0
	t.eq(_mode(_decide(t, ctx, memory, "退化本能")), "instinct", "不潰散的單位轉 instinct")
	t.eq(memory.get("retreat"), null, "指揮陣亡不是全軍撤退記憶")
	s.rt.unitStatus["mate"] = "active"
	s.stub.units.mate["tags"] = ["kaiju", "spawner", "anchored"]
	s.stub.units.a["tags"] = ["kaiju"]
	t.eq(Intent.infer_intent(ctx).kind, "guardNest", "母體物種意圖")
	t.eq(Intent.mobile(ctx.q, s, "mate"), false, "母體固定")
	var retreat := _decide(t, ctx, {"retreat": true}, "固定母體")
	t.eq(_mode(retreat, "mate"), null, "母體不跟隨撤離")
	t.eq(_mode(retreat), "retreat", "可動護衛仍撤")
	s.stub.units.mate["tags"] = ["kaiju", "territorial"]
	t.eq(Intent.infer_intent(ctx).kind, "hold", "領地物種意圖")
	s.stub.units.mate["tags"] = ["kaiju"]
	t.eq(Intent.infer_intent(ctx).kind, "hunt", "捕獵物種意圖")


static func _individual(t: RefCounted, ctx: Dictionary) -> void:
	var s: Dictionary = ctx.s
	s["round"] = 1
	_hurt(ctx, "a", 0.1)
	s.persons.pa["morale"] = "breaking"
	for stimulus: Dictionary in [
		{"type": "Miss", "payload": {"unit": "b", "target": "a"}},
		{"type": "LayerDamaged", "payload": {"unit": "a", "amount": 10}},
		{"type": "MoraleChanged", "payload": {"person": "pa", "from": "shaken", "to": "breaking"}},
	]:
		s.log["events"] = [{"seq": 0, "round": 1, "type": "Miss", "payload": {"unit": "a", "target": "b"}}]
		t.eq(Intent.individual_retreat(ctx, "a"), false, "進場舊傷、低士氣與單向出手不算受壓")
		s.log.events.append(stimulus.merged({"seq": 1, "round": 1}))
		t.eq(Intent.individual_retreat(ctx, "a"), true, stimulus.type + " 首輪受壓")
	s.log["events"] = []
	ctx.params["individualRetreatMinRound"] = 1
	t.eq(Intent.individual_retreat(ctx, "a"), true, "輪數依 profile")
	s.units.a["controlMode"] = "berserk"
	t.eq(Intent.individual_retreat(ctx, "a"), false, "失控不個體逃跑")
	s.units.a["controlMode"] = "pilot"
	s["round"] = 4
	_hurt(ctx, "a", 0.2)
	s.stub.units.a["tags"] = ["kaiju"]
	t.eq(Intent.individual_retreat(ctx, "a"), true, "重傷怪獸逃離")
	ctx.q.species_profiles["a"] = {"behaviors": [], "params": {"individualFleeHp": 0.1}}
	t.eq(Intent.individual_retreat(ctx, "a"), false, "族門檻生效")
	ctx.params["individualFleeHp"] = 0.3
	t.eq(Intent.individual_retreat(ctx, "a"), true, "陣營參數覆蓋物種")
	ctx.q.species_profiles.clear()


static func _damage_smoothing(t: RefCounted, initial: Dictionary) -> void:
	for alpha: float in [0.0, 1.0]:
		var ctx := initial.duplicate(true)
		ctx["view"] = ctx.s
		var memory: Dictionary = {}
		ctx.s["round"] = 8
		ctx.s.rt["maxRounds"] = 30
		ctx.params = {"intentDamageAlpha": alpha, "intentGiveUpRatio": 100, "intentStallRounds": 1, "intentMinRound": 10}
		_decide(t, ctx, memory, "觀察第一輪")
		ctx.s["round"] = 9
		_hurt(ctx, "b", 0.6)
		_decide(t, ctx, memory, "觀察傷害")
		ctx.s["round"] = 10
		ctx.s.rt["maxRounds"] = 15
		t.eq(_mode(_decide(t, ctx, memory, "追蹤傷害平滑")), "retreat" if alpha == 1 else null, "傷害保留係數啟用")
	var ctx := initial
	ctx.s["round"] = 8
	ctx.s.rt["maxRounds"] = 13
	ctx.params = {"intentGiveUpRatio": 100}
	ctx.s.units["guard"] = ctx.s.units.b.duplicate(true)
	ctx.s.units.guard["id"] = "guard"
	ctx.s.stub.units["guard"] = ctx.s.stub.units.b.duplicate(true)
	ctx.s.rt.unitStatus["guard"] = "active"
	ctx.s.rt["objectives"] = [_objective("killTarget", {"unit": "b"})]
	_hurt(ctx, "b", 0.2)
	t.eq(_mode(_decide(t, ctx, {"lastRound": 8, "damageRate": 10}, "只估指定目標")), null, "不計護衛 HP")
	ctx.s.rt.objectives[0].params["units"] = ["b", "guard"]
	t.eq(_mode(_decide(t, ctx, {"lastRound": 8, "damageRate": 10}, "斬首雙目標")), "retreat", "兩個指定目標都計")
