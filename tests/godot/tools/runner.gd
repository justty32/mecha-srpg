extends SceneTree
const Statistics = preload("res://game/tools/statistics.gd")
const Stats = preload("res://game/tools/content_stats.gd")
const Generator = preload("res://game/tools/fuzz_generator.gd")
const Drive = preload("res://game/tools/fuzz_drive.gd")
const Checks = preload("res://game/tools/fuzz_invariants.gd")
const Cli = preload("res://game/tools/fuzz_cli.gd")
const Lore = preload("res://game/tools/lore/check.gd")
var passed: int = 0
var failed: int = 0

func check(condition: bool, label: String) -> void:
	if condition: passed += 1
	else: failed += 1; printerr("FAIL ", label)

func _initialize() -> void:
	check(Statistics.stat([]) == {"n":0,"min":null,"p10":null,"median":null,"p90":null,"max":null}, "empty stats")
	check(Statistics.stat([4,1,3,2,NAN,INF]) == {"n":4,"min":1.0,"p10":1.0,"median":2.0,"p90":4.0,"max":4.0}, "nearest rank and finite stats")
	check(Statistics.round_one(-1.25) == -1.2, "JS negative round")
	var groups: Dictionary = {}
	Statistics.add(groups, "x", {"hp":2,"optional":null})
	Statistics.add(groups, "x", {"hp":4,"optional":"no"})
	var grouped := Statistics.finish(groups)
	check(grouped.x.n == 2 and grouped.x.hp.median == 2 and not grouped.x.has("optional"), "numeric group fields")
	check(Cli.parse(["--runs","1","--seeds","2218","--jobs","2","--mode","random"]).ok, "fuzz flags positive")
	for args: Array in [["--runs","-1"],["--mode","bad"],["--seeds","1,1"],["--runs","2","--seeds","1"],["--jobs","0"],["--seed","9007199254740992"],["--unknown"]]:
		check(not Cli.parse(args).ok, "fuzz flags negative " + str(args))
	var lore := preload("res://game/tools/lore/context.gd").new()
	lore.ids["era/test"] = true
	var timeline := {"contract":"lore-timeline/1","entries":[{"date":"2108","title":"test","summary":"test","era":"era/test","factions":[],"tags":[]}]}
	check(preload("res://game/tools/lore/timeline.gd").check(lore, timeline) == 1 and lore.errors.is_empty(), "lore valid timeline")
	timeline.entries.append({"date":"2107","era":"era/missing","factions":["bad"],"tags":7})
	preload("res://game/tools/lore/timeline.gd").check(lore, timeline)
	check(lore.errors.any(func(e: String) -> bool: return e.contains("未排序")) and lore.errors.any(func(e: String) -> bool: return e.contains("不存在")), "lore order and crossref rejection")
	lore.check_visibility({"visibility":"bad","fieldVisibility":{"name":"hidden"},"secrets":[{"text":"secret","visibility":"public"}]}, "fixture")
	lore.check_body({"body":"<b>bad</b>"}, "fixture")
	check(lore.errors.any(func(e: String) -> bool: return e.contains("body 含 HTML")) and lore.errors.any(func(e: String) -> bool: return e.contains("這欄不能")), "lore visibility and body rejection")
	if "--state" in OS.get_cmdline_user_args():
		check(preload("res://tests/godot/tools/state_checks.gd").run(self), "state invariant tests completed")
	if "--negative" in OS.get_cmdline_user_args(): check(false, "deliberate runner failure")
	print("RESULT ", passed, " passed ", failed, " failed")
	quit(1 if failed > 0 else 0)
