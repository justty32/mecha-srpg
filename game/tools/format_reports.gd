extends RefCounted
const Json = preload("res://game/core/js_json.gd")

static func encoded(value: Variant) -> String:
	var result := Json.stringify(value)
	return result.value if result.ok else str(value)

static func range_text(value: Variant) -> String:
	return "med=%s p10–p90=%s–%s" % [encoded(value.median), encoded(value.p10), encoded(value.p90)] if value is Dictionary and value.get("n", 0) > 0 else "n/a"

static func stats(result: Dictionary) -> Array:
	var lines: Array = []
	var group: Callable = func(label: String, values: Dictionary, fields: Array) -> void:
		for key: String in values:
			if key in ["byGradeAll", "byFamily", "noPackets"] or not values[key] is Dictionary or values[key].get("n", 0) <= 0: continue
			var parts: Array = []
			for field: String in fields: parts.append(field + " " + range_text(values[key].get(field)))
			lines.append("%s %s n=%s %s" % [label, key, values[key].n, " | ".join(parts)])
	group.call("frames", result.frames, ["totalHp", "heatMax", "initiative"])
	group.call("monsters", result.monsters, ["totalHp", "partCount", "accuracy"])
	group.call("monsters.family", result.monsters.byFamily, ["totalHp"])
	group.call("abilities", result.abilities, ["apCost", "damage", "damagePerAp", "rangeMax"])
	group.call("abilities.noPackets", result.abilities.noPackets, ["apCost"])
	group.call("components", result.components, ["hp", "mass"])
	group.call("effects", result.effects, ["clockN"])
	group.call("persons", result.persons, ["accuracy", "hpMax", "traitCount"])
	group.call("models", result.models, ["cost"])
	lines.append("scenarios unitsPerSlot %s | slots %s | rounds %s | mapArea %s" % [range_text(result.scenarios.unitsPerSlot), range_text(result.scenarios.slotsCount), range_text(result.scenarios.rounds), range_text(result.scenarios.mapArea)])
	lines.append("terrains moveCostLeg %s null=%s | cover %s | height %s | destructible=%s blocksLos=%s" % [range_text(result.terrains.moveCostLeg), result.terrains.nullCount, range_text(result.terrains.cover), range_text(result.terrains.height), result.terrains.destructibleCount, result.terrains.blocksLosCount])
	lines.append("abilities targetKinds %s modes %s exprCount=%s" % [encoded(result.abilities.targetKinds), encoded(result.abilities.modes), result.abilities.exprCount])
	lines.append("meta " + encoded(result.meta))
	return lines

static func fuzz(summary: Dictionary, verbose: bool) -> Array:
	var lines: Array = ["場數 %s/%s; 模式 %s; 耗時 %s ms; 硬違規場數 %s" % [summary.completed, summary.requested, encoded(summary.counts), summary.elapsedMs, summary.hardRuns], "耗時明細 jobs=%s; 各模式累計 ms %s" % [summary.jobs, encoded(summary.modeMs)], "不變量違規場數 " + encoded(summary.invariantRuns)]
	var coverage: Dictionary = {}
	var keys: Array = summary.coverage.keys()
	keys.sort()
	for key: String in keys: coverage[key] = summary.coverage[key]
	lines.append("事件覆蓋（出現該事件的場數） " + encoded(coverage))
	lines.append("違規分組 %s 組（同不變量＋訊息首行去數字；count 為場數）" % summary.groups.size())
	for group: Dictionary in summary.groups: lines.append("%s | %s | %s | seed=%s mode=%s" % [group.invariant, group.runs, group.message, group.example.seed, group.example.mode])
	lines.append("前 20 筆違規：")
	for finding: Dictionary in summary.findings.slice(0, 20):
		lines.append("%s seed=%s mode=%s %s: %s" % ["WARN" if finding.warning else "FAIL", finding.seed, finding.mode, finding.invariant, finding.message.get_slice("\n", 0)])
		lines.append("godot --headless --no-header --path . --script res://game/tools/headless.gd -- fuzz --seed %s --runs 1 --mode %s --verbose" % [finding.seed, finding.mode])
	if verbose:
		for finding: Dictionary in summary.findings:
			var result := Json.stringify(finding, 2)
			if result.ok: lines.append(result.value)
	return lines
