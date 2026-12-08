extends RefCounted
const JsJson = preload("res://game/core/js_json.gd")
const Undefined = preload("res://game/core/undefined.gd")
const Values = preload("res://game/core/js_value.gd")
const VIS = ["public", "rumor", "hidden"]
const CONTINENTS = ["亞洲", "歐洲", "非洲", "北美", "南美", "大洋洲", "南極", "月面", "軌道"]
var errors: Array = []
var warns: Array = []
var ids: Dictionary = {}
var docs: Array = []

func same(a: Variant, b: Variant) -> bool:
	return Values.same_value_zero(a, b)

func value(rec: Variant, key: String) -> Variant:
	return rec.get(key, Undefined.value()) if rec is Dictionary else Undefined.value()

func quoted(v: Variant) -> String:
	var result := JsJson.stringify(v)
	return "undefined" if not result.ok or Undefined.is_undefined(result.value) else result.value

func text(v: Variant) -> String:
	if v is String: return v
	if v is Dictionary: return "[object Object]"
	if v is Array:
		var parts: Array = []
		for item: Variant in v: parts.append("" if item == null or Undefined.is_undefined(item) else text(item))
		return ",".join(parts)
	if v is float and not is_finite(v): return "NaN" if is_nan(v) else ("-Infinity" if v < 0 else "Infinity")
	return quoted(v)

func matches(pattern: String, v: Variant) -> bool:
	var regex := RegEx.new()
	regex.compile(pattern)
	return regex.search(text(v)) != null

func date(v: Variant) -> bool:
	return matches("^-?[0-9]{1,5}(-[0-9]{2}){0,2}$", v)

func game_ref(v: Variant) -> bool:
	return matches("^base:[a-z][a-z0-9-]*/[a-z0-9][a-z0-9-]*$", v)

func string_array(v: Variant) -> bool:
	return v is Array and v.all(func(x: Variant) -> bool: return x is String)

func ref(v: Variant, kind: String, where: String) -> void:
	if not v is String: errors.append("%s: 引用不是字串 (%s)" % [where, quoted(v)]); return
	if not v.begins_with(kind + "/"): errors.append("%s: 引用 %s 應為 %s/…" % [where, v, kind]); return
	if not ids.has(v): errors.append("%s: 引用 %s 不存在" % [where, v])

func ref_array(v: Variant, kind: String, where: String) -> void:
	if not string_array(v): errors.append(where + ": 應為字串陣列"); return
	for id: String in v: ref(id, kind, where)

func visibility(v: Variant, where: String) -> void:
	if not Undefined.is_undefined(v) and not v in VIS:
		errors.append("%s.visibility: %s 應為 public／rumor／hidden" % [where, quoted(v)])

func check_visibility(rec: Dictionary, where: String) -> void:
	visibility(value(rec, "visibility"), where)
	if rec.has("fieldVisibility"):
		var fv: Variant = rec.fieldVisibility
		if not fv is Dictionary: errors.append(where + ".fieldVisibility: 應為物件")
		else:
			for k: String in fv:
				var w := where + ".fieldVisibility." + k
				if k in ["id", "name", "visibility", "fieldVisibility", "secrets"]: errors.append(w + ": 這欄不能單獨標可見度")
				elif not rec.has(k): errors.append(w + ": 條目沒有這欄")
				if not fv[k] in VIS: errors.append("%s: %s 應為 public／rumor／hidden" % [w, quoted(fv[k])])
	if not rec.has("secrets"): return
	if not rec.secrets is Array: errors.append(where + ".secrets: 應為陣列"); return
	for i: int in range(rec.secrets.size()):
		var s: Variant = rec.secrets[i]
		var w := "%s.secrets[%s]" % [where, i]
		# The source treats arrays as objects here; their named fields are missing.
		if not (s is Dictionary or s is Array): errors.append(w + ": 應為物件"); continue
		var content: Variant = value(s, "text")
		if not content is String or content.is_empty(): errors.append(w + ".text: 缺或非字串")
		if not value(s, "visibility") in ["rumor", "hidden"]: errors.append(w + ".visibility: 必填，應為 rumor／hidden")
		if s is Dictionary and s.has("date") and not date(s.date): errors.append("%s.date: %s 格式錯" % [w, text(s.date)])
		if s is Dictionary and s.has("note") and not s.note is String: errors.append(w + ".note: 應為字串")
		if s is Dictionary and s.has("knownBy"):
			if not string_array(s.knownBy): errors.append(w + ".knownBy: 應為字串陣列")
			else:
				for id: String in s.knownBy: ref(id, "character" if id.split("/")[0] == "character" else "faction", w + ".knownBy")
		if s is Dictionary:
			for k: String in s:
				if not k in ["text", "visibility", "date", "knownBy", "note"]: warns.append(w + ": 未登記欄位 " + k)

func check_body(rec: Dictionary, where: String) -> void:
	if not rec.get("body") is String: return
	var body: String = rec.body
	var whitespace := RegEx.new()
	whitespace.compile("\\s")
	# JavaScript length counts UTF-16 code units.
	var n := whitespace.sub(body, "", true).to_utf16_buffer().size() / 2
	if n < 200: warns.append("%s: body 只有 %s 字（目標 300–1500）" % [where, n])
	if n > 2200: warns.append("%s: body %s 字（目標 300–1500）" % [where, n])
	if matches("(?i)<[a-z][^>]*>", body): errors.append(where + ": body 含 HTML")
