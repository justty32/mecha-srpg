extends RefCounted

const State = preload("res://game/rules/state.gd")
const Layers = preload("res://game/rules/layers.gd")

static func next_parts(ctx: Dictionary, target: String, from: String, selection: String, visited: Dictionary) -> Variant:
	var frame := State.frame_view(ctx, target)
	if State.failed(frame):
		return frame
	var body := State.require_def(ctx, "bodyplan", frame.bodyPlan)
	if State.failed(body):
		return body
	var adjacency: Dictionary = body.get("partAdjacency", {})
	var neighbors: Array = adjacency.get(from, []).duplicate()
	for part: String in adjacency:
		if from in adjacency[part]:
			neighbors.append(part)
	var parts: Variant = State.part_defs(ctx, target)
	if State.failed(parts):
		return parts
	var choices := []
	for part: Dictionary in parts:
		if not visited.has(part.id) and not ctx.s.units[target].parts[part.id].broken and (selection == "exposed" or part.id in neighbors):
			choices.append(part)
	choices.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.exposure > b.exposure or (a.exposure == b.exposure and State.key_precedes(a.id, b.id)))
	return choices.map(func(p: Dictionary) -> String: return p.id)

static func _redirect_spread(hits: Array, defense: Variant) -> Array:
	var merged := {}
	for hit: Dictionary in hits:
		var guarded: bool = hit.primary and defense != null and defense.applies
		var part: String = defense.part if guarded else hit.part
		var fraction := float(hit.get("fraction", 0)) * (float(defense.damageFactor) if guarded else 1.0)
		if merged.has(part):
			var existing: Dictionary = merged[part]
			existing["fraction"] = float(existing.fraction) + fraction
			existing["primary"] = existing.primary or hit.primary
		else:
			var entry := hit.duplicate()
			entry["part"] = part
			entry["fraction"] = fraction
			merged[part] = entry
	return merged.values()

static func part_hit_info(ctx: Dictionary, target: String, primary: Variant = null, raw_pattern: Variant = null, defense: Variant = null) -> Variant:
	var pattern: Dictionary = raw_pattern if raw_pattern != null else {}
	var kind: String = pattern.get("kind", "single")
	var max_parts: int = pattern.fractions.size() if kind == "spread" else pattern.maxParts if kind == "penetrate" else 1
	if primary == null:
		var definitions: Variant = State.part_defs(ctx, target)
		if State.failed(definitions):
			return definitions
		var possible := []
		for p: Dictionary in definitions:
			if not ctx.s.units[target].parts[p.id].broken:
				possible.append(p.id)
		return {"pattern": kind, "maxParts": max_parts, "partHits": [], "possibleParts": possible}
	var guarded: bool = defense != null and defense.applies
	var first: String = defense.part if guarded else primary
	var parts := [primary if kind == "spread" else first]
	var visited := {}
	visited[parts[0]] = true
	if kind == "spread":
		var neighbors: Variant = next_parts(ctx, target, primary, pattern.selection, visited)
		if State.failed(neighbors):
			return neighbors
		parts.append_array(neighbors.slice(0, max_parts - 1))
	if kind == "penetrate":
		while parts.size() < max_parts:
			var next: Variant = _next_penetration(ctx, target, parts.back(), primary, guarded and parts.size() == 1, visited)
			if State.failed(next):
				return next
			if next == null:
				break
			parts.append(next)
			visited[next] = true
	var hits := []
	for index: int in range(parts.size()):
		var fraction: Variant = null
		if kind == "spread":
			fraction = pattern.fractions[index]
		elif index == 0:
			fraction = defense.damageFactor if guarded else 1
		hits.append({"part": parts[index], "fraction": fraction, "conditional": kind == "penetrate" and index > 0, "primary": index == 0})
	if kind == "spread":
		hits = _redirect_spread(hits, defense)
	return {"pattern": kind, "maxParts": max_parts, "partHits": hits, "possibleParts": hits.map(func(h: Dictionary) -> String: return h.part)}

static func _next_penetration(ctx: Dictionary, target: String, from: String, primary: String, redirect: bool, visited: Dictionary) -> Variant:
	if redirect and not visited.has(primary):
		return primary
	var options: Variant = next_parts(ctx, target, from, "adjacent", visited)
	if State.failed(options):
		return options
	return options[0] if not options.is_empty() else null

static func _apply(ctx: Dictionary, actor: String, target: String, part: String, packet: Dictionary, amount: float) -> Variant:
	if ctx.s.rt.unitStatus.get(target) != "active" or amount <= 0.0:
		return 0
	var modified := packet.duplicate()
	modified["amount"] = amount
	var result := Layers.apply_packet_detailed(ctx, target, part, modified, actor)
	if State.failed(result):
		return result
	if not result.steps.is_empty():
		var event := State.emit(ctx, "PartHit", {"unit": target, "actor": actor, "part": part,
			"amount": amount, "remaining": result.remaining, "damageType": packet.type})
		if State.failed(event):
			return event
	return result.remaining

static func apply_part_hits(ctx: Dictionary, actor: String, target: String, primary: String, packet: Dictionary, raw_pattern: Variant = null, defense: Variant = null, frozen_plan: Variant = null) -> Variant:
	var pattern: Dictionary = raw_pattern if raw_pattern != null else {}
	var guarded: bool = defense != null and defense.applies == true
	var first: String = defense.part if guarded else primary
	var factor: float = defense.damageFactor if guarded else 1.0
	match pattern.get("kind"):
		"spread":
			var plan: Variant = frozen_plan if frozen_plan != null else part_hit_info(ctx, target, primary, pattern)
			if State.failed(plan):
				return plan
			var amounts := {}
			for hit: Dictionary in _redirect_spread(plan.partHits, defense):
				var amount := float(packet.amount) * float(hit.get("fraction", 0))
				amounts[hit.part] = float(amounts.get(hit.part, 0)) + amount
			for part: String in amounts:
				if ctx.s.rt.unitStatus.get(target) != "active":
					break
				if not ctx.s.units[target].parts[part].broken:
					var hit: Variant = _apply(ctx, actor, target, part, packet, amounts[part])
					if State.failed(hit):
						return hit
		"penetrate":
			var visited := {}
			var part: Variant = first
			var amount := float(packet.amount) * factor
			while part != null and visited.size() < pattern.maxParts and amount > 0.0 and ctx.s.rt.unitStatus.get(target) == "active":
				visited[part] = true
				var remaining: Variant = _apply(ctx, actor, target, part, packet, amount)
				if State.failed(remaining):
					return remaining
				if remaining <= 0 or ctx.s.rt.unitStatus.get(target) != "active":
					break
				amount = float(remaining) * float(pattern.falloff)
				part = _next_penetration(ctx, target, part, primary, guarded and part == first, visited)
				if State.failed(part):
					return part
		_:
			var hit: Variant = _apply(ctx, actor, target, first, packet, float(packet.amount) * factor)
			if State.failed(hit):
				return hit
	return null
