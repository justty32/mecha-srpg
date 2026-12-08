extends RefCounted

const ContentFiles = preload("res://game/platform/content_files.gd")
const Result = preload("res://game/core/result.gd")
const Run = preload("res://game/sim/run.gd")
const JsJson = preload("res://game/core/js_json.gd")
const Codec = preload("res://game/sim/save_codec.gd")
const Cli = preload("res://game/sim/cli.gd")
const NumberText = preload("res://game/core/number_text.gd")


static func measure(db: Variant, scenario: String, seeds: Array) -> Dictionary:
	var rows: Array = []
	for seed in seeds:
		var sim := Run.scenario_to_setup(db, scenario, seed)
		if not Result.is_ok(sim):
			return sim
		var run := Run.run_battle({"db": db, "sim": sim.value, "seed": seed})
		if not Result.is_ok(run):
			return run
		var battle: Dictionary = run.value
		var kinds: Dictionary = {}
		for cmd in battle.commands:
			kinds[cmd.kind] = kinds.get(cmd.kind, 0) + 1
		var counts := Cli.event_counts(battle.state.log.events)
		var total: int = counts.get("TurnEnd", 0)
		var waits: int = kinds.get("wait", 0)
		var ratio := float(waits) / maxi(1, total)
		var winner: Variant = battle.result.winner if battle.result != null else null
		rows.append({"seed": seed, "waitRatio": NumberText.decimal(Codec.to_fixed(ratio, 3)), "waits": waits, "unitTurns": total,
			"pass": ratio < 0.5 or winner != null, "kinds": kinds, "winner": winner,
			"reason": battle.result.reason if battle.result != null else battle.stopped,
			"rounds": battle.state.round, "roundsLimit": sim.value.setup.get("maxRounds"),
			"hits": counts.get("Hit", 0), "misses": counts.get("Miss", 0),
			"deaths": counts.get("UnitDied", 0), "hash": battle.hash})
	return Result.success(rows)


static func run_cli(args: Array, out: Callable) -> Dictionary:
	var scenario: String = args[0] if not args.is_empty() else "scenario/skirmish-whitegloves"
	var seeds: Array = [1, 2, 3, 4, 5] if args.size() <= 1 else args.slice(1).map(Cli.number_argument)
	var loaded := ContentFiles.load_content_dirs(["content/base"])
	if not loaded.errors.is_empty():
		var errors := JsJson.stringify(loaded.errors)
		return Result.failure(errors.value) if Result.is_ok(errors) else errors
	var measured := measure(loaded.db, scenario, seeds)
	if not Result.is_ok(measured):
		return measured
	for row in measured.value:
		var encoded := JsJson.stringify(row)
		if not Result.is_ok(encoded):
			return encoded
		out.call(encoded.value)
	return measured

