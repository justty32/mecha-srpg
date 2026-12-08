extends RefCounted

const Rules = preload("res://game/rules/index.gd")
const State = preload("res://game/rules/state.gd")
const Hooks = preload("res://game/rules/hooks.gd")
const ContentDB = preload("res://game/content/content_db.gd")
const Ids = preload("res://game/core/ids.gd")
const Log = preload("res://game/core/eventlog.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")
const Conduct = preload("res://game/rules/conduct.gd")
const RulesAdapter = preload("res://game/ai/adapters/rules_adapter.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Value = preload("res://tests/godot/rules/oracle_value.gd")

static func run(t: Variant, base_db: Variant) -> void:
	t.ok(not Value.first_diff(9007199254740993, 9007199254740992.0).is_empty(), "native binary64 comparator detects rounded wide integer")
	t.ok(not Value.first_diff(9007199254740993, 9007199254740992).is_empty(), "native oracle compares int pairs exactly")
	t.eq(Value.first_diff(0, 0.0), "", "native oracle integer and floating positive zero agree")
	var negative_zero := Value.decode({"$opsValue": "number", "value": "-0"}, [])
	t.ok(Result.is_ok(negative_zero) and not Value.first_diff(negative_zero.value, 0.0).is_empty(),
		"native oracle retains negative zero sign")
	var undefined_key := {"x": Undefined.value()}
	t.ok(not Value.first_diff(undefined_key, {}).is_empty(), "native own undefined differs from absent")
	t.ok(not Value.first_diff(undefined_key, {"x": null}).is_empty(), "native own undefined differs from null")
	var aliased := Value.decode({"a": undefined_key.duplicate(), "b": {"$opsValue": "reference", "path": "/a"}}, [])
	var shared := Value.decode({"a": {"x": {"$opsValue": "undefined"}}, "b": {"$opsValue": "reference", "path": "/a"}}, [])
	t.ok(not Result.is_ok(aliased), "native codec rejects live values in encoded input")
	t.ok(Result.is_ok(shared) and is_same(shared.value.a, shared.value.b) and shared.value.a.has("x") and Undefined.is_undefined(shared.value.a.x), "native codec retains alias and own undefined")
	var alias_a := {"x": 1}
	var alias_b := alias_a.duplicate()
	t.eq(Value.first_diff([alias_a, alias_a], [alias_b, alias_b]), "", "native oracle accepts equal topology")
	t.ok(Value.first_diff([alias_a, alias_b], [alias_a, alias_a]).begins_with("$[1] missing"), "native oracle detects lost alias at second path")
	t.ok(Value.first_diff([alias_a, alias_a], [alias_a, alias_b]).begins_with("$[1] unexpected"), "native oracle detects merged distinct containers")
	var recreated := _fixture_db(base_db)
	t.ok(Result.is_ok(recreated), "native fixture content DB " + str(recreated.get("error", "")))
	if not Result.is_ok(recreated):
		return
	var db: Variant = recreated.value
	var ctx := _ctx(t, db)
	if ctx.is_empty():
		return
	print("RULES_NATIVE hooks")
	_hooks(t, ctx)
	print("RULES_NATIVE signal_metadata")
	_signal_metadata(t, ctx)
	print("RULES_NATIVE turn_stop")
	_turn_stop(t, db)
	print("RULES_NATIVE cache_identity")
	_cache_identity(t, db)
	print("RULES_NATIVE read_only_and_error")
	_read_only_and_error(t, db)
	print("RULES_NATIVE prediction_clone")
	_prediction_clone(t, db)
	print("RULES_NATIVE query_snapshot")
	_query_snapshot(t, db)
	_setup_aliases(t, db)
	print("RULES_NATIVE complete\nRULES_SOURCE_CALLBACKS complete")

static func _effect(id: String, hooks: Dictionary, order: int = 0) -> Dictionary:
	return {"id": "base:effect/rules-probe-" + id, "name": id, "scope": "mech", "clock": {"kind": "permanent"},
		"stack": {"policy": "separate"}, "contribs": [], "hooks": hooks, "tags": ["rules-probe"], "order": order}

static func _fixture_db(db: Variant) -> Dictionary:
	var definitions := {}
	for kind: String in Ids.CONTENT_KINDS:
		var table := {}
		for d: Dictionary in db.all(kind):
			table[d.id] = d
		definitions[kind] = table
	for id: String in ["z", "a", "b"]:
		var effect := _effect(id, {"onTurnStart": [{"do": "emit", "event": id}]}, 0 if id == "z" else 1)
		definitions.effect[effect.id] = effect
	var used := _effect("uses", {"onHit": [{"do": "emit", "event": "Used"}], "onBeingHit": [{"do": "emit", "event": "Used"}]})
	used["clock"] = {"kind": "uses", "n": 2}
	definitions.effect[used.id] = used
	var child := _effect("child", {"onApply": [{"do": "emit", "event": "ChildApplied"}],
		"onTurnStart": [{"do": "emit", "event": "ChildTick"}]})
	definitions.effect[child.id] = child
	var parent := _effect("parent", {"onTurnStart": [
		{"do": "apply", "to": "self", "effects": [child.id, child.id]}, {"do": "rulesProbePending"}]})
	definitions.effect[parent.id] = parent
	var conducted := _effect("conducted", {})
	conducted["conduct"] = [{"when": "partBroken", "to": "allSeats", "effects": []}]
	definitions.effect[conducted.id] = conducted
	var failing := _effect("invalid", {"onApply": [{"do": "emit", "event": "never", "payload": {"n": {"ref": "invalid.path"}}},
		{"do": "emit", "event": "also-never"}]})
	definitions.effect[failing.id] = failing
	var species: Dictionary = db.get_def("species", "species/tidewolf")
	var body: Dictionary = db.get_def("bodyplan", species.bodyPlan)
	definitions.monster["base:monster/rules-probe"] = {"id": "base:monster/rules-probe", "partsOverride": [{"id": body.parts[0].id, "name": "Override"}],
		"tags": ["rules-probe"], "extraAbilities": [], "attrMods": []}
	return ContentDB.create_content_db(db.packs, db.registries, db.rules, definitions)

static func _ctx(t: Variant, db: Variant) -> Dictionary:
	var setup := {"id": "native-rules-probe", "map": {"width": 5, "height": 3, "fill": "terrain/plain", "exits": []},
		"units": [{"id": "a", "owner": "a", "frame": "frame/hound-mk2", "pos": {"x": 1, "y": 1},
			"persons": [{"id": "p", "def": "person/ren-kasai", "seat": "pilot"}]},
			{"id": "b", "owner": "b", "monster": {"species": "species/tidewolf", "grade": "C", "def": "monster/rules-probe"},
			"pos": {"x": 3, "y": 1}}], "objectives": []}
	var created: Dictionary = Rules.create_battle(db, setup, 42)
	t.ok(Result.is_ok(created), "native fixture create_battle")
	return {"db": db, "s": created.value} if Result.is_ok(created) else {}

static func _hooks(t: Variant, ctx: Dictionary) -> void:
	for id: String in ["b", "a", "z", "a", "uses", "parent"]:
		var applied: Variant = Rules.apply_effect(ctx, "effect/rules-probe-" + id, {"unit": "a"}, "source")
		t.ok(applied is Dictionary and not State.failed(applied), "native hook install " + id)
	var pending_probe := []
	Rules.register_verb("rulesProbePending", func(c: Dictionary, _a: Dictionary, _hc: Dictionary) -> Variant:
		var pending: Array = c.s.pending.filter(func(e: Dictionary) -> bool: return e.uid >= 0 and e.effect.ends_with("-child"))
		var installed: Array = c.s.units.a.effects.filter(func(e: Dictionary) -> bool: return e.effect.ends_with("-child"))
		pending_probe.append([pending.size(), installed.size()])
		return null)
	t.eq(Rules.dispatch_hook(ctx, "onTurnStart", {"unit": "a"}), null, "native ordered hook")
	var types := Log.type_sequence(ctx.s.log)
	t.eq(types.filter(func(name: String) -> bool: return name in ["a", "b", "z"]), ["z", "a", "a", "b"], "native order, id, uid")
	t.eq(pending_probe, [[1, 0]], "native pending duplicate shares key")
	t.eq(ctx.s.pending, [], "native hook drains pending")
	t.eq(Rules.effects_of(ctx, {"unit": "a"}).filter(func(effect: Dictionary) -> bool: return effect.effect.ends_with("-parent") or effect.effect.ends_with("-child")).size(), 2, "native parent and one distinct child installed")
	t.eq(types.count("ChildApplied"), 1, "native child installed once")
	t.eq(types.count("ChildTick"), 0, "native child skips current dispatch")
	t.eq(Rules.dispatch_hook(ctx, "onTurnStart", {"unit": "a"}), null, "native next dispatch")
	t.eq(Log.type_sequence(ctx.s.log).count("ChildTick"), 1, "native child runs next dispatch")
	t.eq(Rules.dispatch_hook(ctx, "onHit", {"unit": "a"}), null, "native use on hit")
	var remaining: Array = ctx.s.units.a.effects.filter(func(e: Dictionary) -> bool: return e.effect.ends_with("-uses")).map(func(e: Dictionary) -> Variant: return e.remaining)
	t.eq(Value.first_diff(remaining, [1]), "", "native hit consumes exactly one use")
	t.eq(Rules.dispatch_hook(ctx, "onBeingHit", {"unit": "a"}), null, "native use on being hit")
	t.eq(Log.type_sequence(ctx.s.log).count("Used"), 2, "native uses fired twice")
	t.eq(ctx.s.units.a.effects.filter(func(e: Dictionary) -> bool: return e.effect.ends_with("-uses")), [], "native uses expired")
	var first := func(_c: Dictionary, _cmd: Dictionary) -> Variant: return {"code": "unsupported"}
	var second := func(_c: Dictionary, _cmd: Dictionary) -> Variant: return null
	var old: Variant = Rules.command_handler("wait")
	Rules.register_command("wait", first)
	t.eq(Rules.command_handler("wait").call(ctx, {"kind": "wait", "actor": "a"}), {"code": "unsupported"}, "native command register")
	Rules.register_command("wait", second)
	t.eq(Rules.command_handler("wait").call(ctx, {"kind": "wait", "actor": "a"}), null, "native command overwrite")
	Rules.register_command("wait", old if old != null else first)

static func _signal_metadata(t: Variant, ctx: Dictionary) -> void:
	var seen := []
	var handler := func(key: String) -> Callable:
		return func(_c: Dictionary, _p: Dictionary) -> Variant:
			seen.append(key)
			return null
	for entry: Array in [["b", 5, "old"], ["b", 5, "b"], ["a", 5, "a"], ["z", -1, "z"]]:
		Rules.on_signal("rules-probe", entry[0], entry[1], handler.call(entry[2]))
	t.eq(Rules.dispatch_signal(ctx, "rules-probe", {}), null, "native dispatch signal")
	t.eq(seen, ["z", "a", "b"], "native dispatch order key replacement")
	var depletion := []
	Rules.on_signal("poolDepleted", "rules-probe-metadata", -1000, func(c: Dictionary, payload: Dictionary) -> Variant:
		if is_same(c.s, ctx.s):
			depletion.append(payload)
		return null)
	var before: float = ctx.s.persons.p.pools.ap.cur
	t.eq(Rules.change_pool(ctx, {"person": "p"}, "ap", -before, "depletion"), -before, "native pool reach min")
	t.eq(Rules.change_pool(ctx, {"person": "p"}, "ap", -1, "depletion"), 0, "native pool already depleted")
	t.eq(depletion, [{"owner": "p", "kind": "person", "pool": "ap"}], "native pool crossing signal metadata")
	var payloads := []
	Rules.on_signal("conducted", "rules-probe-amount", -1000, func(c: Dictionary, payload: Dictionary) -> Variant:
		if is_same(c.s, ctx.s):
			payloads.append(payload)
		return null)
	t.ok(not State.failed(Rules.apply_effect(ctx, "effect/rules-probe-conducted", {"unit": "a"}, "source")), "native append conduct rule")
	var part: String = Rules.part_defs(ctx, "a")[0].id
	t.ok(not State.failed(Conduct.conduct(ctx, "a", part, "partBroken", null, {"damageType": "kinetic", "amount": 13, "conductBonus": 0})), "native conduct")
	t.eq(payloads.map(func(p: Dictionary) -> Variant: return p.amount), [13], "native conducted amount signal")
	depletion.clear()
	Rules.change_pool(ctx, {"person": "p"}, "hp", -70, "damage")
	Rules.change_pool(ctx, {"person": "p"}, "hp", -1, "damage")
	t.eq(depletion, [{"owner": "p", "kind": "person", "pool": "hp"}], "native HP crossing emits exactly once")
	t.eq(ctx.s.persons.p.effects.map(func(e: Dictionary) -> Variant: return e.effect), ["base:effect/dead"], "native HP crossing installs dead effect")
	t.eq(Rules.regen_tick(ctx, {"person": "p"}), null, "native repeated HP floor tick")
	t.eq(depletion.map(func(p: Dictionary) -> Variant: return p.pool).count("hp"), 2, "native HP floor tick emits again")
	t.eq(ctx.s.persons.p.effects.size(), 1, "native HP floor tick retains one effect")

static func _turn_stop(t: Variant, db: Variant) -> void:
	var ctx := _ctx(t, db)
	if ctx.is_empty():
		return
	Rules.on_signal("roundEnd", "rules-probe-stop", -1000, func(c: Dictionary, _p: Dictionary) -> Variant:
		if is_same(c.s, ctx.s):
			c.s.rt["outcome"] = {"winner": "a", "reason": "test"}
		return null)
	t.ok(Result.is_ok(Rules.start_battle(ctx)), "native start battle")
	t.eq(Value.first_diff([ctx.s.round, Rules.current_actor(ctx.s)], [1, "a"]), "", "native first round selects initial actor")
	t.eq(Log.type_sequence(ctx.s.log).slice(0, 3), ["BattleStart", "RoundStart", "TurnStart"], "native initial event order")
	t.eq(Rules.end_turn(ctx), null, "native first end")
	t.eq(Rules.end_turn(ctx), null, "native last end")
	t.eq(Rules.current_actor(ctx.s), null, "native actor cleared")
	var count: int = ctx.s.log.events.size()
	t.eq(Rules.advance(ctx), null, "native completed advance")
	t.eq(ctx.s.log.events.size(), count, "native no events after external round-end outcome")

static func _cache_identity(t: Variant, db: Variant) -> void:
	var ctx := _ctx(t, db)
	if ctx.is_empty():
		return
	var parts: Variant = Rules.part_defs(ctx, "b")
	t.ok(parts is Array, "native monster parts")
	if not parts is Array:
		return
	t.ok(is_same(parts, Rules.part_defs(ctx, "b")), "native partsOverride cache identity")
	t.ok(is_same(Rules.frame_view(ctx, "b"), Rules.frame_view(ctx, "b")), "native monster frame cache identity")
	t.eq(parts[0].name, "Override", "native partsOverride test fixture")

static func _read_only_and_error(t: Variant, db: Variant) -> void:
	var ctx := _ctx(t, db)
	if ctx.is_empty():
		return
	t.ok(Result.is_ok(Rules.start_battle(ctx)), "native query fixture starts")
	var before := Clone.clone_battle_state(ctx.s)
	var actor: Variant = Rules.current_actor(ctx.s)
	t.ok(actor is String, "native query active actor")
	if not actor is String:
		return
	t.ok(Rules.reachable(ctx, actor) is Dictionary, "native reachable")
	t.ok(Rules.abilities_of(ctx, actor) is Array, "native legal list")
	var preview: Dictionary = Rules.preview_command(ctx, {"kind": "end", "actor": actor})
	t.eq(Value.first_diff(ctx.s, before), "", "native query/preview full state and RNG unchanged")
	t.ok(preview.result.get("ok"), "native preview command")
	t.ok(not Value.first_diff(preview.state, before).is_empty(), "native preview executes on independent state")
	var failure: Variant = Rules.apply_effect(ctx, {"effect": "effect/rules-probe-invalid", "chance": {"ref": "invalid.path"}}, {"unit": "a"}, "probe")
	t.ok(State.failed(failure), "native invalid NumExpr propagates")
	t.eq(Value.first_diff(ctx.s, before), "", "native invalid chance stops before RNG and writes")
	failure = Rules.apply_effect(ctx, "effect/rules-probe-invalid", {"unit": "a"}, "probe")
	t.ok(State.failed(failure), "native failed hook follows Result")
	t.eq(ctx.s.log.events.size(), before.log.events.size(), "native failed hook blocks following action and EffectApplied")
	var rejected: Variant = Rules.try_command(ctx, {"kind": "retreat", "actor": "unknown"})
	t.eq(rejected, {"ok": false, "rejection": {"code": "bad-actor"}}, "native domain rejection shape")
	var invalid_state := Clone.clone_battle_state(before)
	invalid_state.units.a.effects.append({"effect": "effect/rules-probe-missing"})
	var invalid := {"db": db, "s": invalid_state}
	var tag_expr := {"pick": {"if": {"tag": "rules-probe"}, "then": 1, "else": 0}}
	var evaluated := Rules.eval_num(invalid, tag_expr, {"unit": "a"})
	t.ok(State.failed(evaluated), "native eval_num propagates missing tag definition")

static func _prediction_clone(t: Variant, db: Variant) -> void:
	var ctx := _ctx(t, db)
	if ctx.is_empty():
		return
	var s: Dictionary = ctx.s
	s.persons.p.pools.ap["max"] = INF
	for entry: Dictionary in [{"type": "PersonDied", "payload": {"person": "p", "unit": "a"}},
			{"type": "ControlChanged", "payload": {"unit": "a", "from": "instinct", "to": "berserk"}},
			{"type": "Moved", "payload": {"unit": "a", "to": [1, 1]}}]:
		entry["round"] = 1
		t.ok(Result.is_ok(Log.append_event(s.log, entry)), "native event fixture")
	var replica := Clone.clone_battle_state(s)
	t.eq(Value.first_diff(replica, s), "", "native full clone retains Infinity and events")
	replica.log.events[2].payload.to[0] = 10
	t.eq(s.log.events[2].payload.to[0], 1, "native cloned nested event array detached")
	var compact := Clone.clone_battle_state(s, func(event: Dictionary) -> bool: return event.type in ["PersonDied", "ControlChanged"])
	t.eq(compact.log.events.size(), 2, "native filtered prediction keeps death and mode")
	t.eq(compact.log.seqOffset, 1, "native prediction retains sequence position")
static func _query_snapshot(t: Variant, db: Variant) -> void:
	var ctx := _ctx(t, db)
	if ctx.is_empty():
		return
	var q: Variant = RulesAdapter.create_rules_query(db)
	var snapshot: Variant = q.for_snapshot(ctx.s)
	var cells: Variant = snapshot.reachable(ctx.s, "a")
	t.ok(cells is Dictionary and not State.failed(cells) and not cells.is_empty(), "native query snapshot reachable cells")
	if not cells is Dictionary or State.failed(cells):
		return
	var before: Dictionary = cells.duplicate()
	for key: String in cells:
		var xy := key.split(",")
		var to := {"x": xy[0].to_int(), "y": xy[1].to_int()}
		t.eq(snapshot.path_to(ctx.s, "a", to), q.path_to(ctx.s, "a", to), "native snapshot matching path " + key)
		cells[key] = -1
	t.eq(snapshot.reachable(ctx.s, "a"), before, "native snapshot reachable aliases detached")
	ctx.s.persons.p.pools.ap["cur"] = 0
	t.eq(q.reachable(ctx.s, "a"), {}, "native query gets new AP")
	t.eq(q.for_snapshot(ctx.s).reachable(ctx.s, "a"), {}, "native replacement snapshot gets new AP")
	t.eq(snapshot.reachable(Clone.clone_battle_state(ctx.s), "a"), {}, "native snapshot bypass for different state")
static func _setup_aliases(t: Variant, db: Variant) -> void:
	var salvage := {"stock:scrap": 3}
	var objects := [
		{"id": "one", "name": "one", "kind": "wreck", "at": {"x": 0, "y": 0}, "salvage": salvage},
		{"id": "two", "name": "two", "kind": "wreck", "at": {"x": 1, "y": 0}, "salvage": salvage},
	]
	var created: Dictionary = Rules.create_battle(db, {"id": "alias-fixture",
		"map": {"width": 2, "height": 1, "fill": "terrain/plain", "exits": [], "objects": objects},
		"units": [], "objectives": []}, 1)
	t.ok(Result.is_ok(created), "native aliased setup created")
	if not Result.is_ok(created):
		return
	var cloned: Array = created.value.map.objects
	t.ok(is_same(cloned[0].salvage, cloned[1].salvage), "native setup copy retains structuredClone alias")
	t.ok(not is_same(cloned[0].salvage, salvage), "native setup copy detaches from source")
	cloned[0].salvage["stock:scrap"] = 7
	t.eq(cloned[1].salvage["stock:scrap"], 7, "native setup alias follows mutation")
	t.eq(salvage["stock:scrap"], 3, "native setup mutation leaves source unchanged")
