extends RefCounted
const Outcome=preload("res://game/ops/sortie/outcome.gd")

static func run(t: Variant) -> bool:
	var selected_cases: Array[String]=[]
	for argument: String in OS.get_cmdline_user_args():
		if not argument.begins_with("--ops-sortie-case="): continue
		var selected: String=argument.trim_prefix("--ops-sortie-case=")
		if selected not in ["retreat","apply","entry","run","recorded","intent","scenario","encounter","human-battles"]:
			t.ok(false,"known sortie case "+selected); return true
		if selected not in selected_cases: selected_cases.append(selected)
	if not selected_cases.is_empty():
		var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
		t.eq(loaded.errors,[],"selected sortie cases true content")
		if not loaded.errors.is_empty(): return true
		for selected: String in selected_cases:
			print("OPS_SORTIE ",selected)
			var passed_before: int=t.passed
			var failed_before: int=t.failed
			var completed: bool
			if selected in ["entry","run","recorded","intent"]:
				completed=load("res://tests/godot/ops/sortie/run_cases.gd").run(t,loaded,selected)
			elif selected in ["encounter","human-battles"]:
				completed=load("res://tests/godot/ops/sortie/encounter_cases.gd").run(t,loaded,"human-battles" if selected=="human-battles" else "short")
			else: completed=load("res://tests/godot/ops/sortie/"+selected+"_cases.gd").run(t,loaded)
			print("OPS_SORTIE_DONE ",selected," completed=",completed," passed=",t.passed-passed_before," failed=",t.failed-failed_before)
			if not completed: return false
		return true
	var sortie: Dictionary={"units":[{"mech":"mech-1"}]}
	var battle: Dictionary={"winner":"player","reason":"eliminate","units":[{"id":"mech-1","status":"alive","state":{"owner":"player"}},{"id":"enemy-dead","status":"dead","state":{"owner":"enemy"}},{"id":"enemy-retreated","status":"retreated","state":{"owner":"enemy"}}]}
	t.eq(Outcome.classify_outcome(battle,sortie),{"outcome":"repelled","killRatio":0.5},"enemy retreat ratio")
	battle.units[2].status="alive"
	for field: String in ["withdrawn","reason"]:
		for side: String in ["player","enemy"]:
			var input: Dictionary=battle.duplicate(true)
			input[field]=[side] if field=="withdrawn" else "withdrew" if side=="player" else "repelled"
			t.eq(Outcome.classify_outcome(input,sortie).outcome,"withdrew" if side=="player" else "repelled","explicit retreat "+field+side)
	battle.units[0].status="retreated"
	t.eq(Outcome.classify_outcome(battle,sortie).outcome,"withdrew","legacy own retreat")
	battle.units[0].id="player-0"
	t.eq(Outcome.classify_outcome(battle,sortie).outcome,"withdrew","legacy own ID")
	battle.units=[]
	for pair: Array in [["player","eliminate","win"],["ally","eliminate","win"],[null,"timeout","timeout"],["enemy","eliminate","lost"]]:
		battle.winner=pair[0];battle.reason=pair[1]
		t.eq(Outcome.classify_outcome(battle,sortie).outcome,pair[2],"outcome "+pair[2])
	battle["detail"]="repelled"
	t.eq(Outcome.classify_outcome(battle,sortie).outcome,"withdrew","detail priority")
	if FileAccess.file_exists("res://tests/godot/oracles/ops/integration/sortie/manifest.json"):
		if load("res://tests/godot/ops/sortie/oracle_suite.gd").run(t)!=true: return false
	else: t.ok(false,"sortie complete source vectors required")
	return true
