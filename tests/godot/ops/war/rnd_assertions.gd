extends RefCounted

const Rng = preload("res://game/core/rng.gd")
const Rnd = preload("res://game/ops/war/rnd.gd")
const Relations = preload("res://game/ops/war/relations.gd")
static var _sampled: bool = false
static var _leaked: int = 0

static func check(t: RefCounted, record: Dictionary, args: Array, before: Array, actual: Variant) -> bool:
	var name: String = record.test
	var method: String = record.name
	var relevant: Array = ["rndIncome", "rndCandidates", "modelAvailable", "rndMonthly2f", "syncLineages", "treatiesDaily", "signTreaty", "leakModel", "factionModelPool", "modelVisibleAt", "replenishWeight", "onOperationSuccess", "initRnd"]
	if method not in relevant: return true
	var s: Dictionary = args[0]
	var old: Dictionary = before[0]
	var ctx: Dictionary = args[1]
	if method in ["rndIncome", "rndCandidates", "modelAvailable", "factionModelPool", "modelVisibleAt", "replenishWeight"]: t.eq(s, old, "source RnD query preserves full state")
	if name.begins_with("income：") and method == "rndIncome":
		var f: Dictionary = s.factions[args[2]]
		var base: Dictionary = {"state": 12, "company": 10, "city": 5, "guild": 1, "band": 1}
		t.eq(actual, base[f.scaleNow] if f.rnd.lineages.is_empty() else 9, "source RnD income scale and penalties")
	if name.begins_with("可選池：") and method == "rndCandidates":
		var target: Dictionary = ctx.world.require_def("model", "model/longspear-v7" if name.contains("前置") else "model/union-fr8")
		if target.ok:
			var rnd: Dictionary = s.factions[args[2]].rnd
			var expected: bool
			if name.contains("前置"):
				var prerequisite: Dictionary = ctx.world.require_def("model", "model/longspear-v4")
				expected = prerequisite.ok and rnd.released.has(prerequisite.value.id)
			else:
				var lineage: Dictionary = ctx.world.require_def("lineage", "lineage/xingtian")
				expected = lineage.ok and rnd.lineages.has(lineage.value.id) and not rnd.stalled.has(lineage.value.id)
			t.eq(actual.any(func(m: Dictionary) -> bool: return m.id == target.value.id), expected, "source all prerequisites and active lineage required")
	if name.begins_with("首次登場") and method == "modelAvailable":
		var model: Dictionary = args[3]
		var expected: bool = s.clock.month >= model.availableFrom.month if model.availableFrom.has("month") else bool(s.flags.get(model.availableFrom.event, 0))
		t.eq(actual, expected, "source month availability or resolved event flag")
	if name == "研發只在潮月第1天加點，不消耗主 rng" and method == "rndMonthly2f":
		t.eq(s.factions, old.factions, "source non-month-start no RnD points")
		t.eq(s.warRng, old.warRng, "source non-month-start no war RNG")
		t.eq(s.rng, old.rng, "source RnD never uses main RNG")
	if name.begins_with("點數逐月") and method == "rndMonthly2f":
		var faction: Dictionary = ctx.world.require_def("faction-ops", "faction-ops/residual-league")
		var model: Dictionary = ctx.world.require_def("model", "model/longspear-v7")
		if faction.ok and model.ok:
			var rnd: Dictionary = s.factions[faction.value.id].rnd
			t.eq(rnd.points, 0, "source RnD points transferred once")
			if old.factions[faction.value.id].get("rndProgress", {}).get("lastDay") == s.clock.day: t.eq(s, old, "source same-day RnD no-op")
			elif s.clock.day == 84:
				t.ok(rnd.released.has(model.value.id), "source third month releases researched model")
				t.eq(rnd.has("current"), false, "source released project removed")
				t.eq(s.log.filter(func(e: Dictionary) -> bool: return e.type == "ModelReleased" and e.payload.get("model") == model.value.id).size(), 1, "source model released once")
	if name.begins_with("取殼後恰滿") and method == "treatiesDaily":
		var faction: Dictionary = ctx.world.require_def("faction-ops", "faction-ops/residual-league")
		var lineage: Dictionary = ctx.world.require_def("lineage", "lineage/old-array")
		if faction.ok and lineage.ok:
			t.eq(s.factions[faction.value.id].rnd.lineages.has(lineage.value.id), s.clock.day >= 66, "source shell acquired day10 opens at66")
			if s.clock.day == 66: t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "LineageOpened" and e.day == 66 and e.payload.get("lineage") == lineage.value.id), "source shell lineage event exact day")
	if name.begins_with("失殼停研") and method == "rndMonthly2f":
		var faction: Dictionary = ctx.world.require_def("faction-ops", "faction-ops/residual-league")
		var target: Dictionary = ctx.world.require_def("model", "model/union-fr8")
		if faction.ok and target.ok:
			t.eq(s.factions[faction.value.id].rndProgress.suspended[target.value.id], 4, "source shell loss preserves suspended progress4")
			t.eq(s.factions[faction.value.id].rnd.released.has(target.value.id), false, "source stalled project not released")
			t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "ModelReleased" and e.payload.get("faction") == faction.value.id), "source other lineages continue research")
	if name.begins_with("重新取得殼") and method == "syncLineages" and s.clock.day >= 2:
		var faction: Dictionary = ctx.world.require_def("faction-ops", "faction-ops/residual-league")
		var lineage: Dictionary = ctx.world.require_def("lineage", "lineage/xingtian")
		if faction.ok and lineage.ok: t.eq(s.factions[faction.value.id].rnd.stalled.has(lineage.value.id), s.clock.day < 58, "source reacquired shell waits two months")
	if name.begins_with("流出改campaign") and method == "leakModel":
		var model: Dictionary = ctx.world.require_def("model", args[2])
		if model.ok:
			t.eq(model.value.generic, false, "source leak never changes immutable generic definition")
			t.eq(model.value.exportPolicy, "restricted", "source leak never changes immutable export policy")
			t.eq(s.models[model.value.id].genericSince, s.clock.day, "source campaign records generic release day")
			if old.models[model.value.id].has("genericSince"): t.eq(s.log, old.log, "source repeated leak emits nothing")
	if name.begins_with("licensed 友好") and method == "modelVisibleAt":
		var model: Dictionary = args[2]
		var owner: Dictionary = ctx.world.require_def("faction-ops", "faction-ops/tide-faith")
		var maker: Variant = Relations.faction_id(s, ctx, model.maker)
		var r: Variant = Relations.relation(s, maker, owner.value.id) if maker != null and owner.ok else null
		var friendly: bool = r != null and r.state == "friendly"
		t.eq(actual, s.models.has(model.id) and model.exportPolicy == "licensed" and friendly, "source licensed friendly versus restricted/unreleased visibility")
	if name.begins_with("流出改campaign") and method == "factionModelPool":
		var model: Dictionary = ctx.world.require_def("model", "model/union-fr7")
		if model.ok: t.ok(actual.has(model.value.id), "source every faction receives leaked generic model")
	if name.begins_with("補員權重") and method == "replenishWeight" and not _sampled:
		_sampled = true
		var older: Dictionary = ctx.world.require_def("model", "model/bulwark-i")
		var fresh: Dictionary = ctx.world.require_def("model", "model/longspear-v1")
		if older.ok and fresh.ok:
			var a: Dictionary = Rnd.replenish_weight(s, ctx, older.value)
			var b: Dictionary = Rnd.replenish_weight(s, ctx, fresh.value)
			if a.ok and b.ok:
				t.eq(a.value / b.value, 11, "source old:new replenish weight11")
				var seeded: Dictionary = Rng.create_rng(10)
				var count: int = 0
				for _i: int in range(500):
					var draw: Dictionary = Rng.pick_weighted(seeded.value, [older.value, fresh.value], func(m: Dictionary) -> float: return a.value if m.id == older.value.id else b.value)
					if not draw.ok: t.ok(false, "source weighted replenish draw"); break
					if draw.value.id == older.value.id: count += 1
				t.ok(count > 400, "source500 replenish draws favor older model")
	if name.begins_with("補員權重") and method == "replenishWeight" and args[2].role == "captain": t.eq(actual, 0, "source captain replenishment weight zero")
	if name.begins_with("無對應隊長機") and method == "onOperationSuccess":
		var captain: Dictionary = ctx.world.require_def("model", "model/union-futu")
		if captain.ok:
			var found: Array = args[2].force.units.filter(func(u: Dictionary) -> bool: return u.model == captain.value.id)
			if found.is_empty(): t.eq(s.warRng, old.warRng, "source no captain candidate consumes no RNG")
			else:
				t.eq(found[0].count, 1, "source creates exactly one captain")
				t.eq(args[2].contributions[args[2].actor].filter(func(u: Dictionary) -> bool: return u.model == captain.value.id)[0].count, 1, "source captain assigned to returning actor")
	if name.begins_with("trade 連續") and method == "treatiesDaily":
		var model: Dictionary = ctx.world.require_def("model", "model/union-fr7")
		if model.ok:
			if s.clock.day == 172: t.eq(s.models[model.value.id].has("genericSince"), false, "source trade before six months does not leak")
			if s.clock.day == 173: t.eq(s.models[model.value.id].genericSince, 173, "source trade leaks at exact six months")
	if name.begins_with("毀約不產生") and method == "treatiesDaily":
		var model: Dictionary = ctx.world.require_def("model", "model/union-fr7")
		if model.ok: t.eq(s.models[model.value.id].has("genericSince"), false, "source broken treaty does not leak")
	if name.begins_with("shell-pact 雙方"):
		var league: Dictionary = ctx.world.require_def("faction-ops", "faction-ops/residual-league")
		var tide: Dictionary = ctx.world.require_def("faction-ops", "faction-ops/tide-faith")
		var xingtian: Dictionary = ctx.world.require_def("lineage", "lineage/xingtian")
		var robe: Dictionary = ctx.world.require_def("lineage", "lineage/tide-robe")
		if league.ok and tide.ok and xingtian.ok and robe.ok:
			if method == "signTreaty":
				t.ok(s.factions[tide.value.id].rnd.lineages.has(xingtian.value.id), "source shell pact shares Xingtian lineage")
				t.ok(s.factions[league.value.id].rnd.lineages.has(robe.value.id), "source shell pact shares tide robe lineage")
			if method == "treatiesDaily":
				var model: Dictionary = ctx.world.require_def("model", "model/union-fr7")
				if model.ok: t.eq(s.models[model.value.id].genericSince, 56, "source expired shell pact leaks licensed model")
				t.ok(s.factions[tide.value.id].rnd.stalled.has(xingtian.value.id), "source expired pact stalls nonheld lineage")
	if name.begins_with("成功襲擾maker") and method == "onOperationSuccess":
		t.eq(s.rng, old.rng, "source workshop tech leak preserves main RNG")
		var fresh_events: Array = s.log.slice(old.log.size()).filter(func(e: Dictionary) -> bool: return e.type == "TechLeaked")
		_leaked += fresh_events.size()
		if s.warRng == old.warRng: t.ok(_leaked > 0, "source twelve war seeds include a workshop leak")
	if name == "初始化研發不消耗任一rng" and method == "initRnd":
		t.eq(s.rng, old.rng, "source initRnd preserves main RNG")
		t.eq(s.warRng, old.warRng, "source initRnd preserves war RNG")
	return true
