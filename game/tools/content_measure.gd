extends RefCounted
const Run = preload("res://game/sim/run.gd")
const NumberText = preload("res://game/core/number_text.gd")
const Codec = preload("res://game/sim/save_codec.gd")

static func sweep(db: Variant, ids: Array, seeds: Array) -> Dictionary:
	var rows: Array = []
	for id: String in ids:
		var started := Time.get_ticks_msec()
		var winners: Dictionary = {}
		var trials: Array = []
		for seed: Variant in seeds:
			var setup := Run.scenario_to_setup(db, id, seed)
			var run: Dictionary = Run.run_battle({"db": db, "sim": setup.value, "seed": seed}) if setup.ok else setup
			if not run.ok:
				winners["error"] = winners.get("error", 0) + 1
				trials.append({"seed": seed, "error": str(run.error).substr(0, 160)})
				continue
			var r: Dictionary = run.value
			var winner: String = r.result.winner if r.result != null and r.result.winner != null else "draw" if r.result != null else "stop:" + r.stopped
			winners[winner] = winners.get(winner, 0) + 1
			trials.append({"seed": seed, "w": winner, "reason": r.result.reason if r.result != null else r.stopped, "r": r.state.round, "max": setup.value.setup.get("maxRounds"), "deaths": r.state.log.events.filter(func(e: Dictionary) -> bool: return e.type == "UnitDied").size(), "hash": r.hash})
		rows.append({"id": id, "winners": winners, "ms": Time.get_ticks_msec() - started, "rows": trials})
	return {"ok": true, "value": rows}

static func scenario_measure(db: Variant, id: String, seeds: Array, rounds: Variant = null) -> Dictionary:
	var rows: Array = []
	for seed: Variant in seeds:
		var setup := Run.scenario_to_setup(db, id, seed, {"rounds": rounds} if rounds != null else {})
		if not setup.ok: return setup
		var ran := Run.run_battle({"db": db, "sim": setup.value, "seed": seed})
		if not ran.ok: return ran
		var r: Dictionary = ran.value
		var commands: Dictionary = {}
		var events: Dictionary = {}
		for c: Dictionary in r.commands: commands[c.kind] = commands.get(c.kind, 0) + 1
		for e: Dictionary in r.state.log.events: events[e.type] = events.get(e.type, 0) + 1
		var targets: Array = []
		for o: Dictionary in setup.value.setup.objectives:
			if o.params.get("unit") is String and o.params.unit not in targets: targets.append(o.params.unit)
			for id_target: Variant in o.params.get("units", []):
				if id_target is String and id_target not in targets: targets.append(id_target)
		var total: int = events.get("TurnEnd", 0)
		var ratio: float = float(commands.get("wait", 0)) / maxi(1, total)
		rows.append({"seed": seed, "winner": r.result.winner if r.result != null else null, "reason": r.result.reason if r.result != null else r.stopped, "rounds": r.state.round, "waitRatio": NumberText.decimal(Codec.to_fixed(ratio, 3)), "unitTurns": total, "hits": events.get("Hit", 0), "deaths": events.get("UnitDied", 0), "retreats": commands.get("retreat", 0), "targetHits": r.state.log.events.filter(func(e: Dictionary) -> bool: return e.type == "Hit" and str(e.payload.get("target", "")) in targets).size(), "hash": r.hash})
	return {"ok": true, "value": rows}
