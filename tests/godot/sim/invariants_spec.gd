extends RefCounted

const Result = preload("res://game/core/result.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Rng = preload("res://game/core/rng.gd")
const EventLog = preload("res://game/core/eventlog.gd")
const Ids = preload("res://game/core/ids.gd")
const Rules = preload("res://game/rules/index.gd")
const Run = preload("res://game/sim/run.gd")
const Replay = preload("res://game/sim/replay.gd")
const Oracle = preload("res://tests/godot/sim/oracle.gd")


static func run(t: Variant, db: Variant) -> bool:
	var oracle := Oracle.vector("invariants")
	if not Result.is_ok(oracle):
		t.eq(oracle.get("error"), "", "20-seed oracle")
		return false
	var counts := {"pools": 0, "layers": 0, "sources": 0}
	var generation_total_us := 0
	var replay_total_us := 0
	var definitions: Dictionary = {}
	for kind in Ids.CONTENT_KINDS:
		for id in db.ids(kind):
			definitions[id] = true
	for seed in range(1, 21):
		print("SIM_INVARIANTS begin seed=", seed)
		var generation_start := Time.get_ticks_usec()
		var initialized := Rng.create_rng(seed, 313)
		if not Result.is_ok(initialized):
			return false
		var rng: Dictionary = initialized.value
		var setup := _setup(db, seed, rng)
		if not Result.is_ok(setup):
			t.eq(setup.get("error"), "", "invariant setup")
			return false
		var created: Dictionary = Rules.create_battle(db, setup.value, seed)
		if not Result.is_ok(created):
			t.eq(created.get("error"), "", "invariant battle init")
			return false
		var state: Dictionary = created.value
		var ctx := {"db": db, "s": state}
		var started: Dictionary = Rules.start_battle(ctx)
		if not Result.is_ok(started):
			t.eq(started.get("error"), "", "invariant battle start")
			return false
		var snapshot := Clone.clone_value(state)
		var generation_us := Time.get_ticks_usec() - generation_start
		if not _check_snapshot(t, db, snapshot, counts, definitions):
			return false
		if seed == 1:
			var broken: Dictionary = snapshot.value
			broken.units.values()[0].contribs.append({"id": "bad", "source": "nonexistent"})
			t.eq(_invalid_source(broken, definitions), "nonexistent", "invariant detector rejects corrupt source")
		snapshot = {}
		generation_start = Time.get_ticks_usec()
		var actions: Dictionary = {}
		var commands: Array = []
		for step in range(600):
			if state.rt.outcome:
				break
			var actor: Variant = Rules.current_actor(state)
			if actor == null:
				break
			var key := "%d:%s" % [state.round, actor]
			var choices := _candidates(ctx, actor)
			if not Result.is_ok(choices):
				t.eq(choices.get("error"), "", "invariant candidates")
				return false
			var legal: Array = []
			var acted: int = actions.get(key, 0)
			var candidates: Array = [choices.value[0]] if acted >= 16 else choices.value
			for cmd in candidates:
				var preview: Dictionary = Rules.preview_command(ctx, cmd)
				if Run.failed(preview) or Run.failed(preview.get("result")):
					t.eq(preview, {}, "invariant preview error")
					return false
				if not preview.result.ok:
					continue
				if cmd.kind == "move":
					var at: Dictionary = preview.state.units[actor].pos
					var to: Dictionary = cmd.path[-1]
					if at.x != to.x or at.y != to.y:
						continue
				legal.append(cmd)
			if legal.is_empty():
				t.ok(false, "nonempty invariant candidates")
				return false
			var selected := Rng.next_int(rng, legal.size())
			if not Result.is_ok(selected):
				return false
			var command: Dictionary = legal[selected.value]
			var reply: Dictionary = Rules.try_command(ctx, command)
			if not reply.ok:
				t.eq(reply, {}, "invariant accepted command")
				return false
			commands.append(command)
			actions[key] = acted + 1
			snapshot = Clone.clone_value(state)
			generation_us += Time.get_ticks_usec() - generation_start
			var expected: Dictionary = oracle.value[seed - 1]
			if step >= expected.commands.size() or not Oracle.match_full(t, command, expected.commands[step], "TS invariant seed %d command %d" % [seed, step]):
				t.ok(false, "TS invariant trajectory diverged")
				return false
			if not _check_snapshot(t, db, snapshot, counts, definitions):
				return false
			snapshot = {}
			generation_start = Time.get_ticks_usec()
		generation_us += Time.get_ticks_usec() - generation_start
		generation_total_us += generation_us
		t.ok(state.rt.outcome and not commands.is_empty(), "invariant seed %d outcome" % seed)
		t.eq(commands.size(), oracle.value[seed - 1].commands.size(), "TS invariant command count")
		var replay_started := Time.get_ticks_usec()
		var hashed := EventLog.hash_log(state.log)
		var replayed := Replay.replay(db, setup.value, seed, commands)
		if not Result.is_ok(replayed):
			t.eq(replayed.get("error"), "", "invariant replay seed %d" % seed)
			return false
		var replay_hash := EventLog.hash_log(replayed.value.log)
		var replay_diff := Oracle.first_value_diff(replayed.value, state)
		var replay_us := Time.get_ticks_usec() - replay_started
		replay_total_us += replay_us
		t.eq(hashed, Result.success(oracle.value[seed - 1].hash), "TS invariant seed %d hash" % seed)
		t.eq(replay_hash, hashed, "invariant replay seed %d hash" % seed)
		t.eq(replay_diff, "", "invariant replay seed %d deep equality" % seed)
		if not replay_diff.is_empty():
			return false
		var graph_started := Time.get_ticks_usec()
		if not Oracle.match_full(t, replayed.value, state, "invariant replay seed %d topology" % seed):
			return false
		print("SIM_INVARIANTS end seed=", seed, " commands=", commands.size(), " generation_us=", generation_us,
			" replay_us=", replay_us,
			" graph_us=", Time.get_ticks_usec() - graph_started)
	for key in counts:
		t.ok(counts[key] > 0, "invariant %s exercised" % key)
	t.ok(generation_total_us < 30_000_000, "20-seed trajectory budget <30s (elapsed %d us)" % generation_total_us)
	t.ok(replay_total_us < 30_000_000, "20-seed replay budget <30s (elapsed %d us)" % replay_total_us)
	return true


static func _setup(db: Variant, seed: int, rng: Dictionary) -> Dictionary:
	var units: Array = []
	var free: Array = []
	for index in range(6):
		free.append({"x": index % 2, "y": floori(float(index) / 2)})
	var count := Rng.next_int(rng, 5)
	if not Result.is_ok(count):
		return count
	for index in range(2 + count.value):
		var draw := Rng.next_int(rng, free.size())
		if not Result.is_ok(draw):
			return draw
		var at: Dictionary = free.pop_at(draw.value)
		var id := "unit-%d" % index
		var owner := "player" if index % 2 == 0 else "enemy"
		var unit := {"id": id, "owner": owner, "pos": at}
		if index % 2 != 0 and not (index == 1 and seed % 2 != 0):
			draw = Rng.next_int(rng, 2)
			if not Result.is_ok(draw):
				return draw
			var species := "species/tidewolf" if draw.value else "species/nestmother"
			var definition: Dictionary = db.require_def("species", species)
			if not Result.is_ok(definition):
				return definition
			unit["monster"] = {"species": species, "grade": definition.value.gradeRange[0]}
		else:
			var frame := "frame/hound-mk2"
			if index % 2 == 0:
				draw = Rng.next_int(rng, 2)
				if not Result.is_ok(draw):
					return draw
				if not draw.value:
					frame = "frame/infantry"
			var definition: Dictionary = db.require_def("frame", frame)
			if not Result.is_ok(definition):
				return definition
			var body: Dictionary = db.require_def("bodyplan", definition.value.bodyPlan)
			if not Result.is_ok(body):
				return body
			var seats: Array = []
			for part in body.value.parts:
				seats.append_array(part.get("seats", []))
			var pilot := seats.find_custom(func(seat: Dictionary) -> bool: return "pilot" in seat.accepts)
			if pilot < 0:
				return Result.failure("invariant missing pilot seat")
			unit["frame"] = frame
			unit["persons"] = [{"id": id + "-pilot", "def": "person/ren-kasai", "seat": seats[pilot].id}]
			if frame == "frame/hound-mk2":
				unit["components"] = {"right-weapon": "component/autocannon-30"}
		units.append(unit)
	return Result.success({"id": "random-%d" % seed, "map": {"width": 2, "height": 3, "fill": "terrain/plain", "exits": []},
		"units": units, "objectives": [], "maxRounds": 5})


static func _candidates(ctx: Dictionary, actor: String) -> Dictionary:
	var candidates: Array = [{"kind": "end", "actor": actor}]
	candidates.append({"kind": "wait", "actor": actor})
	var pos: Dictionary = ctx.s.units[actor].pos
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx != 0 or dy != 0:
				candidates.append({"kind": "move", "actor": actor, "path": [{"x": pos.x + dx, "y": pos.y + dy}]})
	var abilities: Variant = Rules.abilities_of(ctx, actor)
	if Run.failed(abilities):
		return abilities
	var units: Array = ctx.s.units.keys()
	units.sort()
	for id in abilities:
		var ability: Dictionary = ctx.db.require_def("ability", id)
		if not Result.is_ok(ability):
			return ability
		if ability.value.mode not in ["activated", "sustained"] or "spawn" in ability.value.tags:
			continue
		var self_target: bool = ability.value.target.kind == "self"
		for unit in units:
			var target: Variant = null if self_target else {"unit": unit}
			var check: Variant = Rules.check_ability(ctx, actor, id, target)
			if Run.failed(check):
				return check
			if check == null:
				var candidate := {"kind": "useAbility", "actor": actor, "ability": id}
				if not self_target:
					candidate["target"] = target
				for weight in range(4):
					candidates.append(candidate)
			if self_target:
				break
	return Result.success(candidates)


static func _check_snapshot(t: Variant, db: Variant, snapshot: Dictionary, counts: Dictionary, definitions: Dictionary) -> bool:
	if not Result.is_ok(snapshot):
		t.eq(snapshot.get("error"), "", "invariant structured snapshot")
		return false
	var state: Dictionary = snapshot.value
	var ctx := {"db": db, "s": state}
	var source := _invalid_source(state, definitions)
	t.eq(source, "", "contribution source exists")
	if not source.is_empty():
		return false
	t.ok(not state.log.events.is_empty(), "nonempty event log")
	for index in range(state.log.events.size()):
		t.eq(state.log.events[index].seq, index, "event seq")
	for kind in ["unit", "person"]:
		var owners: Dictionary = state.units if kind == "unit" else state.persons
		for id in owners:
			var owner: Dictionary = owners[id]
			counts["sources"] += owner.contribs.size()
			var declared: Variant = Rules.pool_decls(ctx, {kind: id})
			if Run.failed(declared):
				t.eq(declared.error, "", "pool declarations")
				return false
			var by_id: Dictionary = {}
			for pool in declared:
				by_id[pool.id] = pool
			if kind == "unit":
				for part in owner.parts.values():
					for layer in part.layers:
						if layer.broken:
							counts["layers"] += 1
							t.eq(layer.hp, 0, "broken layer hp")
					for component in part.components.values():
						if component == null:
							continue
						var loaded: Dictionary = ctx.db.require_def("component", component)
						if not Result.is_ok(loaded):
							return false
						for pool in loaded.value.pools:
							if not by_id.has(pool.id):
								by_id[pool.id] = pool
			for id_pool in owner.pools:
				if not by_id.has(id_pool):
					t.eq(id_pool, "", "missing pool declaration")
					return false
				var decl: Dictionary = by_id[id_pool]
				if decl.capKind == "hard":
					counts["pools"] += 1
					var pool: Dictionary = owner.pools[id_pool]
					t.ok(pool.cur >= decl.min and pool.cur <= pool.max, "hard pool bounds")
	return true


static func _invalid_source(state: Dictionary, definitions: Dictionary) -> String:
	var sources := definitions.duplicate()
	var effects: Array = state.pending + state.rt.get("fieldEffects", [])
	var owners: Array = state.units.values() + state.persons.values()
	for owner in owners:
		sources[owner.id] = true
		effects.append_array(owner.effects)
	for unit in state.units.values():
		for ability in unit.sustained:
			sources["sustain:%s:%s" % [unit.id, ability]] = true
	for effect in effects:
		sources["fx:%s" % effect.uid] = true
	for owner in owners:
		for contribution in owner.contribs:
			if not sources.has(contribution.source):
				return contribution.source
	return ""
