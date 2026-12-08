extends RefCounted
const Save=preload("res://game/ops/sim/save.gd")
const Health=preload("res://game/ops/sim/health.gd")
const Metrics=preload("res://game/ops/sim/war_metrics.gd")
const Fixed=preload("res://game/ops/text/fixed_number.gd")

static func run(t: Variant) -> bool:
	var loaded_scripts: Array=[]
	if "--ops-compile-integration" in OS.get_cmdline_user_args():
		var requested: Array=[]; var visited: Array=[]
		for argument: String in OS.get_cmdline_user_args():
			if argument.begins_with("--ops-compile-file=") and argument.trim_prefix("--ops-compile-file=") not in requested: requested.append(argument.trim_prefix("--ops-compile-file="))
		for root: String in ["res://game/ops/","res://tests/godot/ops/"]:
			for domain: String in ["time","sortie","sim","text"]:
				for file: String in DirAccess.get_files_at(root+domain):
					if not file.ends_with(".gd"): continue
					var path: String=root+domain+"/"+file
					if not requested.is_empty() and path not in requested: continue
					visited.append(path)
					print("OPS_INTEGRATION_PARSE ",path)
					var script: Variant=load(path); loaded_scripts.append(script)
					t.ok(script is GDScript and script.can_instantiate(),"integration changed script parses "+path)
		if not requested.is_empty(): t.eq(visited.size(),requested.size(),"every requested changed script was parsed")
		return true
	if "--ops-cache-ownership" in OS.get_cmdline_user_args():
		return load("res://tests/godot/ops/sim/replay_cases.gd").run_ownership(t)
	for file: String in ["battle","save","replay","campaign","war_metrics","invariants","invariants_world","policy_units","policy_supply","policies","health","cli","index"]:
		var path: String="res://game/ops/sim/"+file+".gd"
		print("OPS_SIM_PARSE ",path)
		var script: Variant=load(path); loaded_scripts.append(script)
		t.ok(script is GDScript and script.can_instantiate(),"compile sim "+file)
	for pair: Array in [[0.0,2,"0.00"],[-0.0,2,"0.00"],[1.005,2,"1.00"],[2.675,2,"2.67"],[0.125,2,"0.13"],[-0.001,2,"-0.00"],[1e21,2,"1e+21"]]:
		t.eq(Fixed.fixed(pair[0],pair[1]),pair[2],"exact binary64 toFixed "+pair[2])
	for input: String in ["null","[]","{}",'{"start":"default","seed":-1,"commands":[],"snapshotHash":"0000000000000000"}','{"start":"default","seed":1,"commands":[{"v":"unknown"}],"snapshotHash":"0000000000000000"}']:
		t.eq(Save.parse_campaign(input).ok,false,"invalid campaign blob "+input)
	var blob: Dictionary={"start":"default","seed":1,"commands":[],"snapshotHash":"0123456789abcdef"}
	var encoded:=Save.serialize_campaign(blob)
	t.ok(encoded.ok,"serialize valid blob")
	if encoded.ok: t.ok(Save.parse_campaign(encoded.value).ok,"parse valid blob")
	for record: Dictionary in [{"sortie":{"id":"s"},"outcome":{"ok":false},"rng":{"state":"0000000000000000","inc":"0000000000000001"},"effectCounter":0},{"sortie":{"id":"s"},"outcome":{"ok":true},"rng":{"state":"wrong","inc":"0000000000000001"},"effectCounter":0},{"sortie":{"id":"s"},"outcome":{"ok":true},"rng":{"state":"0000000000000000","inc":"0000000000000001"},"effectCounter":-1}]:
		var malformed: Dictionary=blob.duplicate(true); malformed.commands.append({"v":"sortie","battle":record})
		var text:=Save.serialize_campaign(malformed)
		t.ok(text.ok,"bad record serializable")
		if text.ok: t.eq(Save.parse_campaign(text.value),{"ok":false,"error":"invalid-campaign-battle-record"},"bad battle record rejected")
	var row: Dictionary={"policy":"greedy","seed":2,"months":12,"endDay":null,"days":336,"land":10000,"blight12":100,"blightFinal":100,"maxGrowth12":10,"maxGrowthYear2":0,"actorsMin":40,"actorsMax":100,"encounters":30,"sailingDays":125,"maxEncounters":2,"cashFirst":100,"cashLast":50,"cashYear2Mean":0,"monthly":[]}
	for i in 12: row.monthly.append({"month":i+1,"blight":100,"cash":50})
	t.eq(Health.health_failures(row),[],"health good input")
	for pair: Array in [["blight12",1500,"blight12>=15%"],["actorsMin",39,"actors-outside-40..200"],["encounters",125,"encounters-outside-0.1..0.4"],["encounters",2,"greedy-encounters<3"],["maxEncounters",3,"daily-encounters>2"],["maxGrowth12",300,"growth1..12>=3%"]]:
		var bad: Dictionary=row.duplicate(true); bad[pair[0]]=pair[1]
		t.ok(pair[2] in Health.health_failures(bad),"health negative check "+pair[2])
	var idle: Dictionary=row.duplicate(true); idle["policy"]="idle";idle["encounters"]=0;idle["sailingDays"]=0
	t.eq(Health.health_failures(idle),[],"idle does not require encounter rate")
	var state: Dictionary={"factions":{},"log":[],"clock":{"day":0}}
	var metrics:=Metrics.initial_war_metrics(state)
	var updated:=Metrics.update_war_metrics(metrics,state)
	t.eq(updated.days,1,"metrics advances observation")
	t.ok("major states < 3" in updated.errors,"metrics negative major-state gate")
	t.eq(metrics.days,0,"metrics input immutable")
	t.eq(load("res://game/ops/sim/campaign.gd").run_campaign({"months":-1}),{"ok":false,"error":"invalid-months"},"negative months")
	t.eq(load("res://game/ops/sim/campaign.gd").run_campaign({"months":0,"policy":"unknown"}),{"ok":false,"error":"unknown-policy"},"unknown policy")
	for pair: Array in [[["--months"],"missing value: --months"],[["--policy","wrong"],"unknown policy: wrong"],[["--wrong","x"],"unknown option: --wrong"]]:
		t.eq(load("res://game/ops/sim/cli.gd").main(pair[0]),{"ok":false,"error":pair[1]},"CLI validation "+pair[1])
	var cli_script: GDScript=load("res://game/ops/sim/cli.gd")
	for pair: Array in [["0b10",2],["0o10",8],["0x2",2],["+2",2],[".5",0.5],["",0],["9007199254740991.0",float(9007199254740991)],["9007199254740990.5",float(9007199254740990)]]:
		t.ok(preload("res://tests/godot/ops/text/oracle_compare.gd").number_equal(cli_script.call("_number",pair[0]),pair[1]),"CLI source Number notation and exact rounding "+pair[0])
	t.eq(cli_script.main(["--seed","","--wrong","x"]),{"ok":false,"error":"unknown option: --wrong"},"CLI accepts empty Number argument before later option error")
	for args: Array in [["--months","12.0","--seed","0x2","--policy","bad"],["--months","+12","--seed"," +2 ","--policy","bad"],["--months","0b1100","--seed","0o2","--policy","bad"]]:
		t.eq(Health.main(args),{"ok":false,"error":"invalid option: --policy bad"},"health source Number variants accepted before later policy rejection")
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--ops-campaign-case="):
			if load("res://tests/godot/ops/sim/campaign_cases.gd").run(t,argument.trim_prefix("--ops-campaign-case="))!=true: return false
		if argument=="--ops-policy-cases":
			if load("res://tests/godot/ops/sim/policy_cases.gd").run(t)!=true: return false
		if argument=="--ops-lord-replay":
			if load("res://tests/godot/ops/sim/lord_replay.gd").run(t)!=true: return false
		if argument=="--ops-lord-gate":
			if load("res://tests/godot/ops/sim/lord_replay.gd").run_gate(t)!=true: return false
		if argument=="--ops-replay-integration":
			if load("res://tests/godot/ops/sim/replay_cases.gd").run(t)!=true: return false
		if argument.begins_with("--ops-golden="):
			if load("res://tests/godot/ops/sim/golden_suite.gd").run(t,argument.substr("--ops-golden=".length()))!=true: return false
	return true
