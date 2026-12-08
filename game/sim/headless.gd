extends SceneTree

const Cli = preload("res://game/sim/cli.gd")
const Measure = preload("res://game/sim/measure.gd")
const Probe = preload("res://game/sim/probe.gd")
const Result = preload("res://game/core/result.gd")


func _initialize() -> void:
	var args := Array(OS.get_cmdline_user_args())
	var stdout := func(line: String) -> void: print(line)
	var stderr := func(line: String) -> void: printerr(line)
	var mode: String = args[0] if not args.is_empty() else ""
	var reply: Dictionary
	match mode:
		"measure":
			reply = Measure.run_cli(args.slice(1), stdout)
		"probe":
			reply = Probe.run_cli(args.slice(1), stdout, stderr)
			if Result.is_ok(reply):
				var exceptional: bool = reply.value.results.any(func(entry: Dictionary) -> bool:
					return entry.pairings.any(func(pairing: Dictionary) -> bool: return pairing.exceptions > 0))
				quit(1 if exceptional else 0)
				return
		_:
			quit(Cli.main(args, stdout))
			return
	if not Result.is_ok(reply):
		stderr.call(reply.error)
	quit(0 if Result.is_ok(reply) else 1)
