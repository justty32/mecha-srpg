extends SceneTree

func _initialize() -> void:
	var args: Array = Array(OS.get_cmdline_user_args())
	if args.is_empty() or args[0] not in ["worldgen", "check"]:
		printerr("expected worldgen or check")
		print("RESULT CLI exit=1")
		quit(1); return
	var mode: String = args.pop_front()
	var entry: GDScript = load("res://game/ops/content/" + mode + ".gd")
	var status: int = entry.main(args)
	print("RESULT CLI exit=", status)
	quit(status)
