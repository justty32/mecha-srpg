extends RefCounted

const Definitions = preload("res://game/core/definitions.gd")
const Values = preload("res://game/content/value.gd")

static func empty_registries() -> Dictionary:
	var result: Dictionary = {}
	for kind in Definitions.REGISTRY_KINDS:
		result[kind] = {}
	return result


static func merge_registry(registries: Dictionary, file: Dictionary) -> void:
	for entry in file.entries:
		registries[file.kind][entry.id] = entry.duplicate(true)


static func has_entry(registries: Dictionary, kind: String, id: String) -> bool:
	return registries.get(kind, {}).has(id)


static func attr_by_role(registries: Dictionary, role: String) -> Variant:
	for id in Values.keys(registries.attrs):
		if registries.attrs[id].get("role") == role:
			return id
	return null
