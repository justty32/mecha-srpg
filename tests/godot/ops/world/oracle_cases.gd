extends RefCounted
const Files = preload("res://game/platform/content_files.gd")
const Start = preload("res://game/ops/content/start.gd")
const Fixture = preload("res://tests/godot/ops/world/fixture.gd")
const MoveCases = preload("res://tests/godot/ops/world/move_cases.gd")
const Compare = preload("res://tests/godot/ops/content/compare.gd")
const Patches = preload("res://game/ops/world/patches.gd")
const Blight = preload("res://game/ops/world/blight.gd")
const Market = preload("res://game/ops/world/market.gd")
const Fog = preload("res://game/ops/world/fog.gd")
const Actors = preload("res://game/ops/world/actors.gd")
const Rifts = preload("res://game/ops/world/rifts.gd")
const Lords = preload("res://game/ops/world/lords.gd")
const Move = preload("res://game/ops/world/move.gd")
const Canonical = preload("res://game/core/canonical_json.gd")
const Codec = preload("res://tests/godot/value_codec.gd")
const Clone = preload("res://game/core/clone_state.gd")

static func run(t: RefCounted, base: Dictionary, loaded: Dictionary) -> bool:
	for name in ["patches", "market", "fog", "actors", "rifts", "lords", "move"]:
		print("OPS_WORLD_ORACLE ", name)
		var oracle := Files.read_json("res://tests/godot/oracles/ops/foundation/world-%s-7.json" % name)
		t.ok(oracle.ok, "source oracle exists " + name)
		if not oracle.ok: continue
		t.eq(oracle.value.codec, Codec.VALUE_CODEC_VERSION, "source codec version " + name)
		var expected := Codec.decode(oracle.value.value)
		t.ok(expected.ok, "source codec decode " + name)
		if not expected.ok: continue
		var got := _run(name, base, loaded)
		t.ok(got.ok, "native source trace completes " + name)
		if not got.ok: printerr(got); continue
		t.ok(Compare.check(t, got.value, expected.value, name), "source full field parity " + name)
		var encoded := Canonical.canonical_json(got.value)
		t.ok(encoded.ok, "source trace canonical " + name)
		if encoded.ok: t.eq(Canonical.fnv1a64(encoded.value), oracle.value.canonicalHash, "source canonical hash " + name)
	return true

static func _run(name: String, base: Dictionary, loaded: Dictionary) -> Dictionary:
	var cloned := Clone.clone_value(base.s)
	if not cloned.ok: return cloned
	var s: Dictionary = cloned.value; var ctx := Start.create_ops_ctx(s, loaded.db, loaded.world); var queries: Dictionary = {}
	match name:
		"patches":
			var r := Fixture.add_rift(s, ctx, {"phase": "anchored"})
			if not r.ok: return r
			for n in 3:
				var grown := Patches.grow_patch(s, ctx, r.value)
				if not grown.ok: return grown
			var advanced := Fixture.day(s, ctx, 56)
			if not advanced.ok: return advanced
			queries["depth"] = []
			for id in r.value.patches:
				var depth := Blight.patch_depth(s, ctx, s.patches[id])
				if not depth.ok: return depth
				queries.depth.append(depth.value)
			var removed := Patches.remove_patch(s, ctx, r.value.patches.back())
			if not removed.ok: return removed
			var rebuilt := Blight.rebuild_blight_index(s)
			if not rebuilt.ok: return rebuilt
		"market":
			queries["buy"] = Market.cmd_trade(s, ctx, {"v": "trade", "market": "market/dhaka", "buy": ["stock:fuel"]})
			queries["sell"] = Market.cmd_trade(s, ctx, {"v": "trade", "market": "market/dhaka", "sell": ["stock:fuel"]})
			var advanced := Fixture.day(s, ctx, 6)
			if not advanced.ok: return advanced
			var refreshed := Market.markets_daily7(s, ctx)
			if not refreshed.ok: return refreshed
		"fog":
			var near_copy := Clone.clone_value(s.ship.pos)
			if not near_copy.ok: return near_copy
			var near: Dictionary = near_copy.value
			var far_copy := Clone.clone_value(near)
			if not far_copy.ok: return far_copy
			var far: Dictionary = far_copy.value; far["cell"] = {"x": 20, "y": 20}
			s.actors["seen"] = {"id": "seen", "kind": "patrol", "faction": "base:faction/migrant-crew", "pos": near, "mp": 60, "goal": {"type": "idle"}, "str": 10, "stance": "neutral", "born": 0, "flags": []}
			var hidden := Clone.clone_value(s.actors.seen)
			if not hidden.ok: return hidden
			s.actors["hidden"] = hidden.value; s.actors.hidden["id"] = "hidden"; s.actors.hidden["pos"] = far
			var refreshed := Fog.refresh_fog(s, ctx)
			if not refreshed.ok: return refreshed
			s.actors.seen["pos"] = far
			var reveal := Fog.reveal(s, ctx, {"cell": far, "radius": 0, "days": 1})
			if not reveal.ok: return reveal
			var advanced := Fixture.day(s, ctx, 1)
			if not advanced.ok: return advanced
			queries["known"] = Fog.known_actors(s)
		"actors":
			var ids: Array = s.actors.keys(); ids.sort(); queries["first"] = ids[0]
			var rng_copy := Clone.clone_value(s.actorRng)
			if not rng_copy.ok: return rng_copy
			var planned := Actors.plan_actor(s.actors[ids[0]], s, ctx, rng_copy.value)
			if not planned.ok: return planned
			queries["planned"] = planned.value
			var advanced := Fixture.day(s, ctx, 1)
			if not advanced.ok: return advanced
			var p := Actors.actors_daily2c(s, ctx)
			if not p.ok: return p
			var m := Actors.actors_daily3(s, ctx)
			if not m.ok: return m
		"rifts":
			var r := Fixture.add_rift(s, ctx)
			if not r.ok: return r
			for day in [4, 14]:
				var advanced := Fixture.day(s, ctx, day)
				if not advanced.ok: return advanced
				var tick := Rifts.rifts_daily2(s, ctx)
				if not tick.ok: return tick
			for outcome in ["anchor-killed", "defended"]:
				var settled := Rifts.on_battle_rift(s, ctx, r.value.id, outcome)
				if not settled.ok: return settled
			var advanced := Fixture.day(s, ctx, 28)
			if not advanced.ok: return advanced
			var settled := Rifts.on_battle_rift(s, ctx, r.value.id, "defended")
			if not settled.ok: return settled
			advanced = Fixture.day(s, ctx, 56)
			if not advanced.ok: return advanced
			settled = Rifts.rifts_daily2(s, ctx)
			if not settled.ok: return settled
		"lords":
			var script: Dictionary = Lords.lord_scripts(ctx)[0]; var lord: Dictionary = s.namedLords[script.lord]
			var advanced := Fixture.day(s, ctx, lord.northwardDay)
			if not advanced.ok: return advanced
			var tick := Lords.named_lords_daily2(s, ctx)
			if not tick.ok: return tick
			tick = Lords.named_lords_daily4(s, ctx)
			if not tick.ok: return tick
			queries["trace"] = Lords.lord_trace(s, ctx)
		"move":
			var fixture := MoveCases.sea(base, loaded)
			if not fixture.ok: return fixture
			s = fixture.value.s; ctx = fixture.value.ctx
			var target: Dictionary = load("res://game/ops/war/loc.gd").loc_at(ctx, s.ship.pos.map, {"x": 28, "y": 14})
			if not target.ok: return target
			var path := Move.shortest_path(s, ctx, s.ship.pos, target.value)
			if not path.ok: return path
			queries["path"] = path.value; queries["command"] = Move.cmd_sail(s, ctx, {"v": "sail", "to": target.value.cell}); queries["days"] = 0
			while s.ship.get("path") and queries.days < 50:
				var tick := Move.move_daily3(s, ctx)
				if not tick.ok: return tick
				queries["days"] += 1
	return {"ok": true, "value": {"state": s, "queries": queries}}
