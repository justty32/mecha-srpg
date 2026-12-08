extends RefCounted

const Definitions = preload("res://game/core/definitions.gd")
const Clone = preload("res://game/core/clone_state.gd")
const Result = preload("res://game/core/result.gd")
const Values = preload("res://game/content/value.gd")

static func empty_registries() -> Dictionary:
	var result: Dictionary = {}
	for kind in Definitions.REGISTRY_KINDS:
		result[kind] = {}
	return result


static func merge_registry(registries: Dictionary, file: Dictionary) -> Dictionary:
	for entry in file.entries:
		var copied := Clone.clone_value(entry)
		if not Result.is_ok(copied):
			return copied
		registries[file.kind][entry.id] = copied.value
	return Result.success(null)


static func has_entry(registries: Dictionary, kind: String, id: String) -> bool:
	return registries.get(kind, {}).has(id)


static func attr_by_role(registries: Dictionary, role: String) -> Variant:
	for id in Values.keys(registries.attrs):
		if registries.attrs[id].get("role") == role:
			return id
	return null
