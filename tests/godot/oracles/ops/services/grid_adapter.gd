extends RefCounted
const Result=preload("res://game/core/result.gd")
const FIELDS: Array=["id","width","height","base","terrains","region","regionKeys","road","dark","land"]
const TYPES: Dictionary={"base":"Uint8Array","region":"Uint16Array","dark":"Uint8Array","road":"Set<number>"}

static func matches(value: Dictionary) -> bool:
	return value.has("$gridMap") or value.has("$gridArray") or value.has("$gridRoads")

static func _integer(value: Variant, maximum: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value>=0 and value<=maximum and floor(value)==value

static func _fields(value: Variant) -> bool:
	if not value is Dictionary or value.size()!=FIELDS.size(): return false
	for key: Variant in value:
		if not key is String: return false
	for key: String in FIELDS:
		if not value.has(key): return false
	return true

static func _map_error(value: Variant) -> String:
	if not _fields(value): return "GridMap fields"
	if not value.id is String or not _integer(value.width,9007199254740991) or value.width<1 or not _integer(value.height,9007199254740991) or value.height<1: return "GridMap dimensions"
	if int(value.width)>9007199254740991 / int(value.height): return "GridMap dimensions product"
	var length: int=int(value.width)*int(value.height)
	if length<1 or not _integer(value.land,length): return "GridMap land"
	if not value.terrains is Array or not value.regionKeys is Array: return "GridMap definition arrays"
	for key: String in ["base","region","dark"]:
		if not value[key] is Array or value[key].size()!=length: return "GridMap array length "+key
		for number: Variant in value[key]:
			if not _integer(number,65535 if key=="region" else 255): return "GridMap array range "+key
	if not value.road is Dictionary: return "GridMap road Dictionary"
	for key: Variant in value.road:
		if not key is int or key<0 or key>=length or not value.road[key] is bool or value.road[key]!=true: return "GridMap road index/value"
	return ""

static func decode(value: Dictionary, manifest: Dictionary, refs: Dictionary, pointer: String, state: Variant, decoder: Callable) -> Dictionary:
	if value.size()!=1: return Result.failure("GridMap marker extra keys")
	if value.has("$gridMap"):
		var map_marker: Variant=value["$gridMap"]
		if not map_marker is Dictionary or map_marker.size()!=2 or map_marker.get("schema")!="ops-grid-map/1" or not _fields(map_marker.get("fields")): return Result.failure("GridMap map_marker schema")
		var output: Dictionary={}; refs[pointer]=output
		for key: String in FIELDS:
			var encoded: Variant=map_marker.fields[key]
			var decoded: Dictionary=decoder.call(encoded,manifest,refs,pointer+"/"+key,state)
			if not decoded.ok: return decoded
			output[key]=decoded.value
			if TYPES.has(key):
				var target: String=encoded.get("$reference",pointer+"/"+key) if encoded is Dictionary else pointer+"/"+key
				if refs.get("@grid-kind:"+target)!=TYPES[key]: return Result.failure("GridMap field source type "+key)
		var error: String=_map_error(output)
		return Result.success(output) if error=="" else Result.failure(error)
	var tag: String="$gridArray" if value.has("$gridArray") else "$gridRoads"
	var marker: Variant=value[tag]
	if not marker is Dictionary or marker.size()!=2 or not marker.get("values") is Array: return Result.failure("GridMap container marker")
	var kind: Variant=marker.get("kind")
	if (tag=="$gridArray" and kind not in ["Uint8Array","Uint16Array"]) or (tag=="$gridRoads" and kind!="Set<number>"): return Result.failure("GridMap container kind")
	var container: Variant=[] if tag=="$gridArray" else {}
	refs[pointer]=container; refs["@grid-kind:"+pointer]=kind
	for number: Variant in marker.values:
		if not _integer(number,65535 if kind=="Uint16Array" else 255 if kind=="Uint8Array" else 9007199254740991): return Result.failure("GridMap container range")
		if container is Array: container.append(int(number))
		else:
			if container.has(int(number)): return Result.failure("GridMap duplicate road index")
			container[int(number)]=true
	return Result.success(container)

static func difference(actual: Variant, expected: Dictionary, manifest: Dictionary, root: Variant, path: String, nodes: Dictionary, compare: Callable, claim: Callable) -> String:
	if expected.size()!=1: return path+" GridMap marker keys"
	if expected.has("$gridMap"):
		var map_marker: Variant=expected["$gridMap"]
		if not map_marker is Dictionary or map_marker.get("schema")!="ops-grid-map/1" or not _fields(map_marker.get("fields")): return path+" GridMap schema"
		var invalid: String=_map_error(actual)
		if invalid!="": return path+" "+invalid
		var map_alias: String=claim.call(actual,nodes,path)
		if map_alias!="": return path+" unexpectedly merged with "+map_alias
		for key: String in FIELDS:
			var field_error: String=compare.call(actual[key],map_marker.fields[key],manifest,root,path+"."+key,nodes)
			if field_error!="": return field_error
		return ""
	var tag: String="$gridArray" if expected.has("$gridArray") else "$gridRoads"
	var marker: Variant=expected[tag]
	if not marker is Dictionary or marker.size()!=2 or not marker.get("values") is Array: return path+" GridMap container marker"
	var kind: Variant=marker.get("kind")
	if (tag=="$gridArray" and kind not in ["Uint8Array","Uint16Array"]) or (tag=="$gridRoads" and kind!="Set<number>"): return path+" GridMap container kind"
	if (tag=="$gridArray" and not actual is Array) or (tag=="$gridRoads" and not actual is Dictionary): return path+" GridMap native container"
	var alias: String=claim.call(actual,nodes,path)
	if alias!="": return path+" unexpectedly merged with "+alias
	var values: Array=actual if actual is Array else actual.keys()
	if values.size()!=marker.values.size(): return path+" GridMap container length"
	for index in values.size():
		if not _integer(values[index],65535 if kind=="Uint16Array" else 255 if kind=="Uint8Array" else 9007199254740991): return path+" GridMap container range"
		if actual is Dictionary and (not values[index] is int or not actual[values[index]] is bool or actual[values[index]]!=true): return path+" GridMap road value"
		var error: String=compare.call(values[index],marker.values[index],manifest,root,path+"["+str(index)+"]",nodes)
		if error!="": return error
	return ""
