extends RefCounted

const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")
const REF_ROOTS := ["self", "target", "part", "layer", "battle", "rng"]
const COMPARISONS := ["<", "<=", "==", ">=", ">"]


static func eval_num(expr: Variant, ctx: Dictionary, errors: Array = []) -> Dictionary:
	if _is_number(expr):
		return _finite(expr, errors)
	if not expr is Dictionary:
		return Result.failure("必須是數字或 NumExpr 物件", errors)
	if expr.has("ref"):
		if not expr.ref is String:
			return Result.failure("ref 必須是字串", errors)
		for key: String in ["mul", "add", "min", "max"]:
			var operand: Variant = expr.get(key)
			if not _is_nullish(operand) and not _is_number(operand):
				return Result.failure(key + " 必須是數字", errors)
		var callback: Variant = ctx.get("ref")
		if not callback is Callable or not callback.is_valid():
			return Result.failure("ref 條件需要 ref", errors)
		var resolved: Variant = callback.call(expr.ref)
		if resolved is Dictionary and resolved.has("ok"):
			if not Result.is_ok(resolved):
				return Result.failure(str(resolved.get("error", "ref 未回傳有效的 Result")), errors)
			resolved = resolved.value
		if not _is_number(resolved):
			return Result.failure("NumExpr 結果必須是有限數字", errors)
		var multiplier: Variant = expr.get("mul")
		var addition: Variant = expr.get("add")
		var value := float(resolved) * (1.0 if _is_nullish(multiplier) else float(multiplier))
		value += 0.0 if _is_nullish(addition) else float(addition)
		if _defined(expr, "min"):
			value = _clamp_limit(value, 0.0 if expr.min == null else float(expr.min), true)
		if _defined(expr, "max"):
			value = _clamp_limit(value, 0.0 if expr.max == null else float(expr.max), false)
		return _finite(value, errors)
	if expr.has("sum"):
		return _fold(expr.sum, true, ctx, errors)
	if expr.has("product"):
		return _fold(expr.product, false, ctx, errors)
	if not expr.get("pick") is Dictionary:
		return Result.failure("pick 必須是物件", errors)
	var pick: Dictionary = expr.pick
	var condition := eval_cond(pick.get("if"), ctx, errors)
	if not Result.is_ok(condition):
		return condition
	return eval_num(pick.get("then" if condition.value else "else"), ctx, errors)


static func eval_cond(cond: Variant, ctx: Dictionary, errors: Array = []) -> Dictionary:
	if not cond is Dictionary:
		return Result.failure("必須是 Cond 物件", errors)
	if _defined(cond, "tag"):
		if not cond.tag is String:
			return Result.failure("tag 必須是字串", errors)
		var has_tag: Variant = ctx.get("hasTag")
		if not has_tag is Callable or not has_tag.is_valid():
			return Result.failure("tag 條件需要 hasTag", errors)
		if not has_tag.call(cond.tag):
			return Result.success(false)
	if _defined(cond, "not"):
		var result := eval_cond(cond["not"], ctx, errors)
		if not Result.is_ok(result):
			return result
		if result.value:
			return Result.success(false)
	for key: String in ["all", "any"]:
		if not _defined(cond, key):
			continue
		if not cond[key] is Array:
			return Result.failure(key + " 必須是陣列", errors)
		var every := key == "all"
		var group := every
		for item: Variant in cond[key]:
			var child := eval_cond(item, ctx, errors)
			if not Result.is_ok(child):
				return child
			if child.value != every:
				group = not every
				break
		if not group:
			return Result.success(false)
	if _defined(cond, "cmp"):
		return _compare(cond.cmp, ctx, errors)
	return Result.success(true)


static func object_refs(roots: Dictionary) -> Callable:
	return func(path: String) -> Dictionary:
		var value: Variant = roots
		for key: String in path.split("."):
			if value is Dictionary and value.has(key):
				value = value[key]
			elif value is Array and key == "length":
				value = value.size()
			elif value is Array and _array_has_index(value, key):
				value = value[int(key)]
			else:
				return Result.failure("找不到數值路徑：" + path)
		if not _is_number(value) or not is_finite(float(value)):
			return Result.failure("路徑必須指向有限數字：" + path)
		return Result.success(value)


static func collect_refs(value: Variant) -> Array[String]:
	var refs := {}
	_collect(value, refs)
	var paths: Array[String] = []
	paths.assign(refs.keys())
	paths.sort_custom(_utf16_less)
	return paths


static func check_num_expr(value: Variant, at: String = "$") -> Array[String]:
	var errors: Array[String] = []
	if _is_number(value):
		if not is_finite(float(value)):
			errors.append(at + ": 必須是有限數字")
		return errors
	if not value is Dictionary:
		errors.append(at + ": 必須是數字或 NumExpr 物件")
		return errors
	var shapes: Array[String] = []
	for key: String in ["ref", "sum", "product", "pick"]:
		if value.has(key):
			shapes.append(key)
	if shapes.size() != 1:
		errors.append(at + ": 必須恰好有一個形狀鍵 ref／sum／product／pick")
	var allowed: Array = shapes.duplicate()
	if shapes.has("ref"):
		allowed.append_array(["mul", "add", "min", "max"])
	errors.append_array(_unknown_keys(value, allowed, at))
	for shape: String in shapes:
		match shape:
			"ref":
				if not value.ref is String or not REF_ROOTS.has(value.ref.get_slice(".", 0)):
					errors.append(at + ".ref: 必須是字串且根屬於 REF_ROOTS")
				for key: String in ["mul", "add", "min", "max"]:
					if value.has(key) and (not _is_number(value[key]) or not is_finite(float(value[key]))):
						errors.append(at + "." + key + ": 必須是有限數字")
			"sum", "product":
				var items: Variant = value[shape]
				if not items is Array:
					errors.append(at + "." + shape + ": 必須是陣列")
				else:
					for index: int in range(items.size()):
						errors.append_array(check_num_expr(items[index], "%s.%s[%d]" % [at, shape, index]))
			"pick":
				var pick: Variant = value.pick
				if not pick is Dictionary:
					errors.append(at + ".pick: 必須是物件")
				else:
					errors.append_array(_unknown_keys(pick, ["if", "then", "else"], at + ".pick"))
					errors.append_array(check_cond(pick.get("if"), at + ".pick.if"))
					errors.append_array(check_num_expr(pick.get("then"), at + ".pick.then"))
					errors.append_array(check_num_expr(pick.get("else"), at + ".pick.else"))
	return errors


static func check_cond(value: Variant, at: String = "$") -> Array[String]:
	var errors: Array[String] = []
	if not value is Dictionary:
		errors.append(at + ": 必須是 Cond 物件")
		return errors
	errors.append_array(_unknown_keys(value, ["tag", "not", "all", "any", "cmp"], at))
	if value.has("tag") and not value.tag is String:
		errors.append(at + ".tag: 必須是字串")
	if value.has("not"):
		errors.append_array(check_cond(value["not"], at + ".not"))
	for key: String in ["all", "any"]:
		if not value.has(key):
			continue
		var items: Variant = value[key]
		if not items is Array:
			errors.append(at + "." + key + ": 必須是陣列")
		else:
			for index: int in range(items.size()):
				errors.append_array(check_cond(items[index], "%s.%s[%d]" % [at, key, index]))
	if value.has("cmp"):
		var cmp: Variant = value.cmp
		if not cmp is Dictionary:
			errors.append(at + ".cmp: 必須是物件")
		else:
			errors.append_array(_unknown_keys(cmp, ["a", "op", "b"], at + ".cmp"))
			errors.append_array(check_num_expr(cmp.get("a"), at + ".cmp.a"))
			errors.append_array(check_num_expr(cmp.get("b"), at + ".cmp.b"))
			if not cmp.get("op") is String or not COMPARISONS.has(cmp.op):
				errors.append(at + ".cmp.op: 未知比較運算子")
	return errors


static func _fold(items: Variant, sum: bool, ctx: Dictionary, errors: Array) -> Dictionary:
	if not items is Array:
		return Result.failure("必須是陣列", errors)
	var value := 0.0 if sum else 1.0
	for item: Variant in items:
		var child := eval_num(item, ctx, errors)
		if not Result.is_ok(child):
			return child
		value = value + float(child.value) if sum else value * float(child.value)
	return _finite(value, errors)


static func _compare(cmp: Variant, ctx: Dictionary, errors: Array) -> Dictionary:
	if not cmp is Dictionary:
		return Result.failure("cmp 必須是物件", errors)
	var left := eval_num(cmp.get("a"), ctx, errors)
	if not Result.is_ok(left):
		return left
	var right := eval_num(cmp.get("b"), ctx, errors)
	if not Result.is_ok(right):
		return right
	var a := float(left.value)
	var b := float(right.value)
	match cmp.get("op"):
		"<": return Result.success(a < b)
		"<=": return Result.success(a <= b)
		"==": return Result.success(a == b)
		">=": return Result.success(a >= b)
		">": return Result.success(a > b)
	return Result.failure("未知比較運算子：" + str(cmp.get("op")), errors)


static func _finite(value: Variant, errors: Array) -> Dictionary:
	if not is_finite(float(value)):
		return Result.failure("NumExpr 結果必須是有限數字", errors)
	return Result.success(value)


static func _is_number(value: Variant) -> bool:
	return value is int or value is float


static func _is_nullish(value: Variant) -> bool:
	return value == null or Undefined.is_undefined(value)


static func _defined(value: Dictionary, key: String) -> bool:
	return value.has(key) and not Undefined.is_undefined(value[key])


static func _clamp_limit(value: float, limit: float, lower: bool) -> float:
	if is_nan(value) or is_nan(limit):
		return NAN
	if value == 0.0 and limit == 0.0:
		var bits := PackedFloat64Array([value, limit]).to_byte_array()
		var negative := (bits[7] & 0x80) != 0
		var negative_limit := (bits[15] & 0x80) != 0
		var negative_zero := negative and negative_limit if lower else negative or negative_limit
		return -absf(value) if negative_zero else 0.0
	return maxf(value, limit) if lower else minf(value, limit)


static func _array_has_index(array: Array, key: String) -> bool:
	return key.is_valid_int() and str(int(key)) == key and int(key) >= 0 and int(key) < array.size()


static func _collect(value: Variant, refs: Dictionary) -> void:
	if value is Array:
		for item: Variant in value:
			_collect(item, refs)
	elif value is Dictionary:
		var ref: Variant = value.get("ref")
		if ref is String:
			refs[ref] = true
		for child: Variant in value.values():
			_collect(child, refs)


static func _unknown_keys(value: Dictionary, allowed: Array, at: String) -> Array[String]:
	var errors: Array[String] = []
	for key: Variant in value:
		if not allowed.has(key):
			errors.append(at + "." + str(key) + ": 未知鍵")
	return errors


static func _utf16_less(a: String, b: String) -> bool:
	var left := a.to_utf16_buffer()
	var right := b.to_utf16_buffer()
	for i: int in range(0, mini(left.size(), right.size()), 2):
		var x := left.decode_u16(i)
		var y := right.decode_u16(i)
		if x != y:
			return x < y
	return left.size() < right.size()
