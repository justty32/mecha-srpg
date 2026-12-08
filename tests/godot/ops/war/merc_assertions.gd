extends RefCounted

const Merc = preload("res://game/ops/war/merc.gd")
const Relations = preload("res://game/ops/war/relations.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
static var _missing_terms_checked: bool = false

static func check(t: RefCounted, record: Dictionary, args: Array, before: Array, actual: Variant) -> bool:
	var name: String = record.test
	var method: String = record.name
	var relevant: Array = ["onMuster", "joinRejection", "cmdAccept", "mercDaily", "supplyBattle", "supplyDaily", "lendMechs", "endOperation", "joinPay", "dropJoin", "playerEngages", "applyOperationBattle"]
	if method not in relevant: return true
	var s: Dictionary = args[0]
	var old: Dictionary = before[0]
	var ctx: Dictionary = args[1]
	if not _missing_terms_checked and ctx.world.get_def("contract", "contract/clear") != null:
		_missing_terms_checked = true
		t.eq(Merc.join_terms(ctx, {"id": "missing", "template": "contract/clear"}), {"ok": false, "error": "missing join terms: missing"}, "source missing join terms throw becomes Result failure")
	if name.begins_with("muster 雙方") and method == "onMuster":
		t.eq(args[2].mercSlots.size(), 2, "source muster offers both sides exactly once")
		t.eq(s.contracts.values().filter(func(c: Dictionary) -> bool: return c.get("operation") == args[2].id).size(), 2, "source repeated muster no extra contracts")
	if name.begins_with("accept 拒絕"):
		var reason: String = name.get_slice(" ", 2)
		if method == "joinRejection": t.eq(actual, "join-" + reason, "source join rejection reason " + reason)
		if method == "cmdAccept":
			t.eq(actual, {"ok": false, "error": "join-" + reason}, "source rejected join CmdResult")
			t.eq(s, old, "source rejected join full state unchanged")
	if name.begins_with("選邊 expired") and method == "cmdAccept":
		var c: Dictionary = s.contracts[args[2].contract]
		var op: Dictionary = s.operations[c.operation]
		t.eq(c.status, "active", "source chosen join active")
		for slot: Dictionary in op.mercSlots:
			var other: Dictionary = s.contracts[slot.contract]
			if other.id == c.id: continue
			t.eq(other.status, "expired", "source opposite side offer expires")
			t.ok(s.factions[other.issuer].memory.any(func(m: Dictionary) -> bool: return m.kind == "refused-us"), "source opposite side remembers refusal")
			t.eq(s.factions[other.issuer].rep, old.factions[other.issuer].rep - 10, "source player join enemy rep minus10")
		t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "ContractAccepted" and e.payload.get("kind") == "join"), "source accepted event identifies join")
	if name.begins_with("轉投七天") and method == "cmdAccept" and s.clock.day == 3:
		var c: Dictionary = s.contracts[args[2].contract]
		var op: Dictionary = s.operations[c.operation]
		t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "Betrayed"), "source switch within seven days betrayal")
		t.eq(s.factions[op.actor].rep, max(-100, old.factions[op.actor].rep - 40 - 15 - 10), "source betrayal reputation chain")
		t.eq(s.flags["blacklist:" + op.actor], 87, "source betrayal blacklist three months")
		t.eq(Relations.relation(s, op.actor, op.target.faction).value, Relations.relation(old, op.actor, op.target.faction).value - 6, "source betrayal faction relation minus6")
	if name == "第八天轉投不背叛" and method == "cmdAccept": t.eq(s.log.filter(func(e: Dictionary) -> bool: return e.type == "Betrayed").size(), 0, "source day8 switch no betrayal")
	if name == "黑名單三潮月到期" and method == "mercDaily":
		for key: String in old.flags:
			if key.begins_with("blacklist:") and old.flags[key] <= s.clock.day: t.eq(s.flags.has(key), false, "source expired blacklist removed")
	if name.begins_with("補給 "):
		var tier: String = name.get_slice(" ", 1)
		if method == "supplyDaily":
			t.eq(s.techHours, 60 if tier == "arsenal" else (16 if tier == "full" else 0), "source daily supply technician hours " + tier)
			t.eq(s.ledger.balances.get("stock:scrap", 0) - old.ledger.balances.get("stock:scrap", 0), 50 if tier == "arsenal" else (20 if tier == "full" else 0), "source daily supply scrap " + tier)
			t.eq(s.ledger.balances.cash, old.ledger.balances.cash, "source faction supply costs no cash")
		if method == "supplyBattle":
			for id: Variant in s.hangar.bays:
				if id == null or not s.mechs.has(id): continue
				for pool: String in s.mechs[id].pools:
					if pool.begins_with("ammo"): t.eq(s.mechs[id].pools[pool].cur, 0 if tier == "none" else s.mechs[id].pools[pool].max, "source supply battle ammunition " + tier)
			if tier == "arsenal": t.ok(not args[3].injected.is_empty(), "source arsenal briefing injected")
	if name == "每日補給只入一次帳" and method == "supplyDaily" and before[2].merc.get("suppliedDay") == s.clock.day: t.eq(s, old, "source daily supply second call pure")
	if name == "field 僅戰後翌日額外醫療" and method == "supplyDaily":
		for id: String in old.roster.persons:
			if old.roster.persons[id].get("pools", {}).get("hp", {}).get("cur") != 1: continue
			if s.clock.day == 0: t.eq(s.roster.persons[id].pools.hp.cur, 1, "source field no same-day medical bonus")
			else: t.ok(s.roster.persons[id].pools.hp.cur > 1, "source field following-day medical bonus")
	if name == "full 額外扣暫時傷時鐘" and method == "supplyDaily":
		for p: Dictionary in s.roster.persons.values():
			for effect: Dictionary in p.effects:
				if effect.uid == 999: t.eq(effect.remaining, 2, "source full supply advances temporary injury clock")
	if name.begins_with("借機限制"):
		if method == "lendMechs":
			t.eq(args[2].loans.size(), 1, "source full supply lends at most one mech")
			t.eq(s.mechs[args[2].loans[0]].owner, "faction", "source loan ownership faction")
		if method == "endOperation":
			for c: Dictionary in s.contracts.values():
				for id: String in c.get("loans", []): t.eq(s.inventory.mechs.has(id), false, "source ended loan returned from inventory")
	if name == "借機流失全價負帳與 rep -20" and method == "endOperation":
		for c: Dictionary in s.contracts.values():
			if not c.get("settled", false): continue
			for loan: Dictionary in c.get("merc", {}).get("loans", {}).values():
				var model: Dictionary = ctx.world.require_def("model", loan.model)
				if model.ok: t.ok(s.ledger.entries.any(func(e: Dictionary) -> bool: return e.reason == "loan-loss" and e.delta == -model.value.cost * 100), "source lost loan charged full price")
			t.eq(s.factions[c.issuer].rep, old.factions[c.issuer].rep - 20, "source lost loan reputation minus20")
	if name.begins_with("pay 使用貢獻比") and method == "joinPay": t.eq(actual, {"pay": 215, "contribution": 0.5}, "source join pay contribution violation and attached loss")
	if name == "抽象殲滅也列入分母" and method == "joinPay": t.eq(actual.contribution, 0.5, "source abstract kills included in denominator")
	if name.begins_with("drop 保留") and method in ["dropJoin", "endOperation"]: t.eq(s.ledger.entries.filter(func(e: Dictionary) -> bool: return e.reason == "join-pay").map(func(e: Dictionary) -> Variant: return e.delta), [100], "source dropped join pays base100 exactly once")
	if name == "參戰須同 Loc 區域且不能航行中" and method == "playerEngages":
		var op: Dictionary = args[2]
		if old.ship.has("path") or old.ship.pos.map != op.force.pos.map: t.eq(actual, false, "source join engagement refuses sailing or other map")
		else:
			t.eq(actual, true, "source join engagement allowed in same location")
			t.eq(s.pendingBattle.operation, op.id, "source pending battle references operation")
	if method == "applyOperationBattle":
		if _battle(t, record, args, before) != true: t.ok(false, "source operation battle assertions completed")
	if method in ["supplyDaily", "supplyBattle", "lendMechs", "endOperation", "dropJoin"]: t.eq(Ledger.check_ledger(s), [], "source mercenary ledger reconciles")
	return true

static func _battle(t: RefCounted, record: Dictionary, args: Array, before: Array) -> bool:
	var s: Dictionary = args[0]
	var old: Dictionary = before[0]
	var sortie: Dictionary = args[2]
	var c: Dictionary = s.contracts[sortie.contract]
	var op: Dictionary = s.operations[c.operation]
	var name: String = record.test
	if name.begins_with("ally 死亡"):
		t.eq(op.force.units[0].count, 10, "source allied and attached deaths update detachment")
		t.eq(c.merc.attachedLoss, 100, "source attached loss charged separately")
		t.eq(c.heads.size(), 0, "source friendly deaths never heads")
	if name.begins_with("敵死亡扣"):
		t.eq(op.enemyStr, 11, "source enemy death lowers abstract strength")
		t.eq(c.merc.playerHeads, 1, "source only player killer contribution")
		t.ok(op.progress > 0 and op.progress <= 0.4, "source player progress capped0.4")
	if name == "失敗降士氣且不推進":
		t.eq(op.force.morale, -1, "source battle loss morale minus1")
		t.eq(op.progress, 0, "source battle loss no progress")
	if name == "三次違令解約並留下 insubordinate":
		t.eq(c.violations, 3, "source three order violations")
		t.eq(c.status, "cancelled", "source three order violations dismiss")
		t.ok(s.factions[op.actor].memory.any(func(m: Dictionary) -> bool: return m.kind == "insubordinate"), "source dismissed mercenary remembered")
	if name == "尋殼私吞與 player-shell 驅動":
		t.eq(s.shells[op.target.shell].holder, "player", "source kept shell holder player")
		t.ok(s.shells[op.target.shell].knownBy.has(c.issuer), "source employer knows kept shell")
		t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "Betrayed" and e.payload.get("reason") == "shell-kept"), "source kept shell betrayal")
		t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "ReputationChanged" and e.payload.get("reason") == "player-shell"), "source custom world getter shell stance penalty")
	if name == "代理曝光同時記雇主關係與玩家聲望":
		t.eq(op.exposed, true, "source player proxy exposure")
		t.ok(Relations.relation(s, op.actor, op.target.faction).value < Relations.relation(old, op.actor, op.target.faction).value, "source exposure changes employer relation")
		t.ok(s.log.any(func(e: Dictionary) -> bool: return e.type == "ProxyExposed"), "source proxy exposed event")
	return true
