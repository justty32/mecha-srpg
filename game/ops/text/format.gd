extends RefCounted
const Result=preload("res://game/core/result.gd")
const JsJson=preload("res://game/core/js_json.gd")
const JsNumber=preload("res://game/core/js_number.gd")
const Undefined=preload("res://game/core/undefined.gd")

static func _defined(cmd: Dictionary,key: String) -> bool:
	return cmd.has(key) and not Undefined.is_undefined(cmd[key])

static func number_string(value: Variant) -> String:
	var number: float=float(value)
	if is_nan(number): return "NaN"
	if is_inf(number): return "-Infinity" if number<0 else "Infinity"
	return JsNumber.format_number(number)

static func _waypoint(value: Variant) -> Dictionary:
	return JsJson.stringify(value if value is String else "@"+value.actor if value.has("actor") else number_string(value.x)+","+number_string(value.y))

static func _list(values: Array) -> Dictionary:
	var quoted: PackedStringArray=[]
	for value: Variant in values:
		var encoded: Dictionary=JsJson.stringify(value)
		if not Result.is_ok(encoded): return encoded
		quoted.append(encoded.value)
	return Result.success(" ".join(quoted))

static func format_command(cmd: Dictionary, _state: Dictionary = {}, _world: Variant = null) -> Dictionary:
	var encoded: Dictionary={}
	for key: String in cmd:
		if Undefined.is_undefined(cmd[key]): continue
		var value: Dictionary=JsJson.stringify(cmd[key])
		if not Result.is_ok(value): return value
		encoded[key]=value.value
	for key in ["buy","sell","party"]:
		if _defined(cmd,key):
			var value:=_list(cmd[key])
			if not Result.is_ok(value): return value
			encoded[key]=value.value
	if _defined(cmd,"seat") and cmd.get("seat"):
		for key in ["mech","seat"]:
			var value: Dictionary=JsJson.stringify(cmd.seat[key])
			if not Result.is_ok(value): return value
			encoded["seat."+key]=value.value
	var args := ""
	match cmd.v:
		"look": args = encoded["target"] if _defined(cmd,"target") else ""
		"talk": args = encoded["who"] + (" " + encoded["topic"] if _defined(cmd,"topic") else "")
		"go": args = encoded["room"]
		"sail":
			var target:=_waypoint(cmd.to)
			if not Result.is_ok(target): return target
			args = target.value
			if _defined(cmd,"via"):
				var via: PackedStringArray = []
				for point: Variant in cmd.via:
					var waypoint:=_waypoint(point)
					if not Result.is_ok(waypoint): return waypoint
					via.append(waypoint.value)
				args += " via " + " ".join(via)
		"wait": args = number_string(cmd.days)
		"board": args = encoded["contract"] if _defined(cmd,"contract") else ""
		"accept": args = encoded["contract"] + (" " + cmd.ask if _defined(cmd,"ask") else "")
		"drop": args = encoded["contract"]
		"sortie": args = encoded["sortie"]
		"assign": args = encoded["person"] + (" " + encoded["seat.mech"] + " " + encoded["seat.seat"] if _defined(cmd,"seat") and cmd.get("seat") else "") + (" role " + encoded["role"] if _defined(cmd,"role") else "")
		"queue": args = encoded["job"]
		"reorder": args = encoded["job"] + " " + number_string(cmd.priority)
		"devour": args = encoded["beast"] + " " + number_string(cmd.amount)
		"accompany": args = encoded["soul"] + " " + encoded["by"] + (" " + encoded["node"] if _defined(cmd,"node") else "")
		"trade": args = encoded["market"] + (" buy " + encoded["buy"] if _defined(cmd,"buy") else "") + (" sell " + encoded["sell"] if _defined(cmd,"sell") else "")
		"hire": args = encoded["candidate"]
		"fire": args = encoded["person"]
		"explore": args = encoded["ruin"] + " " + encoded["party"]
		"wake": args = encoded["shell"] + " " + encoded["by"]
		"choose": args = number_string(cmd.choice)
		"pay": args = encoded["account"] + " " + number_string(cmd.amount)
		"borrow": args = number_string(cmd.amount)
		"load": args = number_string(cmd.slot)
		"help": args = encoded["v2"] if _defined(cmd,"v2") else ""
	return Result.success(cmd.v + (" " + args if not args.is_empty() else ""))
