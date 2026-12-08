extends RefCounted

const Relations = preload("res://game/ops/war/relations.gd")
const Loc = preload("res://game/ops/war/loc.gd")
const Drivers = preload("res://game/ops/war/drivers.gd")
static var _allowed: Dictionary = {}
static var _phases: Dictionary = {}
static var _unknown_driver_checked: bool = false

static func check(t: RefCounted, record: Dictionary, args: Array, before: Array, actual: Variant) -> bool:
	var name: String = record.test
	var method: String = record.name
	if method == "engageFactors" and name.begins_with("抽象公式"):
		t.eq(actual.progress, clamp(0.25 * sqrt(args[0]) * args[1], 0.05, 0.6), "source abstract progress clamp")
		t.eq(actual.loss, clamp(0.12 / args[0], 0.03, 0.25), "source abstract loss clamp")
		t.eq(actual.enemyLoss, clamp(0.2 * args[0], 0.05, 0.4), "source abstract enemy loss clamp")
	if method == "resolveEngage":
		t.eq(args, before, "source resolve preserves operation and RNG")
		if name == "抽象結算不改作戰或 RNG 輸入":
			t.eq(actual.force.supply, 90, "source engage consumes10 supply")
			t.eq(actual.force.units[0].count, 88, "source rounded force count88")
			t.eq(actual.force.units[0].readiness, 0.88, "source force readiness0.88")
			t.eq(actual.enemyStr, 80, "source enemy strength80")
		if name.begins_with("終止："):
			var phases: Dictionary = {"成功": "resolve", "零補給": "aborted", "低戰力": "failed", "潰散": "failed", "耗盡交手天數": "failed"}
			t.eq(actual.phase, phases[name.substr(3)], "source terminal condition " + name)
	if method == "nextRelationState":
		var expected: Dictionary = {"hostile/-25/false/false": "hostile", "tense/-25/false/false": "tense", "neutral/-15/false/false": "neutral", "friendly/-15/false/false": "tense", "friendly/5/false/false": "friendly", "neutral/5/false/false": "neutral", "friendly/45/false/false": "friendly", "friendly/45/true/false": "allied", "hostile/-70/false/false": "hostile", "hostile/-70/false/true": "war", "war/90/true/false": "war"}
		if name.begins_with("滯後 "): t.eq(actual, expected[name.substr(3)], "source relation hysteresis " + name)
		if name == "停火才可離開 war": t.eq(actual, "hostile", "source ceasefire permits exit from war")
	if args.is_empty() or not args[0] is Dictionary or not args[0].has("factions"): return true
	var s: Dictionary = args[0]
	var old: Dictionary = before[0]
	if method == "initWar":
		if name.contains("每對人類"):
			var humans: int = 0
			for f: Dictionary in args[1].world.all("faction-ops"):
				var core: Dictionary = args[1].db.require_def("faction", f.faction)
				if core.ok and core.value.tags.has("human") and not f.faction.ends_with("/migrant-crew"): humans += 1
			t.eq(s.relations.size(), humans * (humans - 1) / 2, "source each human faction pair once")
			for r: Dictionary in s.relations.values(): t.ok(r.a < r.b and not (r.a + r.b).contains("migrant") and not (r.a + r.b).contains("insects"), "source no self/player/kaiju relation")
		if name.contains("獨立 seed"):
			t.eq(s.rng, old.rng, "source war initialization preserves main RNG")
			if old.has("warRng"): t.eq(s.warRng, old.warRng, "source independent war seed reproducible")
		if name.contains("沒有 war 內容") and args[1].world.all("forces").is_empty(): t.eq(s, old, "source missing war content creates no fields")
	if name.begins_with("march 逐日") and method == "marchStep":
		t.eq(args[2].pos.map, before[2].pos.map, "source march retains map")
		t.ok(args[2].path.size() < before[2].path.size(), "source march advances along path")
	if name == "跨圖路徑拒絕" and method == "marchPath": t.eq(actual, null, "source no cross-map marching path")
	if name.begins_with("發起門檻") and method == "operationAllowed":
		if not _allowed.has(name): _allowed[name] = []
		_allowed[name].append(actual)
		if _allowed[name].size() == 2: t.eq(_allowed[name], [true, false], "source operation gate accepts then rejects " + name)
	if name.begins_with("階段 muster"):
		if not _phases.has(name): _phases[name] = {}
		if method == "startOperation" and actual != null: _phases[name][actual.phase] = true
		if method == "operationsDaily2c":
			for op: Dictionary in s.operations.values(): _phases[name][op.phase] = true
			if s.clock.day == 29:
				for phase: String in ["muster", "engage", "resolve", "aftermath", "done"]: t.ok(_phases[name].has(phase), "source observed operation phase " + phase)
				t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "OperationPhase" and e.payload.get("phase") == "march"), "source march phase emitted")
				t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "PlaceTransferred"), "source successful seizure transfers place")
				for op: Dictionary in s.operations.values():
					var at: Dictionary = Loc.place_at(s, args[1], op.target.loc)
					if at.ok: t.ok(s.factions[op.actor].territoryNow.has(at.value) and not s.factions[op.target.faction].territoryNow.has(at.value), "source seizure updates both territories")
					t.eq(s.factions[op.actor].ops.size(), 0, "source completed operation removed from faction")
	if name == "失敗回收部隊且只結算一次" and method == "operationsDaily2c":
		t.eq(s.operations.values()[0].phase, "failed", "source failed operation terminal")
		t.eq(s.log.filter(func(e: Dictionary) -> bool: return e.type == "OperationFailed").size(), 1, "source failed operation settled once")
	if name == "超過45天退兵" and method == "operationsDaily2c": t.eq(s.operations.values()[0].phase, "aborted", "source max45 days abort")
	if name == "圍堵限大潮前5天且大潮交手" and method == "operationsDaily2c" and s.clock.day == 14:
		var engaged: Array = s.log.filter(func(e: Dictionary) -> bool: return e.type == "OperationEngaged")
		t.ok(not engaged.is_empty(), "source containment engages in spring")
		if not engaged.is_empty(): t.eq(engaged[0].day, 14, "source containment first engage day14")
	if name == "攻堅成功寫 unanchored 與 RiftPhase" and method == "operationsDaily2c":
		t.eq(s.rifts.r.phase, "unanchored", "source assault unanchors rift")
		t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "RiftPhase"), "source assault rift phase event")
	if name == "尋殼改 holder 與勢力殼索引" and method == "operationsDaily2c":
		var op: Dictionary = s.operations.values()[0]
		t.eq(s.shells[op.target.shell].holder, op.actor, "source relic operation transfers shell holder")
		t.ok(s.factions[op.actor].shells.has(op.target.shell), "source shell index updated")
	if name == "條約簽約、到期與守信" and method == "treatiesDaily":
		t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "TreatyExpired"), "source treaty expiry event")
		t.eq(_relation(s, args[1]).treaties.size(), 0, "source expired treaty removed")
	if name == "breakIf 成立會毀約" and method == "treatiesDaily":
		t.ok(_relation(s, args[1]).treaties[0].has("broken"), "source breakIf breaks treaty")
		t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "TreatyBroken"), "source broken treaty event")
	if name.begins_with("外交驅動 ") and method == "drive":
		if not _unknown_driver_checked:
			_unknown_driver_checked = true
			var rejected_state: Dictionary = s.duplicate(true)
			t.eq(Drivers.drive(rejected_state, args[1], "unsupported", args[3], args[4]), {"ok": false, "error": "unknown diplomacy driver: unsupported"}, "source deliberate driver throw becomes Result failure")
			t.eq(rejected_state, s, "source unknown driver rejection preserves state and RNG")
		var r: Dictionary = _relation(s, args[1])
		var kind: String = args[2]
		var expected: Dictionary = {"drift": -28, "border-blight": -34, "shared-threat": -28, "op-success-against": -50, "op-relief": -16, "same-target": -35, "shell-envy": -34.5, "tech-leak": -42, "treaty-honored": -24, "treaty-broken": -60, "alliance-burden": -31}
		if kind == "grievance-decay": t.eq(r.grievances[0].w, 2, "source grievance decay2")
		elif kind == "war-weariness": t.eq(r.weariness, 1, "source war weariness increment1")
		elif kind == "pressure-truce": t.eq(r.weariness, 5, "source pressure truce increment5")
		else: t.eq(r.value, expected[kind], "source diplomacy driver numeric result " + kind)
	if name == "三盟後簽盟權重下降" and method == "allianceWeight": t.eq(actual, 0.2, "source three alliances reduce signing weight")
	if name == "relation API 不立即發 RelationChanged":
		if method == "changeRelation": t.eq(s.log.filter(func(e: Dictionary) -> bool: return e.type == "RelationChanged").size(), 0, "source relation mutation emits no immediate discrete event")
		if method == "flushRelations2":
			for e: Dictionary in s.log.filter(func(event: Dictionary) -> bool: return event.type == "RelationChanged"): t.eq(e.payload.stage, 2, "source discrete relation event emitted at stage2")
	if name == "war 抽牌不消耗原 RNG、同日不重抽" and method == "warActionsDaily2d":
		t.eq(s.rng, old.rng, "source war card preserves main RNG")
		if old.has("actionDrawDays"): t.eq(s.warRng, old.warRng, "source repeated same-day card preserves war RNG")
	if name == "機型池優先 released；補員只用機型池" and method == "forcesDaily":
		var faction: Dictionary = args[1].world.require_def("faction-ops", "faction-ops/residual-league")
		var model: Dictionary = args[1].world.require_def("model", "model/bulwark-i")
		if faction.ok and model.ok: t.eq(s.factions[faction.value.id].forces.units, [{"model": model.value.id, "count": 15, "readiness": 1}], "source replenishment uses released pool only")
	if load("res://tests/godot/ops/war/rnd_assertions.gd").check(t, record, args, before, actual) != true: t.ok(false, "source RnD assertions completed")
	if load("res://tests/godot/ops/war/merc_assertions.gd").check(t, record, args, before, actual) != true: t.ok(false, "source mercenary assertions completed")
	return true

static func _relation(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var a: Dictionary = ctx.world.require_def("faction-ops", "faction-ops/residual-league")
	var b: Dictionary = ctx.world.require_def("faction-ops", "faction-ops/tide-faith")
	return Relations.relation(s, a.value.id, b.value.id)
