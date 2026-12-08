extends RefCounted
const Result=preload("res://game/core/result.gd")
const Canonical=preload("res://game/core/canonical_json.gd")
const Clone=preload("res://game/core/clone_state.gd")
const Actors=preload("res://game/ops/world/actors.gd")

static func _release_pair(first: Dictionary,second: Dictionary,world: Variant) -> void:
	Actors.forget_state_cache(first,world)
	if not is_same(first,second): Actors.forget_state_cache(second,world)

static func replay_campaign(db: Variant,world: Variant,start: String,seed: Variant,commands: Array,_battle: Variant=null,cache_options: Dictionary={}) -> Dictionary:
	var mode: Variant=cache_options.get("stateCacheOwnership","auto")
	if not mode is String or mode not in ["auto","runner","retain"]: return Result.failure("invalid-state-cache-ownership")
	var owned: bool=mode!="retain"
	var created: Dictionary=load("res://game/ops/content/start.gd").begin_campaign(db,world,start if start.contains("/") else "start/"+start,seed)
	if not Result.is_ok(created): return created
	var state: Dictionary=created.value
	for command: Dictionary in commands:
		var record: Variant=command.get("battle")
		var consumed: Dictionary={"value":false,"error":null}
		var opts: Dictionary={"releaseTransientCache":owned}
		if record!=null:
			opts["battle"]=func(s: Dictionary,ctx: Dictionary,sortie: Dictionary) -> Dictionary:
				var actual:=Canonical.canonical_json(sortie)
				if not Result.is_ok(actual): consumed["error"]=actual; return actual
				var expected:=Canonical.canonical_json(record.sortie)
				if not Result.is_ok(expected): consumed["error"]=expected; return expected
				if actual.value!=expected.value: consumed["error"]=Result.failure("battle-record-sortie-mismatch"); return consumed.error
				consumed["value"]=true
				if not record.outcome.ok: return record.outcome
				var rng:=Clone.clone_value(record.rng)
				if not rng.ok: consumed["error"]=rng; return rng
				s["rng"]=rng.value; s["effectCounter"]=record.effectCounter
				if record.has("result"):
					var applied: Dictionary=load("res://game/ops/sortie/run.gd").apply_sortie_result(s,ctx,sortie,record.result)
					if not Result.is_ok(applied): consumed["error"]=applied; return applied
				return record.outcome
		var output: Dictionary=load("res://game/ops/time/commands.gd").apply_command(state,db,world,command,opts)
		if consumed.error!=null:
			if owned: _release_pair(state,output.state,world)
			return consumed.error
		var previous: Dictionary=state
		state=output.state
		if owned and not is_same(previous,state): Actors.forget_state_cache(previous,world)
		if record!=null and not consumed.value:
			if owned: Actors.forget_state_cache(state,world)
			return Result.failure("unused-battle-record")
	return Result.success(state)
