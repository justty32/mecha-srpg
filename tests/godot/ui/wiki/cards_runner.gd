extends SceneTree
const Index = preload("res://game/ui/wiki/index.gd")
const Cards = preload("res://game/ui/wiki/cards.gd")
var passed := 0
var failed := 0
func _initialize() -> void:
	call_deferred("run")
func check(condition: bool, name: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		print("FAIL ", name)
func record(id: String, data: Dictionary, pack: String = "base") -> Dictionary:
	var definition: Dictionary = data.duplicate(true)
	definition.id = id
	return {"pack":pack, "path":id + ".json", "data":definition}
func run() -> void:
	var index := Index.new()
	index.build([
		record("ability/test", {"name":"能力", "mode":"activated", "costs":[{"pool":"ap", "amount":2}], "produces":[{"pool":"heat", "amount":15}], "target":{"kind":"unit", "range":{"min":1,"max":6}}, "packets":[{"type":"thermal", "amount":21, "future":{"bonus":4}}], "effects":["effect/missing"]}),
		record("effect/test", {"name":"效果"}),
		record("future/test", {"name":"未來資料", "added":{"numeric":7, "list":["effect/test","effect/missing"], "keyed":{"effect/test":{"ratio":0.5}}, "enabled":false}}),
		record("species/test", {"name":"裂爪", "family":"beast", "gradeRange":["C","B"], "bodyPlan":"bodyplan/test", "baseAttrsByGrade":{"C":{"initiative":7}}, "pools":[{"id":"ap","max":9}]}),
		record("bodyplan/test", {"name":"構型", "parts":[{"name":"核心", "layers":[{"type":"armor","hp":20},{"type":"organ","hp":10,"structural":true}], "seats":[{"id":"pilot","accepts":["pilot"]}]}]}),
		record("monster/test", {"species":"species/test", "grade":"B", "epithet":"孤潮"}),
		record("soultree/test", {"name":"天賦樹"}),
		record("person/test", {"name":"人物", "kind":"soul", "attrs":{"accuracy":55}, "pools":[{"id":"ap","max":9}], "traits":[], "perks":[], "will":{"beliefs":["protect"]}, "growth":{"tree":"soultree/test","companionshipRate":1.5}}),
		record("faction/test", {"name":"港盟", "relations":[{"faction":"faction/other", "stance":"tense", "note":"航線爭議"}], "type":"大勢力", "scale":"兩座港口", "founded":"約2037", "hq":"北港", "leaders":["character/captain"], "ideology":"守望", "places":["place/port"], "mechSeries":["海潮一型"], "ancientMech":{"name":"潮母","foundAt":"place/port","doctrine":"護航"}, "gameRefs":["base:bodyplan/test"]}, "lore"),
		record("faction/other", {"name":"爐城"}, "lore"),
		record("character/captain", {"name":"船長","born":"2037","died":"不明","role":"領袖","mech":"潮母"}, "lore"),
		record("place/port", {"name":"北港","region":"海岸","continent":"亞洲","world":"earth","kind":"港","status2108":"守住"}, "lore"),
		record("frame/named", {"name":"某機","nameEn":"Exemplar","etymology":"範例","cls":"ancient","grade":"A","bodyPlan":"bodyplan/test","innateAbilities":["ability/test"],"pools":[{"max":9}]}),
		record("frame/plain", {"name":"素機"})])
	var before: String = JSON.stringify(index.entries)
	var cases: Dictionary = {
		"base:ability/test":["成本","2","產出","15","射程與目標","上限","6","傷害包","21","future","4","未建立"],
		"base:monster/test":["族","beast","C","B","孤潮","物種 · 部位與層","裝甲","20","器官","10"],
		"base:person/test":["屬性","命中修正","55","資源池","9","成長","天賦樹","1.5"],
		"lore:faction/test":["類型","大勢力","規模","兩座港口","成立","總部","北港","領袖","船長","信條","守望","藍本古代機","潮母","護航","關係","航線爭議","遊戲資料"],
		"lore:character/captain":["生","歿","身分","座機"],
		"lore:place/port":["地區","大洲","天體","2108 現況"],
		"base:frame/named":["英文原名","Exemplar","意涵","範例","古代機","A","構型","部位與層","座位","9","固有能力","能力"]}
	for key: String in cases:
		var card := VBoxContainer.new()
		Cards.render(card, index, index.entries[key], func(_view: Dictionary) -> void: pass)
		var text: String = dump(card)
		for expected: String in cases[key]:
			check(text.contains(expected), key + " contains " + expected)
		card.free()
	var unknown := VBoxContainer.new()
	Cards.render(unknown, index, index.entries["base:future/test"], func(_view: Dictionary) -> void: pass)
	var toggle: Button
	for child: Node in unknown.get_children():
		if child is Button and child.text.begins_with("其他原始資料"):
			toggle = child
	check(toggle != null and not dump(unknown).contains("numeric"), "unknown-collapsed-before-activation")
	if toggle != null:
		toggle.pressed.emit()
	var raw: String = dump(unknown)
	for expected: String in ["numeric", "7", "0.5", "效果", "未建立", "否"]:
		check(raw.contains(expected), "unknown-keeps-value-and-ref-" + expected)
	unknown.free()
	var plain := VBoxContainer.new()
	Cards.render(plain, index, index.entries["base:frame/plain"], func(_view: Dictionary) -> void: pass)
	check(not dump(plain).contains("英文原名") and not dump(plain).contains("意涵"), "optional-name-fields-absent")
	plain.free()
	check(JSON.stringify(index.entries) == before, "all-card-renderers-no-mutation")
	print("RESULT wiki cards ", passed, " passed ", failed, " failed")
	quit(1 if failed else 0)
func dump(node: Node) -> String:
	var text: String = node.text if node is Label or node is Button else ""
	if node is RichTextLabel:
		text = node.get_parsed_text()
	for child: Node in node.get_children():
		text += "\n" + dump(child)
	return text
