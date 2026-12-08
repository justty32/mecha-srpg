extends RefCounted

const Ledger = preload("res://game/ops/state/ledger.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func _snapshot_independent(t: RefCounted, s: Dictionary, c: Dictionary) -> void:
	var copied: Dictionary = Clone.clone_value(c.target.snapshot)
	if not copied.ok: t.ok(false, "source contract snapshot copied"); return
	var rift: Dictionary = s.rifts[c.target.rift]
	var width: Variant = rift.width; var age: Variant = rift.anchorAge; var phase: Variant = rift.phase
	rift.width = "B"; rift.anchorAge = 9; rift.phase = "unanchored"
	t.eq(c.target.snapshot, copied.value, "source offered snapshot independent of changed rift")
	rift.width = width; rift.anchorAge = age; rift.phase = phase

static func check(t: RefCounted, record: Dictionary, args: Array, before: Array, actual: Variant) -> bool:
	var name: String = record.test
	var method: String = record.name
	if name == "contracts：談判成功／失敗、厭煩撤回與純函式 RNG" and method == "negotiate":
		t.eq(args, before, "source negotiation preserves input state and RNG")
		if before[0].issuerRep == 100:
			t.eq(actual.success, true, "source negotiation success")
			t.eq(actual.state.contract.annoyance, 1, "source successful annoyance 1")
			t.eq(actual.state.contract.terms.total, before[0].contract.terms.total * 1.1, "source negotiated raise 10 percent")
		else:
			t.eq(actual.success, false, "source negative reputation fails negotiation")
			if before[0].contract.annoyance == 0: t.eq(actual.state.contract.annoyance, 2, "source failed annoyance 2")
			else:
				t.eq(actual.withdrawn, true, "source annoyance withdraws")
				t.eq(actual.state.contract.status, "cancelled", "source withdrawal cancels")
	if name == "contracts：offered 快照獨立、並行接受、到期與取消追回預付":
		if method == "offerContract" and actual != null:
			if args[2] == "contract/clear": _snapshot_independent(t, args[0], actual)
			t.ok(is_same(actual, args[0].contracts[actual.id]), "source offer returns stored contract identity")
			var advance: Variant = actual.terms.advance
			actual.terms["advance"] = advance + 1
			t.eq(args[0].contracts[actual.id].terms.advance, advance + 1, "source returned contract terms mutation reaches stored contract")
			actual.terms["advance"] = advance
			t.eq(args[0].contracts[actual.id].terms.advance, advance, "source contract mutation probe restores stored terms")
		if method == "cmdAccept":
			t.eq(actual.get("ok"), true, "source concurrent acceptance succeeds")
			t.eq(args[0].contracts[args[2].contract].status, "active", "source contracts accepted concurrently")
		if method == "cmdDrop":
			if before[0].contracts[args[2].contract].get("settled", false):
				t.eq(actual.get("ok"), false, "source second drop rejected")
				t.eq(args[0], before[0], "source second drop preserves complete state")
			else:
				t.eq(actual.get("ok"), true, "source first drop succeeds")
				t.eq(args[0].ledger.balances.cash, 0, "source drop recovers available cash")
				t.eq(args[0].ledger.balances.debt, 24150, "source drop records unrecovered advance debt")
		if method == "contractsDaily2":
			t.ok(not args[0].contracts.is_empty(), "source daily actions create offered contracts")
			t.eq(args[0].pendingContracts.size(), 0, "source daily board drains pending contracts")
		if method == "contractsDaily7":
			for c: Dictionary in args[0].contracts.values():
				if before[0].contracts[c.id].status == "active": t.eq(c.status, "failed", "source overdue active contract fails")
			t.eq(Ledger.check_ledger(args[0]), [], "source expiry ledger reconciles")
	if name == "contracts：同一單位一頭、部分成功半額、付款與 rep 只結一次":
		if method == "tallyHeads":
			t.eq(actual, 1 if before[0].heads.is_empty() else 2, "source duplicate deaths count exactly one then two heads")
		if method == "settleContract":
			var c: Dictionary = args[0].contracts[args[2]]
			t.eq(args[0].ledger.balances.cash, 1200 + (c.terms.total + 20) / 2.0, "source partial contract pays half including heads")
			t.eq(args[0].factions[c.issuer].rep, 5, "source completion reputation applied once")
			t.eq(Ledger.check_ledger(args[0]), [], "source completion ledger reconciles")
			if before[0].contracts[args[2]].get("settled", false): t.eq(args[0], before[0], "source second settlement preserves complete state")
	if name.begins_with("契約板：") and method == "contractsDaily2":
		var contracts: Array = args[0].contracts.values()
		t.ok(not contracts.is_empty(), "source board offers a contract")
		if name.contains("失守領地") and not contracts.is_empty():
			var place: Dictionary = args[1].world.require_def("place", "place/singapore")
			if place.ok: t.eq(contracts[0].target.place, place.value.id, "source board uses available Singapore territory")
			t.eq(contracts[0].status, "offered", "source repeat board retains offer")
		if name.contains("節點委託") and not contracts.is_empty(): t.eq(contracts[0].target.has("rift"), false, "source node contract needs no rift")
	if name.contains("不可達拒收") and method == "cmdAccept" and args[1].world.all("lane").is_empty():
		t.eq(actual, {"ok": false, "error": "unreachable"}, "source board rejects unreachable acceptance")
		t.eq(args[0], before[0], "source unreachable acceptance is pure")
	elif name.contains("不可達拒收") and method == "cmdAccept":
		t.eq(actual,{"ok":true},"source reachable node contract accepts")
	if name.contains("不可達拒收") and method == "render":
		var contract: Dictionary=args[0].contracts.values()[0]
		var disabled: bool=false
		for action: Dictionary in actual.actions:
			if action.cmd.v=="accept" and action.cmd.get("contract")==contract.id:
				disabled=bool(action.get("disabled",false)); break
		t.ok(disabled,"source board rendered unreachable accept action disabled")
	return true
