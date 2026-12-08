extends RefCounted
const Verbs=preload("res://game/ops/text/verbs.gd")
const Format=preload("res://game/ops/text/format.gd")
const Parse=preload("res://game/ops/text/parse.gd")
const Tokens=preload("res://game/ops/text/tokenize.gd")
const Templates=preload("res://game/ops/text/templates.gd")

class CompareProbe:
	extends RefCounted
	var failed: int=0
	func ok(value: Variant,_label: String) -> void:
		if not value: failed+=1
	func eq(_actual: Variant,_expected: Variant,_label: String) -> void:
		pass

static func run(t: Variant) -> bool:
	var compare: Script=preload("res://tests/godot/ops/text/oracle_compare.gd")
	var zero_bytes:=PackedByteArray(); zero_bytes.resize(8); zero_bytes[7]=0x80
	var negative_zero: float=zero_bytes.decode_double(0)
	var sign_bytes:=PackedByteArray(); sign_bytes.resize(8); sign_bytes.encode_double(0,negative_zero)
	t.eq(sign_bytes[7]&0x80,0x80,"negative zero fixture IEEE sign bit is set")
	t.ok(compare.first_difference(9007199254740993,9007199254740992.0)!=null,"comparator rejects lossy int/float equality")
	t.ok(compare.first_difference(9007199254740993,9007199254740992)!=null,"comparator keeps int/int exact")
	t.eq(compare.first_difference(0,0.0),null,"comparator allows exact int/float zero")
	t.ok(compare.first_difference(9223372036854775807,9223372036854775808.0)!=null,"comparator rejects float outside int64")
	t.ok(compare.first_difference(negative_zero,0.0)!=null,"comparator keeps negative zero bit")
	t.ok(compare.first_difference(0,negative_zero)!=null,"integer zero cannot hide negative float zero")
	var probe:=CompareProbe.new()
	compare.compare(probe,negative_zero,0.0,"forced negative-zero difference")
	compare.compare(probe,9007199254740993,9007199254740992.0,"forced lossy integer difference")
	t.eq(probe.failed,2,"exact comparator differences count failures despite permissive eq")
	var shared: Dictionary={"n":1}; var other: Dictionary={"n":1}
	var actual_shared: Dictionary={"n":1}; var actual_other: Dictionary={"n":1}
	t.eq(compare.first_difference([actual_shared,actual_other],[shared,other]),null,"distinct same-valued containers remain legal")
	t.eq(compare.first_difference([actual_shared,actual_shared],[shared,shared]),null,"same alias pair remains legal")
	t.ok(compare.first_difference([actual_shared,actual_other],[shared,shared])!=null,"comparator rejects lost expected alias")
	t.ok(compare.first_difference([actual_shared,actual_shared],[shared,other])!=null,"comparator rejects wrongly merged containers")
	compare.compare(probe,[actual_shared,actual_other],[shared,shared],"forced lost alias")
	compare.compare(probe,[actual_shared,actual_shared],[shared,other],"forced wrong merge")
	t.eq(probe.failed,4,"graph topology differences count failures despite permissive eq")
	var actual_cycle: Dictionary={}; actual_cycle["self"]=actual_cycle
	var expected_cycle: Dictionary={}; expected_cycle["self"]=expected_cycle
	t.eq(compare.first_difference(actual_cycle,expected_cycle),null,"graph comparator stops on revisited cyclic pair")
	actual_cycle.erase("self"); expected_cycle.erase("self")
	var state: Dictionary={"actors":{},"mechs":{},"roster":{"persons":{},"names":{}},"contracts":{},"jobs":[],"inventory":{"components":[]},"places":{}}
	var world: RefCounted=load("res://game/ops/content/worlddb.gd").new()
	t.eq(Parse.parse("wait 9007199254740991",state,world),{"v":"wait","days":9007199254740991},"text accepts exact maximum safe integer")
	t.ok(Parse.parse("wait 9007199254740992",state,world).has("error"),"text rejects next unsafe integer")
	t.eq(Parse.parse('sail "9007199254740991,1"',state,world),{"v":"sail","to":{"x":9007199254740991,"y":1}},"waypoint accepts exact maximum safe coordinate")
	t.ok(Parse.parse("wait +2",state,world).has("error"),"shared Number does not loosen text digit grammar")
	var numeric_world: Dictionary=load("res://game/ops/content/worlddb.gd").create_world_db([{"id":"base"}],{"templates":{"base:templates/default":{"id":"base:templates/default","entries":{"Numeric":{"kind":"info","text":"{amount}"}}}}})
	t.ok(numeric_world.ok,"numeric event template fixture")
	if numeric_world.ok:
		for pair: Array in [["0.125","0.1"],["-0.001","0"],["1000000000000000128","1000000000000000100"],["Infinity","Infinity"],["NaN","NaN"]]:
			var amount: float=load("res://game/core/number_text.gd").number(pair[0])
			t.eq(Templates.event_log({"seq":0,"day":0,"type":"Numeric","payload":{"amount":amount}},state,numeric_world.value).text,pair[1],"visible Number(toFixed) event text "+pair[0])
	t.eq(Verbs.VERBS.size(),28,"text all verbs")
	for entry: Dictionary in Verbs.VERBS:
		t.eq(Verbs.find_verb(entry.zh),entry.v,"Chinese verb "+entry.v)
		t.eq(Verbs.find_verb(entry.v.to_upper()),entry.v,"ASCII verb "+entry.v)
	t.eq(Verbs.find_verb("跳舞"),null,"unknown verb")
	for code in [0x09,0x0a,0x0b,0x0c,0x0d,0x20,0xa0,0x1680,0x2000,0x200a,0x2028,0x2029,0x202f,0x205f,0x3000,0xfeff]:
		var separator: String=String.chr(code)
		t.eq(Tokens.tokenize(separator+"wait"+separator+"2"+separator),{"ok":true,"value":["wait","2"]},"JavaScript whitespace token delimiter "+str(code))
		t.eq(Tokens.trim_string(separator+"name"+separator),"name","JavaScript trim boundary "+str(code))
	for code in [0x85,0x180e,0x200b]:
		t.eq(Tokens.tokenize("wait"+String.chr(code)+"2").value,["wait"+String.chr(code)+"2"],"JavaScript excludes non-whitespace "+str(code))
	t.eq(Templates.interpolate("{a.b}：{zero}/{missing}/{a.__proto__}",{"a":{"b":"潮"},"zero":0}),"潮：0//","nested/zero/prototype interpolation")
	t.eq(Templates.interpolate("{t}/{f}",{"t":true,"f":false}),"true/false","boolean interpolation")
	for line in ['談 "未結束','出戰 {"id":"unterminated"','看 "name"tail']:
		t.eq(Tokens.tokenize(line).ok,false,"reject malformed token "+line)
	t.eq(Tokens.tokenize('talk "含 空白與\\\"引號\\\""').value,["talk","含 空白與\"引號\""],"escaped quoted token")
	for source in ['{"day":"bad"}','{"unknown":1}','{"day":1,"units":{"prototype":1}}','{"day":1,}']:
		t.eq(Tokens.structured(source,"sortie").ok,false,"structured rejection "+source)
	for cmd: Dictionary in [{"v":"wait","days":2},{"v":"sortie","sortie":{}},{"v":"queue","job":{"kind":"repair","target":"mech-1","layer":0}},{"v":"trade","market":"market/x","buy":[],"sell":[]},{"v":"sail","to":{"x":120,"y":44}},{"v":"sail","to":{"actor":"鹽鷗"}},{"v":"talk","who":"person-1","topic":"含 空白與\"引號\""}]:
		var formatted: Dictionary=Format.format_command(cmd)
		t.ok(formatted.ok,"format success "+cmd.v)
		if formatted.ok: t.ok(Tokens.tokenize(formatted.value).ok,"formatted tokenizes "+cmd.v)
	for cmd: Dictionary in [{"v":"map"},{"v":"dock"},{"v":"drift"},{"v":"save"},{"v":"wait","days":2},{"v":"sortie","sortie":{}},{"v":"queue","job":{"kind":"repair","target":"mech-1","layer":0}},{"v":"choose","choice":1},{"v":"load","slot":0},{"v":"help"},{"v":"sail","to":{"x":120,"y":44}},{"v":"sail","to":{"actor":"鹽鷗"}}]:
		var formatted: Dictionary=Format.format_command(cmd)
		t.ok(formatted.ok,"round trip format success "+cmd.v)
		if not formatted.ok: continue
		var parsed: Dictionary=Parse.parse(formatted.value,state,world)
		t.eq(preload("res://game/core/eventlog.gd").canonical_json(parsed),preload("res://game/core/eventlog.gd").canonical_json(cmd),"pure command round trip canonical "+cmd.v)
	for bad in ["等 -1","等 1.5","圖 多餘",'出戰 {"day":"bad"}',"排 repair",'談 "未結束']:
		t.ok(Parse.parse(bad,state,world).has("error"),"invalid grammar "+bad)
	for pair: Array in [[1.0,"1"],[negative_zero,"0"],[1e-7,"1e-7"],[1e-6,"0.000001"],[1e20,"100000000000000000000"],[1e21,"1e+21"]]:
		t.eq(Format.format_command({"v":"wait","days":pair[0]}).value,"wait "+pair[1],"visible JS Number "+pair[1])
	t.eq(Format.format_command({"v":"sail","to":{"x":120.0,"y":negative_zero}}).value,'sail "120,0"',"waypoint JS numbers")
	t.eq(Format.format_command({"v":"queue","job":{"kind":"repair","target":"mech-1","layer":0.0}}).value,'queue {"kind":"repair","target":"mech-1","layer":0}',"JSON command number and insertion order")
	var missing: Variant=load("res://game/core/undefined.gd").value()
	for pair: Array in [[{"v":"look","target":missing},"look"],[{"v":"talk","who":"p","topic":missing},'talk "p"'],[{"v":"sail","to":"place/dhaka","via":missing},'sail "place/dhaka"'],[{"v":"board","contract":missing},"board"],[{"v":"accept","contract":"c","ask":missing},'accept "c"'],[{"v":"assign","person":"p","seat":missing,"role":missing},'assign "p"'],[{"v":"accompany","soul":"s","by":"p","node":missing},'accompany "s" "p"'],[{"v":"trade","market":"m","buy":missing,"sell":missing},'trade "m"'],[{"v":"help","v2":missing},"help"]]:
		t.eq(Format.format_command(pair[0]),{"ok":true,"value":pair[1]},"format optional own undefined omitted "+pair[0].v)
	var cycle: Dictionary={}; cycle["cycle"]=cycle
	t.eq(Format.format_command({"v":"sortie","sortie":cycle}).ok,false,"format cycle rejected")
	cycle.erase("cycle")
	if FileAccess.file_exists("res://tests/godot/oracles/ops/integration/text/fixture.json"):
		if load("res://tests/godot/ops/text/oracle_suite.gd").run(t)!=true: return false
	else: t.ok(false,"text full source oracle required")
	return true
