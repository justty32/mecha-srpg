extends RefCounted
const Result=preload("res://game/core/result.gd")
const JsonFiles=preload("res://game/platform/content_files.gd")
const Numbers=preload("res://game/content/json_numbers.gd")
const JOB_KINDS: Array=["repair","rebuild","research","graft","incubate","install","mod","restrain","mount","embalm","prune"]

static func is_space(character: String) -> bool:
	if character.is_empty(): return false
	var code: int=character.unicode_at(0)
	return code>=0x09 and code<=0x0d or code in [0x20,0xa0,0x1680,0x2028,0x2029,0x202f,0x205f,0x3000,0xfeff] or code>=0x2000 and code<=0x200a

static func trim_string(value: String) -> String:
	var first:=0; var last:=value.length()
	while first<last and is_space(value[first]): first+=1
	while last>first and is_space(value[last-1]): last-=1
	return value.substr(first,last-first)

static func json(text: String) -> Dictionary:
	return JsonFiles.parse_json(text)

static func tokenize(line: String) -> Dictionary:
	var tokens: Array=[]
	var i:=0
	while i<line.length():
		if is_space(line[i]): i+=1; continue
		var start:=i
		if line[i]=='"':
			i+=1
			while i<line.length() and line[i]!='"':
				if line[i]=='\\': i+=1
				i+=1
			if i>=line.length(): return Result.failure("引號未結束")
			i+=1
			var parsed:=json(line.substr(start,i-start))
			if not Result.is_ok(parsed): return parsed
			tokens.append(parsed.value)
		elif line[i] in ["{","["]:
			var depth:=0
			var quoted:=false
			while i<line.length():
				var ch:=line[i]; i+=1
				if quoted and ch=='\\': i+=1; continue
				if ch=='"': quoted=not quoted
				if not quoted:
					if ch in ["{","["]: depth+=1
					if ch in ["}","]"]: depth-=1
				if depth<=0 and not quoted: break
			if depth!=0 or quoted: return Result.failure("JSON 未結束")
			tokens.append(line.substr(start,i-start))
		else:
			while i<line.length() and not is_space(line[i]): i+=1
			tokens.append(line.substr(start,i-start))
		if i<line.length() and not is_space(line[i]): return Result.failure("參數間需要空白")
	return Result.success(tokens)

static func structured(text: String,kind: String) -> Dictionary:
	var parsed:=json(text)
	if not Result.is_ok(parsed): return parsed
	var value: Variant=parsed.value
	if not value is Dictionary: return Result.failure("需要 JSON 物件")
	var allowed: Array=["id","kind","target","needHours","doneHours","materials","paid","priority","part","layer","component"] if kind=="job" else ["id","day","contract","loc","place","rift","trigger","units","supplies","injected","actors","ambush","operation"]
	for key: String in value:
		if not key in allowed: return Result.failure("未知欄位 "+key)
	for key in ["id","target","part","component","contract","place","rift"]:
		if value.has(key) and not value[key] is String: return Result.failure(key+" 必須是 id／文字")
	for key in ["needHours","doneHours","priority","layer","day"]:
		if value.has(key) and (not (value[key] is int or value[key] is float) or not is_finite(float(value[key]))): return Result.failure(key+" 必須是有限數字")
	if value.has("kind") and not value.kind in JOB_KINDS: return Result.failure("未知工作種類")
	if value.has("paid") and not value.paid is bool: return Result.failure("paid 必須是布林值")
	if value.has("trigger") and not value.trigger in ["contract","ambush","defend","ruin-exit","collection","intercept","operation"]: return Result.failure("未知出戰來源")
	var valid:=_visit(value)
	return parsed if Result.is_ok(valid) else valid

static func _visit(value: Variant) -> Dictionary:
	if (value is float or value is int) and not is_finite(float(value)): return Result.failure("數字必須有限")
	if value is Dictionary:
		for key: String in value:
			if key in ["__proto__","constructor","prototype"]: return Result.failure("非法欄位")
			var valid:=_visit(value[key])
			if not Result.is_ok(valid): return valid
	elif value is Array:
		for child: Variant in value:
			var valid:=_visit(child)
			if not Result.is_ok(valid): return valid
	return Result.success(null)
