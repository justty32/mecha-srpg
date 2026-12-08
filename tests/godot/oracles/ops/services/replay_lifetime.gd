extends RefCounted
const Actors=preload("res://game/ops/world/actors.gd")
const ContextAdapter=preload("res://tests/godot/oracles/ops/services/context_adapter.gd")

## The oracle owns all adapters and decoded roots in this dictionary.
## Call only between independent records or when the domain has finished.
## Original assertion helpers retain scalars or detached snapshots, never these roots.
static func close_records(databases: Dictionary) -> void:
	ContextAdapter.reset()
	for db: RefCounted in databases.values():
		for kind: String in ["depth","route"]:
			for entry: Dictionary in db.get_meta("actor_"+kind+"_cache",[]).duplicate():
				Actors.forget_state_cache(entry.state,db)
