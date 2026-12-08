extends RefCounted

static func read_json(path: String) -> Dictionary:
	var parsed: Dictionary=preload("res://game/platform/content_files.gd").read_json(path)
	if not parsed.ok: return parsed
	return load("res://tests/godot/value_codec.gd").decode(parsed.value)

static func _negative_zero(value: float) -> bool:
	if value!=0: return false
	var bytes:=PackedByteArray(); bytes.resize(8); bytes.encode_double(0,value)
	return (bytes[7]&0x80)!=0

static func number_equal(a: Variant,b: Variant) -> bool:
	if a is int and b is int: return a==b
	if a is float and b is float:
		if a==0 and b==0: return _negative_zero(a)==_negative_zero(b)
		return a==b or is_nan(a) and is_nan(b)
	var integer: int=a if a is int else b
	var decimal: float=b if b is float else a
	if not is_finite(decimal) or decimal< -9223372036854775808.0 or decimal>=9223372036854775808.0 or floorf(decimal)!=decimal: return false
	if decimal==0 and _negative_zero(decimal): return false
	return float(integer)==decimal and int(decimal)==integer

static func first_difference(a: Variant,b: Variant,path: String="$") -> Variant:
	return _first_difference(a,b,path,{"actual":[],"expected":[],"actualBuckets":{},"expectedBuckets":{}})

static func _identity(value: Variant,containers: Array,buckets: Dictionary) -> int:
	var bucket: int=preload("res://game/core/clone_state.gd")._identity_bucket(value)
	var candidates: Array=buckets.get(bucket,[])
	for index: int in candidates:
		if is_same(value,containers[index]): return index
	var index: int=containers.size()
	containers.append(value); candidates.append(index); buckets[bucket]=candidates
	return index

static func _first_difference(a: Variant,b: Variant,path: String,graph: Dictionary) -> Variant:
	if (a is int or a is float) and (b is int or b is float):
		return null if number_equal(a,b) else {"path":path,"actual":a,"expected":b}
	if a is Array and b is Array or a is Dictionary and b is Dictionary:
		var actual_count: int=graph.actual.size(); var expected_count: int=graph.expected.size()
		var actual_id:=_identity(a,graph.actual,graph.actualBuckets)
		var expected_id:=_identity(b,graph.expected,graph.expectedBuckets)
		if actual_id<actual_count or expected_id<expected_count:
			if actual_id!=expected_id or actual_id>=actual_count or expected_id>=expected_count:
				return {"path":path+".<reference>","actual":"container #%s"%actual_id,"expected":"container #%s"%expected_id}
			return null
	if a is Array and b is Array:
		if a.size()!=b.size(): return {"path":path+".length","actual":a.size(),"expected":b.size()}
		for i in a.size():
			var found: Variant=_first_difference(a[i],b[i],path+"[%s]"%i,graph)
			if found!=null: return found
		return null
	if a is Dictionary and b is Dictionary:
		var keys: Array=a.keys(); keys.sort()
		var expected_keys: Array=b.keys(); expected_keys.sort()
		if keys!=expected_keys: return {"path":path+".keys","actual":keys,"expected":expected_keys}
		for key: String in keys:
			var found: Variant=_first_difference(a[key],b[key],path+"."+key,graph)
			if found!=null: return found
		return null
	return null if typeof(a)==typeof(b) and a==b else {"path":path,"actual":a,"expected":b}

static func compare(t: Variant,a: Variant,b: Variant,label: String) -> void:
	var diff: Variant=first_difference(a,b)
	if diff==null: t.ok(true,label+" complete value")
	else: t.ok(false,label+" first difference "+diff.path+" actual="+_brief(diff.actual)+" expected="+_brief(diff.expected))

static func _brief(value: Variant) -> String:
	if value is Dictionary: return "Dictionary(%s keys)"%value.size()
	if value is Array: return "Array(%s items)"%value.size()
	if value is float and value==0: return "-0.0" if _negative_zero(value) else "+0.0"
	return str(value).left(160)
