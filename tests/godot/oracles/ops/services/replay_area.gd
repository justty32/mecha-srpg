extends RefCounted
const Result=preload("res://game/core/result.gd")
const Undefined=preload("res://game/core/undefined.gd")
const Codec=preload("res://tests/godot/value_codec.gd")
const Lifetime=preload("res://tests/godot/oracles/ops/services/replay_lifetime.gd")
const BASE: String="res://tests/godot/oracles/ops/services/"

# Optional natural original-test slice. Default still requires every recorded domain case.
static func _select_case(manifest: Dictionary,area: String) -> Dictionary:
	var selected: Array[String]=[]
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--services-case="): selected.append(argument.trim_prefix("--services-case="))
	if selected.is_empty(): return Result.success("")
	if selected.size()!=1: return Result.failure("select exactly one original services case")
	var parts: PackedStringArray=selected[0].split(":")
	if parts.size()!=2 or not parts[1].is_valid_int() or int(parts[1])<0 or parts[0].get_slice("/",0)!=area: return Result.failure("services case format: area/source:zero-based-index")
	var source: String="src/ops/"+parts[0]+".test.ts"
	var candidates: Array=manifest.sourceTests.tests.filter(func(entry: Dictionary) -> bool: return entry.source==source)
	var index: int=int(parts[1])
	if index>=candidates.size(): return Result.failure("services source case not recorded "+selected[0])
	var name: String=candidates[index].name
	var same_name: Array=manifest.sourceTests.tests.filter(func(entry: Dictionary) -> bool: return entry.source.get_slice("/",2)==area and entry.name==name)
	if same_name.size()!=1: return Result.failure("ambiguous source test name requires explicit source identity")
	print("SERVICES_CASE ",selected[0]," ",name)
	return Result.success(name)

static func _select_records(manifest: Dictionary, area: String) -> Dictionary:
	var selected: Dictionary = {}
	for argument: String in OS.get_cmdline_user_args():
		if not argument.begins_with("--services-record="): continue
		var key: String = argument.trim_prefix("--services-record=")
		var parts: PackedStringArray = key.split(":")
		if parts.size()!=2 or not parts[1].is_valid_int(): return Result.failure("services record format: shard:one-based-index")
		var ordinal: int = int(parts[1])
		if not manifest.areas[area].has(parts[0]) or ordinal<1 or ordinal>manifest.shards.get(parts[0],{}).get("records",0): return Result.failure("services record outside declared shard "+key)
		if selected.has(key): return Result.failure("duplicate services record selection "+key)
		selected[key] = true
	return Result.success(selected)

static func run_area(t: RefCounted, area: String, bridge: Dictionary) -> bool:
	if not FileAccess.file_exists(BASE + "manifest.json"): t.ok(false, "services oracle manifest exists"); return true
	var read_manifest: Dictionary = bridge["read"].call("manifest.json")
	if not Result.is_ok(read_manifest): t.ok(false, "services oracle manifest decode " + read_manifest.error); return true
	var manifest: Variant = read_manifest.value
	if not manifest is Dictionary or not manifest.get("complete", false): t.ok(false, "complete services oracle manifest"); return true
	if manifest.get("codecVersion") != Codec.VALUE_CODEC_VERSION or manifest.get("capturePolicy") != "natural-domain-constructor-and-direct-api/1": t.ok(false, "services oracle codec/capture policy"); return true
	if manifest.get("traceEncoding") != "call-output-graph": t.ok(false, "services oracle joint output graph convention"); return true
	if not manifest.has("caseCounts") or manifest.caseCounts.is_empty() or manifest.records <= 0: t.ok(false, "oracle nonempty selected sources and records"); return true
	var expected_sources: Dictionary = {"crew": ["crew", "debt", "restraint", "cockpit-growth"], "contracts": ["contracts", "board"], "war": ["war", "rnd", "merc"]}
	if not OS.get_cmdline_user_args().has("--allow-partial-oracle"):
		for file: String in expected_sources[area]:
			if not manifest.selectedSources.has("src/ops/" + area + "/" + file + ".test.ts"):
				t.ok(false, area + " source coverage incomplete: " + file)
				return true
	for entry: Dictionary in manifest.caseCounts:
		t.eq(entry.actual, entry.expected, "source case count " + entry.source)
	for entry: Dictionary in manifest.get("uncaptured", []):
		t.ok(entry.get("delegate") is String and ResourceLoader.exists("res://" + entry.delegate), "explicit zero-API source delegate " + entry.test)
	if not manifest.areas.has(area): t.ok(false, "oracle area exists " + area); return true
	var selection: Dictionary=_select_case(manifest,area)
	if not selection.ok: t.ok(false,selection.error); return true
	var wanted: String=selection.value
	var selected_records: Dictionary=_select_records(manifest,area)
	if not selected_records.ok: t.ok(false,selected_records.error); return true
	var wanted_records: Dictionary=selected_records.value
	var records: int = 0
	var expected_records: int = 0
	var seen_shards: Dictionary = {}
	for shard: String in manifest.areas[area]:
		if seen_shards.has(shard): t.ok(false, area + " duplicate oracle shard " + shard); continue
		seen_shards[shard] = true
		var metadata: Variant = manifest.get("shards", {}).get(shard)
		if not metadata is Dictionary or not metadata.has("records"):
			t.ok(false, area + " oracle shard record metadata " + shard)
			continue
		var count: Variant = metadata.records
		if not (count is int or count is float) or count <= 0 or floor(count) != count:
			t.ok(false, area + " positive integral oracle shard records " + shard)
			continue
		if not FileAccess.file_exists(BASE + shard): t.ok(false, area + " oracle shard exists " + shard); continue
		var read: Dictionary = bridge["read"].call(shard, true)
		if not Result.is_ok(read): t.ok(false, area + " oracle shard decode " + shard + " " + read.error); continue
		var data: Variant = read.value
		if not data is Array: t.ok(false, "oracle shard array " + shard); continue
		t.eq(data.size(), count, area + " oracle shard complete record count " + shard)
		for index: int in range(data.size()):
			if wanted!="" and data[index].test!=wanted: continue
			if wanted_records.is_empty() or wanted_records.has(shard+":"+str(index+1)): expected_records += 1
		for ordinal: int in range(data.size()):
			var record: Dictionary=data[ordinal]
			if wanted!="" and record.test!=wanted: continue
			if not wanted_records.is_empty() and not wanted_records.has(shard+":"+str(ordinal+1)): continue
			Lifetime.close_records(bridge.databases)
			records += 1
			var failed_before: int=t.failed
			print("SERVICES_RECORD ",area," shard=",shard," record=",ordinal+1,"/",data.size()," selected=",records,"/",expected_records," ",record.module,".",record.name)
			var timing: int=Time.get_ticks_msec()
			var decoded_args: Dictionary = bridge["decode"].call(record.before, manifest)
			if not Result.is_ok(decoded_args): t.ok(false, area + " oracle decode " + decoded_args.error); continue
			print("SERVICES_PHASE decode ",ordinal+1," ms=",Time.get_ticks_msec()-timing)
			var args: Array = decoded_args.value
			for i: int in range(args.size()):
				# 原函式顯式傳入的 optional undefined 對接 native 的 nullable 參數；物件 own-key 不動。
				if Undefined.is_undefined(args[i]): args[i] = null
			# Decode a second independent graph: duplicate(true) splits source aliases.
			# Database adapters are deliberately shared immutable lookup objects.
			timing=Time.get_ticks_msec()
			var decoded_before: Dictionary = bridge["decode"].call(record.before, manifest)
			if not Result.is_ok(decoded_before): t.ok(false, area + " oracle before graph " + decoded_before.error); continue
			print("SERVICES_PHASE before-copy ",ordinal+1," ms=",Time.get_ticks_msec()-timing)
			var before_args: Array = decoded_before.value
			for i: int in range(before_args.size()):
				if Undefined.is_undefined(before_args[i]): before_args[i] = null
			var module: Variant = load("res://game/ops/" + record.module + ".gd")
			var method: String = bridge["snake"].call(record.name)
			var label: String = "%s %s.%s %s" % [area, record.module, method, record.test]
			if module == null or not module.has_method(method): t.ok(false, label + " API exists"); continue
			timing=Time.get_ticks_msec()
			var actual: Variant = module.callv(method, args)
			print("SERVICES_PHASE invoke ",ordinal+1," ms=",Time.get_ticks_msec()-timing)
			if record.has("error"):
				t.ok(actual is Dictionary and actual.get("ok") == false and actual.get("error") == record.error, label + " error")
			else:
				if Result.is_ok(actual): actual = actual.value
			var expected_after: Array = record.after
			# 只有頂層 optional undefined 參數依公開接縫映射 null。
			var normalized_after: Array = expected_after.duplicate()
			for i: int in range(normalized_after.size()):
				if normalized_after[i] is Dictionary and normalized_after[i].has("$undefined"): normalized_after[i] = null
			var observed_graph: Dictionary={"args":args}; var expected_graph: Dictionary={"args":normalized_after}
			if not record.has("error"):
				observed_graph["value"]=actual
				expected_graph["value"]=null if record.value is Dictionary and record.value.has("$undefined") and record.get("returnKind") in ["nullable","void"] else record.value
			timing=Time.get_ticks_msec()
			var difference: String = bridge["difference"].call(observed_graph, expected_graph, manifest)
			print("SERVICES_PHASE compare ",ordinal+1," ms=",Time.get_ticks_msec()-timing)
			t.ok(difference == "", label + " arguments/return graph " + difference)
			var source_area: String = area
			for source_test: Dictionary in manifest.sourceTests.tests:
				if source_test.name == record.test: source_area = source_test.source.get_slice("/", 2); break
			var assertions_path: String = "res://tests/godot/ops/" + source_area + "/source_assertions.gd"
			if ResourceLoader.exists(assertions_path) and not record.has("error"):
				if load(assertions_path).check(t, record, args, before_args, actual) != true: t.ok(false, label + " source assertions completed")
			print("SERVICES_RECORD_DONE ",area," shard=",shard," record=",ordinal+1," new_failures=",t.failed-failed_before)
	Lifetime.close_records(bridge.databases)
	t.ok(records > 0, area + " nonempty oracle records")
	t.eq(records, expected_records, area + " complete selected oracle record count")
	if not wanted_records.is_empty(): t.eq(records,wanted_records.size(),area+" all explicit record selections executed")
	return true
