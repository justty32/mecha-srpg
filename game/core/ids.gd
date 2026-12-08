extends RefCounted

const JsNumber = preload("res://game/core/js_number.gd")
const Result = preload("res://game/core/result.gd")

const CONTENT_KINDS := [
	"frame", "bodyplan", "component", "ability", "effect", "person", "soultree",
	"terrain", "map", "faction", "species", "monster", "scenario", "loot", "aiprofile", "curve",
]
const KIND_FOLDERS := {
	"frame": "frames", "bodyplan": "bodyplans", "component": "components", "ability": "abilities",
	"effect": "effects", "person": "persons", "soultree": "soultrees", "terrain": "terrains", "map": "maps",
	"faction": "factions", "species": "species", "monster": "monsters", "scenario": "scenarios",
	"loot": "loot", "aiprofile": "aiprofiles", "curve": "curves",
}
const ID_PATTERN := r"\A(?:([a-z0-9][a-z0-9-]*):)?([a-z][a-z0-9-]*)/([a-z0-9][a-z0-9._-]*)\z"

static var _id_pattern := RegEx.create_from_string(ID_PATTERN)


static func is_content_kind(kind: String) -> bool:
	return kind in CONTENT_KINDS


static func parse_id(id: String) -> Variant:
	var match_result := _id_pattern.search(id)
	if match_result == null:
		return null
	var pack := match_result.get_string(1)
	return {"pack": null if pack.is_empty() else pack, "kind": match_result.get_string(2), "name": match_result.get_string(3)}


static func qualify_id(id: String, pack: String, errors: Array = []) -> Dictionary:
	var parsed: Variant = parse_id(id)
	if parsed == null:
		return Result.failure("bad id: " + id, errors)
	return Result.success(id if parsed.pack != null else pack + ":" + id)


static func kind_of(id: String) -> Variant:
	var parsed: Variant = parse_id(id)
	return null if parsed == null else parsed.kind


static func cell_key(x: float, y: float) -> String:
	return "%s,%s" % [_number_string(x), _number_string(y)]


static func _number_string(value: float) -> String:
	if is_nan(value):
		return "NaN"
	if is_inf(value):
		return "-Infinity" if value < 0.0 else "Infinity"
	return JsNumber.format_number(value)
