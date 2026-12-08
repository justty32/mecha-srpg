extends RefCounted
const Result = preload("res://game/core/result.gd")
const Events = preload("res://game/ops/state/events.gd")

static func is_account(v: Variant) -> bool:
	if not v is String:
		return false
	var regex := RegEx.new()
	regex.compile("^(cash|debt|stock:[A-Za-z0-9][A-Za-z0-9._-]*)$")
	return regex.search(v) != null

static func fold_balances(entries: Array) -> Dictionary:
	var balances := {"cash": 0, "debt": 0}
	for e in entries:
		balances[e.account] = float(balances.get(e.account, 0)) + float(e.delta)
	return balances

static func post(s: Dictionary, ctx: Dictionary, entry: Dictionary) -> Dictionary:
	if not is_account(entry.get("account")) or entry.has("counter") and not is_account(entry.counter) or not (entry.get("delta") is int or entry.get("delta") is float) or not is_finite(float(entry.delta)) or str(entry.get("reason", "")).strip_edges().is_empty():
		return Result.failure("非法帳目")
	if not entry.get("counter"):
		var exists := false
		for e in s.log:
			if Events.event_ref(e) == entry.get("ref"):
				exists = true
		if not exists:
			return Result.failure("外源帳缺少 CampaignEvent ref")
	var balance: float = float(s.ledger.balances.get(entry.account, 0)) + float(entry.delta)
	if not is_finite(balance):
		return Result.failure("帳目溢位")
	if entry.account.begins_with("stock:") and balance < 0:
		return Result.success(false)
	var e: Dictionary = entry.duplicate()
	e["seq"] = s.ledger.entries.size()
	e["day"] = s.clock.day
	var payload := {"seq": e.seq, "account": e.account, "delta": e.delta}
	if e.get("ref"):
		payload["ref"] = e.ref
	s.ledger.entries.append(e)
	s.ledger.balances[e.account] = balance
	var emitted: Dictionary = ctx.emit.call("Posted", payload)
	if not Result.is_ok(emitted):
		return emitted
	return Result.success(true)

static func check_ledger(s: Dictionary) -> Array:
	var errors: Array = []
	var folded := fold_balances(s.ledger.entries)
	var keys: Array = folded.keys()
	for key in s.ledger.balances:
		if key not in keys:
			keys.append(key)
	keys.sort()
	for key in keys:
		var value: Variant = s.ledger.balances.get(key)
		if not is_account(key) or not (value is int or value is float) or not is_finite(float(value)) or value != folded.get(key):
			errors.append("balance mismatch: %s" % key)
		if key.begins_with("stock:") and value != null and value < 0:
			errors.append("negative stock: %s" % key)
	var sources: Array = s.log.map(func(e: Dictionary) -> String: return Events.event_ref(e))
	var running: Dictionary = {}
	for e in s.ledger.entries:
		if not e.get("counter") and (not e.get("ref") or e.ref not in sources):
			errors.append("missing source: %s" % e.seq)
		if not is_account(e.get("account")) or not (e.get("delta") is int or e.get("delta") is float) or not is_finite(float(e.delta)) or e.has("counter") and not is_account(e.counter):
			errors.append("invalid entry: %s" % e.seq)
		running[e.account] = float(running.get(e.account, 0)) + float(e.delta)
		if e.account.begins_with("stock:") and running[e.account] < 0:
			errors.append("negative stock entry: %s" % e.seq)
	return errors
