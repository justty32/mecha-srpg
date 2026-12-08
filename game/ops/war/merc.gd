extends RefCounted

const Result = preload("res://game/core/result.gd")
const JsNumber = preload("res://game/core/js_number.gd")

static func merc_rules(ctx: Dictionary, c: Dictionary) -> Dictionary:
	var def: Dictionary = ctx.world.require_def("contract", c.template)
	if not Result.is_ok(def): return def
	return Result.success(def.value.mercRules)

static func join_terms(ctx: Dictionary, c: Dictionary) -> Dictionary:
	var terms: Variant = c.get("merc", {}).get("terms")
	if terms == null:
		var def: Dictionary = ctx.world.require_def("contract", c.template)
		if not Result.is_ok(def): return def
		terms = def.value.get("join")
	if terms == null: return Result.failure("missing join terms: " + c.id)
	return Result.success(terms)

static func join_operation(s: Dictionary, c: Dictionary) -> Variant: return s.get("operations", {}).get(c.get("operation", ""))
static func join_force(s: Dictionary, c: Dictionary, op: Dictionary) -> Dictionary: return s.factions[c.issuer].forces if c.get("side") == "target" else op.force

static func player_strength(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var configs: Array = ctx.world.all("forces")
	var gp: Dictionary = configs[0].gp if not configs.is_empty() else {}
	var ids: Array = []
	for id: Variant in s.hangar.bays + s.restraint.slots:
		if not ids.has(id): ids.append(id)
	var power: float = 0
	for id: Variant in ids:
		var mech: Variant = s.mechs.get(id) if id != null and id != "" else null
		if mech == null or s.hangar.dormant.has(id): continue
		var broken: bool = true
		for p: Dictionary in mech.parts.values():
			if not p.broken: broken = false; break
		if broken: continue
		var frame: Dictionary = ctx.db.require_def("frame", mech.frame)
		if not Result.is_ok(frame): return frame
		power += gp.get(frame.value.grade, 0)
	return Result.success(power)

static func on_muster(s: Dictionary, ctx: Dictionary, op: Dictionary) -> Dictionary: return load("res://game/ops/war/merc_muster.gd").on_muster(s, ctx, op)
static func join_rejection(s: Dictionary, ctx: Dictionary, c: Dictionary) -> Dictionary: return load("res://game/ops/war/merc_muster.gd").join_rejection(s, ctx, c)
static func accept_join(s: Dictionary, ctx: Dictionary, c: Dictionary, ask: Variant = null) -> Dictionary: return load("res://game/ops/war/merc_muster.gd").accept_join(s, ctx, c, ask)
static func rep(s: Dictionary, ctx: Dictionary, id: Variant, amount: float, reason: String) -> Dictionary: return load("res://game/ops/war/merc_diplomacy.gd").rep(s, ctx, id, amount, reason)
static func join_diplomacy(s: Dictionary, ctx: Dictionary, c: Dictionary, op: Dictionary) -> Dictionary: return load("res://game/ops/war/merc_diplomacy.gd").join_diplomacy(s, ctx, c, op)
static func betray(s: Dictionary, ctx: Dictionary, c: Dictionary, beneficiary: Variant, reason: String) -> Dictionary: return load("res://game/ops/war/merc_diplomacy.gd").betray(s, ctx, c, beneficiary, reason)
static func merc_daily(s: Dictionary, ctx: Dictionary) -> Dictionary: return load("res://game/ops/war/merc_muster.gd").merc_daily(s, ctx)
static func player_engages(s: Dictionary, ctx: Dictionary, op: Dictionary) -> Dictionary: return load("res://game/ops/war/merc_muster.gd").player_engages(s, ctx, op)
static func join_pay(s: Dictionary, ctx: Dictionary, c: Dictionary, op: Dictionary, dropped: bool = false) -> Dictionary: return load("res://game/ops/war/merc_settle.gd").join_pay(s, ctx, c, op, dropped)
static func drop_join(s: Dictionary, ctx: Dictionary, c: Dictionary) -> Dictionary: return load("res://game/ops/war/merc_settle.gd").drop_join(s, ctx, c)
static func on_operation_end(s: Dictionary, ctx: Dictionary, op: Dictionary) -> Dictionary: return load("res://game/ops/war/merc_settle.gd").on_operation_end(s, ctx, op)
static func apply_operation_battle(s: Dictionary, ctx: Dictionary, sortie: Dictionary, result: Dictionary) -> Dictionary: return load("res://game/ops/war/merc_battle.gd").apply_operation_battle(s, ctx, sortie, result)

static func force_unit_id(sortie: String, side: String, model: String, index: float, attached: bool = false) -> String:
	var encoded: String = model.uri_encode()
	for entry: Array in [["%21", "!"], ["%27", "'"], ["%28", "("], ["%29", ")"], ["%2A", "*"]]: encoded = encoded.replace(entry[0], entry[1])
	var index_text: String
	if is_nan(index): index_text = "NaN"
	elif is_inf(index): index_text = "Infinity" if index > 0 else "-Infinity"
	else: index_text = JsNumber.format_number(index)
	return "%s/force/%s/%s/%s%s" % [sortie, side, encoded, index_text, "/attached" if attached else ""]

static func force_unit_model(id: String) -> Dictionary:
	var pattern: RegEx = RegEx.new(); pattern.compile("/force/(?:friend|enemy)/([^/]+)/[0-9]+(?:/attached)?$")
	var matched: RegExMatch = pattern.search(id)
	if matched == null: return Result.success(null)
	var encoded: String = matched.get_string(1)
	var bytes: PackedByteArray = []
	var i: int = 0
	while i < encoded.length():
		if encoded[i] != "%": bytes.append_array(encoded[i].to_utf8_buffer()); i += 1; continue
		if i + 2 >= encoded.length(): return Result.failure("URI malformed")
		var hex: String = encoded.substr(i + 1, 2)
		if not hex.is_valid_hex_number(false): return Result.failure("URI malformed")
		bytes.append(hex.hex_to_int()); i += 3
	# decodeURIComponent 拒絕非最短、代理碼元、超出 Unicode 及截斷 UTF-8。
	i = 0
	while i < bytes.size():
		var first: int = bytes[i]
		if first < 0x80: i += 1; continue
		var count: int = 2 if first >= 0xc2 and first <= 0xdf else (3 if first >= 0xe0 and first <= 0xef else (4 if first >= 0xf0 and first <= 0xf4 else 0))
		if count == 0 or i + count > bytes.size(): return Result.failure("URI malformed")
		for j: int in range(1, count):
			if bytes[i + j] < 0x80 or bytes[i + j] > 0xbf: return Result.failure("URI malformed")
		if (first == 0xe0 and bytes[i + 1] < 0xa0) or (first == 0xed and bytes[i + 1] >= 0xa0) or (first == 0xf0 and bytes[i + 1] < 0x90) or (first == 0xf4 and bytes[i + 1] >= 0x90): return Result.failure("URI malformed")
		i += count
	return Result.success(bytes.get_string_from_utf8())
