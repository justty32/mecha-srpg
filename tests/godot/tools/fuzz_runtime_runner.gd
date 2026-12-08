extends SceneTree
const Cli = preload("res://game/tools/fuzz_cli.gd")
const Legal = preload("res://game/tools/fuzz_legal.gd")
var failures: int = 0

func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var result: Dictionary = Cli.run(Array(args), func(line: String) -> void: print(line))
	if not result.ok:
		print("FUZZ_FAILURE ", JSON.stringify(result))
		failures += 1
	else:
		print("FUZZ_SUMMARY ", JSON.stringify(result.value))
		if args.has("--max-ms"):
			var limit: int = int(args[args.find("--max-ms") + 1])
			if limit == 0 and result.value.completed != 0: failures += 1
	print("RESULT fuzz-runtime failed=", failures)
	quit(1 if failures else 0)
