extends RefCounted
const Ids = preload("res://game/core/ids.gd")
const Num = preload("res://game/core/numexpr.gd")
const Ledger = preload("res://game/ops/state/ledger.gd")
const Cond = preload("res://game/ops/content/cond.gd")
const Loader = preload("res://game/ops/content/load.gd")
const NumberText = preload("res://game/core/number_text.gd")
const EFFECT_KEYS := ["blightShift", "lordChoice", "spawnActor", "setGoal", "reveal", "startOperation", "opProgress", "transferPlace", "transferShell", "relation", "treaty", "declareWar", "leakModel", "forceLoss", "ledger", "rep", "flag", "mood", "techHours", "spawnContract", "spawnEvent", "setPlace", "setRift", "nameMech", "applyEffect", "restraintChoice", "salvage"]
const REQUIRED_ARRAYS := {"operation": ["actorScales", "phases", "onSuccess", "onFail", "onAbort"], "treaty": ["terms", "onExpire"], "lineage": ["tags"], "model": ["requires", "tags"], "forces": ["shells"], "affinity": ["pairs"], "actor": ["parley"], "place": ["services", "tags"], "lane": ["hazards", "tags"], "rift": ["vanguard"], "encounter": ["terrainMix"], "faction-ops": ["territory", "contractKinds", "services", "reputationTiers", "tags"], "contract": ["issuerKinds", "gradeRange", "objectives", "onComplete", "onFail", "onCancel"], "action": ["effects"], "market": ["lists", "priceMods"], "recruit": ["sources"], "research": ["requires", "unlocks"], "names": ["names", "epithets"], "event": ["choices"], "dialogue": ["topics"], "room": ["base", "exits", "phrases"], "start": ["mechs", "persons", "flags"], "ship": ["rooms"], "calendar": ["spring", "neap"], "omen": ["effects", "tags"]}
var db: RefCounted
var world: RefCounted
var errors: Array = []
var warnings: Array = []
var grids: Dictionary = {}

func _init(content_db: RefCounted, world_db: RefCounted) -> void:
	db = content_db; world = world_db

static func integer(v: Variant, safe: bool = false) -> bool:
	return NumberText.is_safe_integer(v) if safe else (v is int or v is float) and is_finite(float(v)) and floor(float(v)) == v

func ref_check(value: Variant, at: String, expected: String = "", warning: bool = false) -> void:
	if not value is String:
		errors.append("%s: missing reference" % at); return
	var parsed: Variant = Ids.parse_id(value); var kind: String = expected if expected != "" else parsed.kind if parsed != null else ""
	var found: Variant = world.get_def("map", value) if expected == "map" else db.get_def(kind, value) if Ids.is_content_kind(kind) else world.get_def(kind, value) if kind in Loader.WORLD_KINDS else null
	if found == null:
		(warnings if warning else errors).append("%s: missing reference %s" % [at, value])

func walk(value: Variant, at: String, kind: String, field: String = "") -> void:
	if field == "lordScript" or field in ["text", "name", "title", "base", "lines", "topic", "pattern", "flavor", "names", "epithets", "id"]: return
	if (value is int or value is float) and not is_finite(float(value)): errors.append("%s: non-finite number" % at)
	if value is String:
		var parsed: Variant = Ids.parse_id(value)
		if parsed != null and parsed.kind in ["node", "route", "ferry"]: errors.append("%s: obsolete world reference %s" % [at, value])
		if parsed != null and (Ids.is_content_kind(parsed.kind) or parsed.kind in Loader.WORLD_KINDS): ref_check(value, at, "map" if kind in ["place", "regions"] and field == "map" else "", kind == "faction-ops" and field == "faction")
		if field in ["account", "counter"] and not Ledger.is_account(value): errors.append("%s: invalid account %s" % [at, value])
	elif value is Array:
		for i in value.size(): walk(value[i], "%s[%s]" % [at, i], kind)
	elif value is Dictionary:
		if value.has("blightShift"):
			var e: Variant = value.blightShift
			if not e is Dictionary or not e.get("area") is String or e.get("to") != "shallow" or not e.get("cells") is Array or e.cells.is_empty() or e.cells.any(func(c: Variant) -> bool: return not c is Dictionary or not integer(c.get("x"), true) or not integer(c.get("y"), true)): errors.append("%s.blightShift: invalid area/cells/to" % at)
			elif not world.all("action").any(func(a: Dictionary) -> bool: return a.get("lordScript", {}).get("blight", {}).get("area") == e.area): errors.append("%s.blightShift: unknown area" % at)
		if value.has("lordChoice") and (not value.lordChoice is Dictionary or value.lordChoice.get("choice") not in ["accept", "decline", "inquire"]): errors.append("%s.lordChoice: invalid choice" % at)
		if value.has("ledger") and (not value.ledger is Dictionary or not Ledger.is_account(value.ledger.get("account"))): errors.append("%s.ledger.account: invalid account" % at)
		if value.has("counter") and not Ledger.is_account(value.counter): errors.append("%s.counter: invalid account" % at)
		var numeric_ref: bool = value.has("ref") and not ["account", "reason", "kind"].any(func(key: String) -> bool: return value.has(key))
		if numeric_ref and (not value.ref is String or value.ref.get_slice(".", 0) not in Cond.OPS_REF_ROOTS): errors.append("%s.ref: invalid ops ref root" % at)
		if field in ["materials", "consumes", "stocks"]:
			for key in value:
				if not Ledger.is_account(key): errors.append("%s: invalid account %s" % [at, key])
		var effect_position: bool = ["effects", "onComplete", "onFail", "onCancel", "onSuccess", "onAbort", "terms", "onExpire"].any(func(key: String) -> bool: return (".%s[" % key) in at)
		var omen_effect_regex := RegEx.create_from_string("^[^.]*\\.effects\\[\\d+\\]$")
		if effect_position and at.ends_with("]") and not (kind == "omen" and omen_effect_regex.search(at) != null):
			var count := 0
			for key in EFFECT_KEYS:
				if value.has(key): count += 1
			if count != 1: errors.append("%s: unknown OpsEffect" % at)
		if numeric_ref or value.has("sum") or value.has("product") or value.has("pick"):
			for e in Num.check_num_expr(value, at):
				if not e.ends_with("必須是字串且根屬於 REF_ROOTS"): errors.append(e)
		if field in ["when", "valid", "requires", "cond", "growOn", "shrinkOn", "breakIf"] and not (kind == "treaty" and field == "requires"):
			for e in Num.check_cond(value, at):
				if not e.ends_with("必須是字串且根屬於 REF_ROOTS"): errors.append(e)
		for key in value:
			if Ids.parse_id(key) != null: ref_check(key, "%s.%s" % [at, key])
			walk(value[key], "%s.%s" % [at, key], kind, key)
