extends RefCounted
const Files=preload("res://game/platform/content_files.gd")
const Compare=preload("res://tests/godot/ops/text/oracle_compare.gd")
const Result=preload("res://game/core/result.gd")

static func run(t: Variant) -> bool:
	var manifest:=Compare.read_json("res://tests/godot/oracles/ops/integration/sortie/manifest.json")
	t.ok(manifest.ok,"sortie complete source manifest exists")
	if not manifest.ok: return true
	t.eq(manifest.value.complete,true,"sortie source vectors complete")
	t.eq(manifest.value.get("codecVersion"),"ops-oracle-value/2","sortie lossless value codec")
	t.eq(manifest.value.get("outputs",[]).size(),4,"sortie exact four semantic shards")
	var names: Array=manifest.value.get("outputs",[]).map(func(shard: Dictionary) -> String: return shard.name); names.sort()
	t.eq(names,["entry","result","scenario","validation"],"sortie required shard names")
	var total_vectors:=0
	for shard: Dictionary in manifest.value.get("outputs",[]): total_vectors+=shard.get("cases",[]).size()
	t.eq(total_vectors,28,"sortie exact 28 full vectors")
	var loaded: Dictionary=load("res://game/ops/content/load.gd").load_world_dirs(["res://content/base"])
	t.eq(loaded.errors,[],"sortie oracle real base")
	if not loaded.errors.is_empty(): return true
	for shard: Dictionary in manifest.value.outputs:
		var compressed: PackedByteArray=FileAccess.get_file_as_bytes("res://tests/godot/oracles/ops/integration/sortie/"+shard.file)
		var raw: PackedByteArray=compressed.decompress_dynamic(16000000,FileAccess.COMPRESSION_GZIP)
		t.eq(raw.size(),int(shard.uncompressedBytes),"sortie vector bytes "+shard.name)
		var parsed:=Files.parse_json(raw.get_string_from_utf8())
		t.ok(parsed.ok,"sortie vector JSON "+shard.name)
		if not parsed.ok: continue
		var decoded: Dictionary=load("res://tests/godot/value_codec.gd").decode(parsed.value)
		t.ok(decoded.ok,"sortie lossless value decode")
		if not decoded.ok: continue
		var vectors: Array=decoded.value
		t.eq(vectors.size(),shard.cases.size(),"sortie actual shard case count")
		for vector: Dictionary in vectors:
			if _run_vector(t,vector,loaded)!=true: return false
	return true


static func _run_vector(t: Variant,vector: Dictionary,loaded: Dictionary) -> bool:
	var state: Dictionary=vector.before
	var ctx: Dictionary=load("res://game/ops/content/start.gd").create_ops_ctx(state,loaded.db,loaded.world)
	var actual: Dictionary
	match vector.api:
		"validate": actual=load("res://game/ops/sortie/validate.gd").validate_sortie(state,ctx,vector.sortie)
		"scenario": actual=load("res://game/ops/sortie/scenario.gd").generate_scenario(state,ctx,vector.sortie)
		"setup": actual=load("res://game/ops/sortie/run.gd").sortie_battle_setup(state,ctx,vector.sortie)
		"run": actual=load("res://game/ops/sortie/run.gd").run_sortie(state,ctx,vector.sortie,vector.input)
		"apply": actual=load("res://game/ops/sortie/apply.gd").apply_battle_result(state,ctx,vector.sortie,vector.input)
		"merc": actual=load("res://game/ops/sim/policies.gd").merc(state,ctx)
		"apply_sortie": actual=load("res://game/ops/sortie/run.gd").apply_sortie_result(state,ctx,vector.sortie,vector.input)
		_: t.ok(false,"unknown sortie vector API "+vector.api); return true
	if Result.is_ok(actual): Compare.compare(t,actual.value,vector.value,"sortie source value "+vector.name)
	else: Compare.compare(t,actual,vector.value,"sortie source result "+vector.name)
	Compare.compare(t,state,vector.after,"sortie source full state RNG events "+vector.name)
	if vector.name=="anchored clear scenario" and Result.is_ok(actual):
		t.eq(actual.value.rounds,loaded.db.rules.constants.opsBattleMaxRounds,"scenario content round limit")
		t.ok(actual.value.ops.map.deployZones.player.all(func(c: Dictionary) -> bool: return c.x in [1,2]),"scenario player deployment separate from exit")
		t.ok(actual.value.ops.map.exits.all(func(c: Dictionary) -> bool: return c.x==0),"scenario original player exit")
		t.ok(actual.value.ops.map.deployZones.enemy.all(func(c: Dictionary) -> bool: return c.x==actual.value.ops.map.width-1),"scenario enemy separate column")
	return true
