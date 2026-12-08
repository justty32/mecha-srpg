extends RefCounted
const Files=preload("res://game/platform/content_files.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Commands=preload("res://game/ops/time/commands.gd")
const Tick=preload("res://game/ops/time/tick.gd")
const Save=preload("res://game/ops/sim/save.gd")

static func run(t: Variant) -> bool:
	var manifest:=Compare.read_json("res://tests/godot/oracles/ops/integration/time/manifest.json")
	t.ok(manifest.ok,"time source manifest exists")
	if not manifest.ok: return true
	t.eq(manifest.value.get("complete"),true,"time manifest complete")
	t.eq(manifest.value.get("codecVersion"),"ops-oracle-value/2","time lossless value codec")
	t.eq(manifest.value.get("outputs",[]).size(),5,"time exact five vectors")
	t.eq(manifest.value.get("outputs",[]).map(func(v: Dictionary) -> String: return v.name),["eight actual stages and same-day resume","wait seven batch","wait seven singles","day end souls-only","day end no-pilots"],"time required vector names")
	var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	t.eq(loaded.errors,[],"time oracle formal base")
	if not loaded.errors.is_empty(): return true
	var seven_hashes: Array=[]
	for shard: Dictionary in manifest.value.outputs:
		var compressed: PackedByteArray=FileAccess.get_file_as_bytes("res://tests/godot/oracles/ops/integration/time/"+shard.file)
		var raw: PackedByteArray=compressed.decompress_dynamic(16000000,FileAccess.COMPRESSION_GZIP)
		t.eq(raw.size(),int(shard.uncompressedBytes),"time oracle complete bytes "+shard.name)
		var parsed:=Files.parse_json(raw.get_string_from_utf8())
		t.ok(parsed.ok,"time vector JSON "+shard.name)
		if not parsed.ok: continue
		var decoded: Dictionary=load("res://tests/godot/value_codec.gd").decode(parsed.value)
		t.ok(decoded.ok,"time lossless value decode")
		if not decoded.ok: continue
		var vector: Dictionary=decoded.value
		var state: Dictionary=vector.before
		var before_log_size: int=state.log.size()
		if vector.kind=="tick":
			var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(state,loaded.db,loaded.world)
			t.ok(Tick.tick(state,ctx).ok,"time source tick "+shard.name)
			Compare.compare(t,state,vector.afterTick,"time source after tick "+shard.name)
		for i in vector.steps.size():
			var step: Dictionary=vector.steps[i]
			var output:=Commands.apply_command(state,loaded.db,loaded.world,step.command)
			Compare.compare(t,output,step.output,"time source command %s/%s"%[shard.name,i])
			state=output.state
		Compare.compare(t,state,vector.final,"time source final full state RNG log "+shard.name)
		t.eq(Save.campaign_hash(state),{"ok":true,"value":vector.hash},"time source full snapshot hash "+shard.name)
		if shard.name.begins_with("wait seven"): seven_hashes.append(vector.hash)
		if vector.has("stages"):
			var native_stages: Array=state.log.slice(before_log_size).map(func(e: Dictionary) -> Variant: return e.payload.get("stage"))
			Compare.compare(t,native_stages,vector.stages,"native eight stage exact order")
			for stage in range(1,9): t.ok(stage in native_stages,"native eight stage observed %s"%stage)
	if seven_hashes.size()==2: t.eq(seven_hashes[0],seven_hashes[1],"batch versus singles complete source hash")
	return true
