extends RefCounted

const EventLog := preload("res://game/core/eventlog.gd")
const Events := preload("res://game/core/events.gd")
const Result := preload("res://game/core/result.gd")
const Rng := preload("res://game/core/rng.gd")
const Undefined := preload("res://game/core/undefined.gd")
const VECTORS := "res://tests/godot/core/canonical/vectors.json"


static func run(t) -> bool:
	t.ok(_check_events(t), "事件日誌案例執行完整")
	t.ok(_check_canonical(t), "canonical 案例執行完整")
	t.ok(_check_oracle(t), "TypeScript 向量案例執行完整")
	return true


static func _check_events(t) -> bool:
	var log := EventLog.create_log()
	t.eq(log, {"events": []}, "獨立空日誌")
	var first := EventLog.append_event(log, {"round": 1, "type": "RoundStart"})
	var second := EventLog.append_event(log, {"round": 1, "type": "Hit", "turn": "unit-a"})
	t.eq(first, Result.success({"seq": 0, "round": 1, "type": "RoundStart", "payload": {}}), "首次事件形狀")
	t.ok(not first["value"].has("turn"), "省略 turn 欄位")
	t.eq(second["value"]["seq"], 1, "連續序號")
	t.eq(second["value"]["turn"], "unit-a", "保留 turn")
	t.ok(is_same(log["events"][1], second["value"]), "追加後回傳同一事件")
	t.eq(EventLog.create_log()["events"], [], "第二份日誌獨立")

	var payload := {"id": "unit-a", "roll": 3, "hit": true, "target": null, "parts": ["arm", 2]}
	var event: Dictionary = EventLog.append_event(log, {"round": 1, "type": "Hit", "payload": payload})["value"]
	t.eq(event["payload"], payload, "合法 payload 欄位")
	t.ok(not is_same(event["payload"], payload), "複製 payload 物件")
	t.ok(not is_same(event["payload"]["parts"], payload["parts"]), "複製 payload 陣列")
	payload["roll"] = 99
	payload["parts"].append("leg")
	t.eq(event["payload"]["roll"], 3, "回寫原 payload 不污染事件")
	t.eq(event["payload"]["parts"], ["arm", 2], "回寫原陣列不污染事件")
	var special := EventLog.append_event(log, {"round": 1, "type": "Hit", "payload": {"__proto__": "id"}})
	t.eq(special["value"]["payload"]["__proto__"], "id", "特殊鍵是自有欄位")

	var filtered := EventLog.create_log()
	filtered["seqOffset"] = 10
	var start: Dictionary = EventLog.append_event(filtered, {"round": 1, "type": "Hit"})["value"]
	EventLog.append_event(filtered, {"round": 1, "type": "Miss"})
	var last: Dictionary = EventLog.append_event(filtered, {"round": 2, "type": "Hit"})["value"]
	t.eq(start["seq"], 10, "預測副本從 offset 起算")
	t.eq(last["seq"], 12, "預測副本繼續序號")
	t.eq(EventLog.events_of_type(filtered, "Hit"), [start, last], "查詢保留事件順序")
	t.eq(EventLog.events_of_type(filtered, "Moved"), [], "未命中查詢")
	t.eq(EventLog.type_sequence(filtered), ["Hit", "Miss", "Hit"], "型別序列保持順序")
	var encoded: Dictionary = EventLog.canonical_json(filtered["events"])
	t.eq(EventLog.hash_log(filtered), Result.success(EventLog.fnv1a64(encoded["value"])), "只雜湊 events")
	var custom := EventLog.append_event(filtered, {"round": 1, "type": "HookEvent", "turn": Undefined.value()})
	t.eq(custom["value"]["type"], "HookEvent", "事件型別開放")
	t.ok(not custom["value"].has("turn"), "明示 undefined turn 仍省略")
	t.eq(EventLog.append_event(filtered, {"round": 1, "type": "Hit", "payload": Undefined.value()})["value"]["payload"], {}, "未定義 payload 用空物件")

	var errors: Array = []
	var rejected := EventLog.create_log()
	for value: Variant in [{"nested": 1}, [true], [null], [[1]], [INF], INF, NAN, Undefined.value()]:
		var result := EventLog.append_event(rejected, {"round": 1, "type": "Hit", "payload": {"value": value}}, errors)
		t.eq(result.get("ok"), false, "拒絕非法 payload 值")
		t.eq(result.get("error"), errors[-1], "錯誤與收集陣列一致")
	for value: Variant in [null, [], true, "x", 1]:
		var result := EventLog.append_event(rejected, {"round": 1, "type": "Hit", "payload": value})
		t.eq(result, {"ok": false, "error": "payload 必須是物件"}, "拒絕非物件 payload")
	t.eq(errors.size(), 8, "每次拒絕只記一則錯誤")
	t.eq(rejected["events"], [], "拒絕後事件未追加")
	t.eq(EventLog.append_event({}, {"round": 1, "type": "Hit"}).get("ok"), false, "無 events 的日誌回報追加失敗")
	return true


static func _check_canonical(t) -> bool:
	var a := {"z": [{"b": 2, "a": 1}], "a": {"y": true, "x": null}, "omitted": Undefined.value()}
	var b := {"a": {"x": null, "y": true}, "z": [{"a": 1, "b": 2}]}
	t.eq(EventLog.canonical_json(a), EventLog.canonical_json(b), "遞迴鍵序無關")
	t.eq(EventLog.canonical_json(a), Result.success('{"a":{"x":null,"y":true},"z":[{"a":1,"b":2}]}'), "省略 undefined 欄位")
	t.eq(EventLog.canonical_json({"2": 2, "10": 10, "😀": 1, "\ue000": 2}), Result.success('{"10":10,"2":2,"😀":1,"\ue000":2}'), "數字形狀鍵與 UTF-16 排序")
	t.eq(EventLog.canonical_json({"text": 'a\n"b', "zero": -0.0}), Result.success('{"text":"a\\n\\"b","zero":0}'), "控制字元與負零")
	var shared := {"a": 1}
	t.eq(EventLog.canonical_json([shared, shared]), Result.success('[{"a":1},{"a":1}]'), "合法共享子物件")
	var sparse: Array = [Undefined.value(), Undefined.value(), null]
	t.eq(EventLog.canonical_json(sparse), Result.success("[null,null,null]"), "陣列以 sentinel 表未定義值及空洞")
	for value: Variant in [NAN, INF, -INF, {"value": INF}, [NAN]]:
		t.eq(EventLog.canonical_json(value), {"ok": false, "error": "JSON 不接受非有限數字"}, "拒絕非有限數字")
	var cycle := {}
	cycle["self"] = cycle
	t.eq(EventLog.canonical_json(cycle), {"ok": false, "error": "JSON 不接受循環引用"}, "拒絕物件循環")
	cycle.clear()
	var array_cycle: Array = []
	array_cycle.append({"again": array_cycle})
	t.eq(EventLog.hash_log({"events": array_cycle}), {"ok": false, "error": "JSON 不接受循環引用"}, "日誌 hash 傳遞循環錯誤")
	array_cycle.clear()
	t.eq(EventLog.canonical_json(Undefined.value()), {"ok": false, "error": "不支援的 JSON 值"}, "拒絕根 undefined")
	t.eq(EventLog.canonical_json(Vector2(1, 2)).get("ok"), false, "拒絕其他 Variant")
	t.eq(EventLog.canonical_json({1: "number key"}).get("ok"), false, "拒絕非字串鍵")
	t.eq(EventLog.fnv1a64(""), "cbf29ce484222325", "FNV 空字串向量")
	t.eq(EventLog.fnv1a64("a"), "af63dc4c8601ec8c", "FNV a 向量")
	t.eq(EventLog.fnv1a64("é"), "0ac21707b7181e01", "FNV é 使用 UTF-8")
	return true


static func _check_oracle(t) -> bool:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(VECTORS))
	if not parsed is Dictionary:
		t.ok(false, "無法讀取 canonical oracle")
		return false
	t.ok(parsed["numbers"].size() > 500, "oracle 涵蓋數值邊界及固定種子的位元樣本")
	for sample: Array in parsed["numbers"]:
		var hex: String = sample[0]
		var label := "binary64 %s" % hex
		var value := hex.hex_decode().decode_double(0)
		var actual := EventLog.canonical_json(value)
		t.eq(actual, Result.success(sample[1]), "%s canonical" % label)
		if Result.is_ok(actual):
			t.eq(EventLog.fnv1a64(actual["value"]), sample[2], "%s FNV" % label)
	for sample: Array in parsed["documents"]:
		var actual := EventLog.canonical_json(sample[0])
		t.eq(actual, Result.success(sample[1]), "文件 canonical")
		if Result.is_ok(actual):
			t.eq(EventLog.fnv1a64(actual["value"]), sample[2], "文件 FNV")
	for sample: Array in parsed["hashes"]:
		t.eq(EventLog.fnv1a64(sample[0]), sample[1], "字串 FNV")
	t.eq(Events.EVENT_TYPES, parsed["eventTypes"], "內建事件名與順序")
	var offset_log := EventLog.create_log()
	EventLog.append_event(offset_log, {"round": 1, "type": "Hit"})
	EventLog.append_event(offset_log, {"round": 1, "type": "Miss"})
	offset_log["seqOffset"] = 9007199254740991
	var last := EventLog.append_event(offset_log, {"round": 2, "type": "Hit"})
	var offset: Dictionary = parsed["offset"]
	t.eq(int(last["value"]["seq"]), int(offset["seq"]), "seqOffset 加法遵循 binary64 捨入")
	t.eq(EventLog.canonical_json(offset_log["events"]), Result.success(offset["canonical"]), "大 seq 事件 canonical")
	t.eq(EventLog.hash_log(offset_log), Result.success(offset["hash"]), "大 seq 事件 FNV")
	var hashes: Array = []
	for sample: Array in parsed["seededLogs"]:
		var log := _seeded_log(int(sample[0]))
		var actual := EventLog.hash_log(log)
		t.eq(EventLog.canonical_json(log["events"]), Result.success(sample[2]), "seeded log canonical")
		t.eq(actual, Result.success(sample[1]), "seeded log FNV")
		t.eq(actual, EventLog.hash_log(_seeded_log(int(sample[0]))), "同 seed 重跑二十次 Hit")
		hashes.append(actual)
	t.ok(hashes[0] != hashes[1], "seed 7 與 seed 8 的結果不同")
	return true


@warning_ignore("integer_division")
static func _seeded_log(seed: int) -> Dictionary:
	var rng: Dictionary = Rng.create_rng(seed)["value"]
	var log := EventLog.create_log()
	for i: int in 20:
		EventLog.append_event(log, {"round": 1 + i / 5, "type": "Hit", "payload": {"roll": Rng.d100(rng)}})
	return log
