extends RefCounted

const Result = preload("res://game/core/result.gd")
const Shared = preload("res://game/ops/crew/shared.gd")

static func soul_nodes(s: Dictionary, ctx: Dictionary, soul: String) -> Dictionary:
	var p: Variant = s.roster.persons.get(soul)
	var def: Variant = ctx.db.get_def("person", p.def) if p != null else null
	if def == null or not def.growth.has("tree"): return Result.success([])
	var tree: Dictionary = ctx.db.require_def("soultree", def.growth.tree)
	if not Result.is_ok(tree): return tree
	return Result.success(tree.value.nodes)

static func open_soul_node(s: Dictionary, ctx: Dictionary, soul: String, node: String) -> Dictionary:
	var tree: Variant = s.roster.persons.get(soul, {}).get("will", {}).get("soulTree")
	var nodes: Dictionary = soul_nodes(s, ctx, soul)
	if not Result.is_ok(nodes): return nodes
	var def: Variant = null
	for n: Dictionary in nodes.value:
		if n.id == node: def = n; break
	if tree == null or def == null: return Shared.fail("unknown-soul-node")
	if tree.nodes.has(node): return Shared.fail("node-already-open")
	for id: String in def.requires:
		if not tree.nodes.has(id): return Shared.fail("node-prerequisite")
	var researched: bool = false
	for r: Dictionary in ctx.world.all("research"):
		if not s.research.get(r.id, {}).get("done", false): continue
		for u: Dictionary in r.unlocks:
			if u.kind == "soul-node" and (u.id == node or u.id == def.perk): researched = true; break
		if researched: break
	if not researched: return Shared.fail("research-required")
	tree.nodes.append(node)
	if not s.roster.mastery.has(soul): s.roster.mastery[soul] = {}
	s.roster.mastery[soul][node] = 0
	var applied: Dictionary = load("res://game/ops/content/opseffect.gd").apply_ops_effect(s, ctx, {"applyEffect": {"target": "person", "id": soul, "effect": def.perk}}, {"person": soul})
	if not Result.is_ok(applied): return applied
	var p: Dictionary = s.roster.persons[soul]
	var effect: Dictionary = ctx.db.require_def("effect", def.perk)
	if not Result.is_ok(effect): return effect
	var ids: Array = []
	for e: Dictionary in p.effects:
		if e.effect == effect.value.id: ids.append_array(e.contribIds)
	p["contribs"] = p.contribs.filter(func(c: Dictionary) -> bool: return not ids.has(c.id))
	var emitted: Dictionary = ctx.emit.call("SoulNodeOpened", {"soul": soul, "node": node})
	return Shared.ok() if Result.is_ok(emitted) else emitted

static func cmd_accompany(s: Dictionary, ctx: Dictionary, cmd: Dictionary) -> Dictionary:
	var soul: Variant = s.roster.persons.get(cmd.soul)
	var by: Variant = s.roster.persons.get(cmd.by)
	if soul == null or not soul.will.has("soulTree") or by == null or cmd.by == cmd.soul: return Shared.fail("invalid-companions")
	var node: Variant = cmd.get("node", soul.will.soulTree.nodes[0] if not soul.will.soulTree.nodes.is_empty() else null)
	var nodes: Dictionary = soul_nodes(s, ctx, cmd.soul)
	if not Result.is_ok(nodes): return nodes
	var known: bool = false
	for n: Dictionary in nodes.value:
		if n.id == node: known = true; break
	if node == null or not soul.will.soulTree.nodes.has(node) or not known: return Shared.fail("node-not-open")
	var rt: Dictionary = s.get("crew", {})
	if rt.get("accompanied", {}).get(cmd.soul) == s.clock.day or rt.get("accompanied", {}).get(cmd.by) == s.clock.day: return Shared.fail("slot-used")
	for id: String in rt.get("companions", {}):
		var pair: Dictionary = rt.companions[id]
		if pair.day == s.clock.day and (id == cmd.soul or pair.by == cmd.by or id == cmd.by or pair.by == cmd.soul): return Shared.fail("slot-used")
	Shared.crew(s).companions[cmd.soul] = {"by": cmd.by, "node": node, "day": s.clock.day}
	return Shared.ok()

static func soul_daily5(s: Dictionary, ctx: Dictionary) -> Dictionary:
	var rt: Variant = Shared.peek_crew(s)
	if rt == null: return Result.success(null)
	var souls: Array = rt.companions.keys(); souls.sort()
	for soul: String in souls:
		var pair: Dictionary = rt.companions[soul]
		var tree: Variant = s.roster.persons.get(soul, {}).get("will", {}).get("soulTree")
		rt.companions.erase(soul)
		var nodes: Dictionary = soul_nodes(s, ctx, soul)
		if not Result.is_ok(nodes): return nodes
		var node: Variant = null
		for n: Dictionary in nodes.value:
			if n.id == pair.node: node = n; break
		if tree == null or node == null or not tree.nodes.has(pair.node) or not s.roster.persons.has(pair.by) or pair.day < s.clock.day - 1: continue
		if rt.accompanied.get(soul) == s.clock.day or rt.accompanied.get(pair.by) == s.clock.day: continue
		var need: float
		if node.has("companionship"): need = node.companionship
		else:
			var cfg: Dictionary = Shared.rules(ctx)
			if not Result.is_ok(cfg): return cfg
			need = cfg.value.soulNeedHours
		if not s.roster.mastery.has(soul): s.roster.mastery[soul] = {}
		var mastery: Dictionary = s.roster.mastery[soul]
		var before: float = mastery.get(node.id, 0)
		mastery[node.id] = clamp(before + (1 / need if need > 0 else 1), 0, 1)
		tree["companionship"] += 1
		if not s.roster.trust.has(soul): s.roster.trust[soul] = {}
		var trust: Dictionary = s.roster.trust[soul]
		trust[pair.by] = trust.get(pair.by, 0) + 1
		rt.accompanied[soul] = s.clock.day; rt.accompanied[pair.by] = s.clock.day
		var emitted: Dictionary = ctx.emit.call("Accompanied", {"soul": soul, "by": pair.by, "node": node.id, "mastery": mastery[node.id]})
		if not Result.is_ok(emitted): return emitted
		if before < 1 and mastery[node.id] == 1:
			emitted = ctx.emit.call("NodeMastered", {"soul": soul, "node": node.id})
			if not Result.is_ok(emitted): return emitted
	return Result.success(null)
