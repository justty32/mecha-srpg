extends RefCounted

const Ids = preload("res://game/core/ids.gd")
const Values = preload("res://game/content/value.gd")
const Schema = preload("res://game/content/schema.gd")
const ContentDB = preload("res://game/content/content_db.gd")

# 來源為 wf/workflows/content/numeric-bands.json，保留硬上限與列號。
const NUMERIC_BANDS = {
	"frame-hp": [1200, 0], "armorpen": [0.5, 10], "accuracy": [20, 10], "resist": [0.8, 15],
	"evasion": [22, 18], "person-hp": [70, 19], "cover": [50, 21],
}
const TARGETS = ["self", "unit", "cell", "ball", "line", "cone", "part"]
const TACTICS = ["attack", "attackArea", "disable", "heal", "buff", "debuff", "escape", "protect", "capture", "scout"]
const COOLING = r"散熱|排熱|降溫|冷卻|排燼|散燼|冷却|(?:^|[\s_-])(?:cool(?:ing)?|heat[-_ ]?sink|vent(?:ing)?)(?:$|[\s_-])"


static func lint_content(db: ContentDB, packs: Array = [], schema_defs: Dictionary = {}, errors: Array = [], warnings: Array = []) -> Dictionary:
	var issues := {"sources": _sources(db, packs, schema_defs), "errors": errors, "warnings": warnings}
	for kind in Ids.CONTENT_KINDS:
		for def in db.all(kind):
			_packets(def, def.id, "$", issues)
	for effect in db.all("effect"):
		for i in effect.contribs.size():
			var contribution: Dictionary = effect.contribs[i]
			if contribution.op == "add" and contribution.path.ends_with(".attrs.evasion"):
				_band(issues, "evasion", effect.id, "$.contribs[%d].value" % i, contribution.value)
	for person in db.all("person"):
		for i in person.pools.size():
			if person.pools[i].id == "hp":
				_band(issues, "person-hp", person.id, "$.pools[%d].max" % i, person.pools[i].max)
	for terrain in db.all("terrain"):
		_band(issues, "cover", terrain.id, "$.cover", terrain.cover)

	var inverted := _pools(db, issues)
	var monster_abilities := _ability_set(db, [["species", "abilities"], ["monster", "extraAbilities"]])
	var frame_abilities := _ability_set(db, [["frame", "innateAbilities"], ["component", "abilities"]])
	var cooling := RegEx.create_from_string("(?i)" + COOLING)
	for ability in db.all("ability"):
		_check_ability_numbers(ability, issues)
		_check_cost_direction(ability, inverted, cooling, issues)
		if monster_abilities.has(ability.id) and not frame_abilities.has(ability.id):
			_check_monster_effects(db, ability, issues)
		var gaps := _ai_gaps(ability)
		if not gaps.is_empty():
			_issue(issues, "warnings", "ai-shape", ability.id, "$", "; ".join(gaps))
	for frame in db.all("frame"):
		_check_frame(db, frame, issues)
	return {"errors": errors, "warnings": warnings}


static func _sources(db: ContentDB, packs: Array, schema_defs: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for pack in db.packs:
		var index := packs.find_custom(func(source: Dictionary) -> bool:
			var def: Variant = source.files.get("pack.json")
			return def is Dictionary and def.get("id") == pack.id)
		if index < 0:
			continue
		var source: Dictionary = packs[index]
		for kind in Ids.CONTENT_KINDS:
			for def in db.all(kind):
				var parsed: Dictionary = Ids.parse_id(def.id)
				var relative := "%s/%s.json" % [Ids.KIND_FOLDERS[kind], parsed.name]
				var raw: Variant = source.files.get(relative)
				if not raw is Dictionary or not raw.get("id") is String:
					continue
				var raw_id: Variant = Ids.parse_id(raw.id)
				if raw_id == null:
					continue
				var qualified: String = raw.id if raw_id.pack != null else "%s:%s" % [pack.id, raw.id]
				if qualified == def.id and Schema.validate_against(kind, raw, schema_defs).is_empty():
					result[def.id] = "%s/%s" % [source.root, relative]
	return result


static func _issue(issues: Dictionary, severity: String, rule_id: String, id: String, at: String, message: String) -> void:
	issues[severity].append({"ruleId": rule_id, "file": issues.sources.get(id, id), "path": at, "message": message})


static func _band(issues: Dictionary, rule: String, id: String, at: String, value: Variant, limit: Array = []) -> void:
	if limit.is_empty():
		limit = NUMERIC_BANDS[rule]
	if Values.number(value) and value > limit[0]:
		var message := "value %s exceeds upper limit %s; source numeric-bands.json rows[%d]" % [
			Values.number_text(value), Values.number_text(limit[0]), limit[1],
		]
		_issue(issues, "warnings", "band-" + rule, id, at, message)


static func _packets(value: Variant, id: String, at: String, issues: Dictionary) -> void:
	if value is Array:
		for i in value.size():
			_packets(value[i], id, "%s[%d]" % [at, i], issues)
	elif value is Dictionary:
		for key in Values.keys(value):
			var child: Variant = value[key]
			if key == "packets" and child is Array:
				_check_packet_ratios(child, id, at + ".packets", issues)
			if key == "resist" and value.has("structural"):
				if child is Dictionary:
					for type in Values.keys(child):
						_band(issues, "resist", id, "%s.resist.%s" % [at, type], child[type])
				elif child is Array:
					for i in child.size():
						_band(issues, "resist", id, "%s.resist.%d" % [at, i], child[i])
			_packets(child, id, "%s.%s" % [at, key], issues)


static func _check_packet_ratios(packets: Array, id: String, at: String, issues: Dictionary) -> void:
	for i in packets.size():
		var packet: Variant = packets[i]
		if not packet is Dictionary:
			continue
		for field in ["armorPen", "resistPen", "crit"]:
			var value: Variant = packet.get(field)
			if not Values.number(value):
				continue
			var path := "%s[%d].%s" % [at, i, field]
			if value < 0 or value > 1:
				_issue(issues, "errors", "num-packet-ratio", id, path, field + " must be in [0,1]")
			if field == "armorPen" and value <= 1:
				_band(issues, "armorpen", id, path, value)


static func _has_overflow_band(pool: Dictionary) -> bool:
	if pool.max == null:
		return true
	if pool.bands.is_empty():
		return false
	if not Values.number(pool.max):
		return true
	return pool.bands.any(func(band: Dictionary) -> bool:
		return band.to == null or not Values.number(band.from) or not Values.number(band.to) or band.to > max(pool.max, band.from))


static func _add_pools(pools: Array, owner: String, id: String, at: String, inverted: Dictionary, issues: Dictionary) -> void:
	for i in pools.size():
		var pool: Dictionary = pools[i]
		if pool.inverted:
			inverted["%s:%s" % [owner, pool.id]] = true
		if pool.capKind == "soft" and not _has_overflow_band(pool):
			_issue(issues, "warnings", "soft-overflow-band", id, "%s[%d].bands" % [at, i], "%s: no band covers values above max" % pool.id)


static func _pools(db: ContentDB, issues: Dictionary) -> Dictionary:
	var inverted: Dictionary = {}
	for kind in ["frame", "component", "person", "species"]:
		for def in db.all(kind):
			_add_pools(def.pools, "person" if kind == "person" else "mech", def.id, "$.pools", inverted, issues)
	var crew_pools: Dictionary = db.rules.get("cockpit", {}).get("crewPools", {})
	for crew in Values.keys(crew_pools):
		_add_pools(crew_pools[crew], "mech", "rules/cockpit", "$.crewPools." + crew, inverted, issues)
	return inverted


static func _ability_set(db: ContentDB, fields: Array) -> Dictionary:
	var result: Dictionary = {}
	for pair in fields:
		for def in db.all(pair[0]):
			for id in def.get(pair[1], []):
				result[id] = true
	return result


static func _check_ability_numbers(ability: Dictionary, issues: Dictionary) -> void:
	var id: String = ability.id
	var accuracy: Variant = ability.get("accuracy")
	if Values.number(accuracy):
		if abs(accuracy) > 100:
			_issue(issues, "errors", "num-accuracy", id, "$.accuracy", "accuracy must be in [-100,100]")
		else:
			_band(issues, "accuracy", id, "$.accuracy", abs(accuracy))
	if ability.packets.all(func(packet: Dictionary) -> bool: return Values.number(packet.amount)):
		var total: float = 0.0
		for packet in ability.packets:
			total += packet.amount
		var limit := 26 if ability.target.kind in ["ball", "line", "cone"] else 48
		_band(issues, "damage", id, "$.packets", total, [limit, 7])
	var low: Variant = ability.target.range.min
	var high: Variant = ability.target.range.max
	if (Values.number(low) and low < 0) or (Values.number(high) and high < 0) or (
			Values.number(low) and Values.number(high) and low > high):
		_issue(issues, "errors", "num-range", id, "$.target.range", "range must be nonnegative with min <= max")
	for i in ability.costs.size():
		_nonnegative(issues, id, "$.costs[%d].amount" % i, ability.costs[i].amount)
	for field in ["cooldown", "usesPerBattle"]:
		_nonnegative(issues, id, "$." + field, ability.get(field))
	if ability.mode == "activated" and not ability.packets.is_empty() and ability.costs.is_empty():
		_issue(issues, "errors", "attack-cost", id, "$.costs", "activated attack requires a cost")


static func _nonnegative(issues: Dictionary, id: String, at: String, value: Variant) -> void:
	if Values.number(value) and value < 0:
		_issue(issues, "errors", "num-nonnegative", id, at, "value must be nonnegative")


static func _check_cost_direction(ability: Dictionary, inverted: Dictionary, cooling: RegEx, issues: Dictionary) -> void:
	var is_cooling := cooling.search(" ".join([ability.name] + ability.tags)) != null
	for field in ["costs", "produces"]:
		var costs: Array = ability[field]
		for i in costs.size():
			var cost: Dictionary = costs[i]
			if not Values.number(cost.amount) or not inverted.has("%s:%s" % [cost.owner, cost.pool]):
				continue
			if (cost.amount < 0 if field == "costs" else is_cooling and cost.amount > 0):
				_issue(issues, "warnings", "inverted-direction", ability.id, "$.%s[%d].amount" % [field, i],
					"%s: inverted cost adds heat; cooling produces should be negative" % cost.pool)


static func _check_monster_effects(db: ContentDB, ability: Dictionary, issues: Dictionary) -> void:
	for i in ability.effects.size():
		var refs: Array = ability.effects[i].apply
		for j in refs.size():
			var id: String = refs[j] if refs[j] is String else refs[j].effect
			var effect: Variant = db.get_def("effect", id)
			if effect != null and effect.scope == "person":
				_issue(issues, "warnings", "monster-person-effect", ability.id, "$.effects[%d].apply[%d]" % [i, j],
					"%s: monster-only ability applies a person effect" % id)


static func _ai_gaps(ability: Dictionary) -> Array:
	var gaps: Array = []
	if ability.mode == "reaction":
		if ability.get("trigger", {}).get("event") != "enemyLeavesAdjacent":
			gaps.append("reaction trigger is not supported")
		if "melee" not in ability.tags:
			gaps.append("reaction requires melee tag")
		if ability.target.kind in ["part", "self"]:
			gaps.append("reaction cannot target part/self")
		return gaps
	if ability.mode not in ["activated", "sustained"]:
		return ["mode is not proposed by tactical AI"]
	if ability.target.kind not in TARGETS:
		gaps.append("target kind is not proposed by tactical AI")
	if ability.target.kind == "part" and (
			not ability.get("partAim", {}).get("allowed", false) or ability.ai.get("targetPref", {}).get("parts", []).is_empty()):
		gaps.append("part target needs partAim.allowed and ai.targetPref.parts")
	for key in TACTICS:
		if ability.ai.tactics.has(key):
			var value: Variant = ability.ai.tactics[key]
			if not Values.number(value) or value != 0:
				return gaps
	gaps.append("ai.tactics has no nonzero supported key")
	return gaps


static func _check_frame(db: ContentDB, frame: Dictionary, issues: Dictionary) -> void:
	if frame.cls != "mechanical":
		return
	if frame.grade == "S":
		var plan: Variant = db.get_def("bodyplan", frame.bodyPlan)
		if plan != null:
			var total: float = 0.0
			for part in plan.parts:
				var part_hp: float = 0.0
				for layer in part.layers:
					part_hp += layer.hp
				total += part_hp
			_band(issues, "frame-hp", frame.id, "$.bodyPlan", total)
	if not frame.has("defaultLoadout"):
		for id in frame.innateAbilities:
			var ability: Variant = db.get_def("ability", id)
			if ability != null and not ability.packets.is_empty():
				return
		_issue(issues, "warnings", "mechanical-unarmed", frame.id, "$.defaultLoadout", "mechanical frame has no defaultLoadout or innate attack")
