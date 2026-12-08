extends "res://tests/godot/ui/ops/run.gd"

func _initialize() -> void:
	call_deferred("campaign")

func campaign() -> void:
	print("OPS_CAMPAIGN content")
	var loaded: Dictionary = load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	check(loaded.get("errors",[]).is_empty(),"campaign raw content errors")
	if not loaded.get("errors",[]).is_empty(): finish(); return
	var created: Dictionary = load("res://game/ui/ops/controller.gd").create({"db":loaded.db,"world":loaded.world,"seed":3,"spectate":true})
	check(created.ok,"campaign formal begin")
	if not created.ok: printerr("CREATE_ERROR "+str(created)); finish(); return
	var scene: PackedScene = load("res://scenes/ops/page.tscn")
	var page: Control = scene.instantiate(); page.configure({"controller":created.value}); root.add_child(page)
	await process_frame
	await load("res://tests/godot/ui/ops/campaign_cases.gd").run(self,page,loaded)
	page.dispose(); page.queue_free(); await process_frame
	finish()
