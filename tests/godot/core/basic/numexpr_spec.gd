extends RefCounted

const Expr = preload("res://game/core/numexpr.gd")
const Result = preload("res://game/core/result.gd")
const Undefined = preload("res://game/core/undefined.gd")


static func run(t: RefCounted, vectors: Dictionary) -> bool:
	var roots: Dictionary = vectors.get("roots", {"self": {"power": 5}, "target": {"armor": 3}, "battle": {"round": 2}})
	var ctx := {"ref": Expr.object_refs(roots), "hasTag": func(tag: String) -> bool: return tag == "pilot"}
	for row: Array in vectors.get("expressions", []):
		_result_eq(t, Expr.eval_num(row[0], ctx), row[1], "NumExpr Node oracle")
		t.eq(Expr.collect_refs(row[0]), row[2], "collectRefs Node oracle")
	for row: Array in vectors.get("conditions", []):
		_result_eq(t, Expr.eval_cond(row[0], ctx), row[1], "Cond Node oracle")
	for row: Array in vectors.get("badExpressions", []):
		t.eq(Expr.check_num_expr(row[0]), row[1], "NumExpr diagnostics Node oracle")
	for row: Array in vectors.get("badConditions", []):
		t.eq(Expr.check_cond(row[0]), row[1], "Cond diagnostics Node oracle")
	_evaluation(t, ctx)
	_check(t)
	return true


static func _result_eq(t: RefCounted, actual: Dictionary, expected: Dictionary, label: String) -> void:
	t.eq(actual.get("ok"), expected.ok, label + " status")
	t.eq(actual.get("value" if expected.ok else "error"), expected.get("value" if expected.ok else "error"), label)


static func _evaluation(t: RefCounted, ctx: Dictionary) -> void:
	for value: Variant in [0, -0.0, -2, 3.5]:
		t.eq(Expr.eval_num(value, ctx).value, value, "numeric literal preserved")
	var negative_zero := PackedByteArray([0, 0, 0, 0, 0, 0, 0, 128]).decode_double(0)
	t.ok((PackedFloat64Array([Expr.eval_num(negative_zero, ctx).value]).to_byte_array()[7] & 128) != 0, "numeric negative zero preserved")
	var clamped := Expr.eval_num({"ref": "self.power", "max": negative_zero}, ctx)
	t.ok((PackedFloat64Array([clamped.value]).to_byte_array()[7] & 128) != 0, "minimum with negative zero retains the sign")
	for value: Variant in [NAN, INF, -INF, {"product": [1.7976931348623157e308, 2]}]:
		t.ok(not Result.is_ok(Expr.eval_num(value, ctx)), "nonfinite arithmetic rejected")
	t.eq(Expr.eval_num({"ref": "self.power"}, ctx).value, 5, "bare ref")
	t.eq(Expr.eval_num({"ref": "self.power", "mul": 2, "add": 3}, ctx).value, 13, "ref multiply before add")
	t.eq(Expr.eval_num({"ref": "self.power", "mul": 2, "add": 3, "min": 0, "max": 10}, ctx).value, 10, "ref upper bound")
	t.eq(Expr.eval_num({"ref": "self.power", "mul": 0, "add": 0, "min": 0, "max": 0}, ctx).value, 0, "ref zero operands retained")
	t.eq(Expr.eval_num({"ref": "self.power", "mul": Undefined.value()}, ctx).value, 5, "ref explicit undefined default")
	var raw_ref := {"ref": func(_path: String) -> float: return INF}
	t.eq(Expr.eval_num({"ref": "self.power", "max": 7}, raw_ref).value, 7.0, "custom ref clamps before finite result check")
	t.eq(Expr.eval_num({"sum": []}, ctx).value, 0, "empty sum")
	t.eq(Expr.eval_num({"product": [2, {"ref": "self.power"}, {"sum": [1, 2]}]}, ctx).value, 30, "nested product")

	for row: Array in [
		["<", 2, 3, true], ["<", 3, 3, false], ["<=", 3, 3, true], ["<=", 4, 3, false],
		["==", 3, 3, true], ["==", 2, 3, false], [">=", 3, 3, true], [">=", 2, 3, false],
		[">", 4, 3, true], [">", 3, 3, false],
	]:
		t.eq(Expr.eval_cond({"cmp": {"a": row[1], "op": row[0], "b": row[2]}}, ctx).value, row[3], "cmp " + row[0])
	t.eq(Expr.eval_cond({"cmp": {"a": {"ref": "self.power"}, "op": ">", "b": {"ref": "target.armor"}}}, ctx).value, true, "comparison resolves operands")
	t.ok(not Result.is_ok(Expr.eval_cond({"tag": "pilot"}, {"ref": ctx.ref})), "hasTag callback required")
	for invalid: Variant in [null, false, Callable()]:
		t.ok(not Result.is_ok(Expr.eval_cond({"tag": "pilot"}, {"hasTag": invalid})), "invalid hasTag callback rejected")
		t.ok(not Result.is_ok(Expr.eval_num({"ref": "self.power"}, {"ref": invalid})), "invalid ref callback rejected")
	for entry: Array in [
		[{}, true], [{"all": []}, true], [{"any": []}, false], [{"not": {}}, false],
		[{"not": {"any": []}}, true], [{"tag": "pilot"}, true], [{"tag": "enemy"}, false],
		[{"all": [{"tag": "pilot"}, {"not": {"tag": "enemy"}}]}, true],
		[{"all": [{"tag": "pilot"}, {"tag": "enemy"}]}, false],
		[{"any": [{"tag": "enemy"}, {"tag": "pilot"}]}, true],
		[{"tag": "pilot", "not": {"tag": "enemy"}, "all": [], "any": [{}], "cmp": {"a": 1, "op": ">", "b": 2}}, false],
	]:
		t.eq(Expr.eval_cond(entry[0], ctx).value, entry[1], "condition composition and empty groups")
	var errors: Array = []
	var failed := Expr.eval_num({"sum": [{"ref": "self.nope"}, 1]}, ctx, errors)
	t.eq(failed, {"ok": false, "error": "找不到數值路徑：self.nope"}, "child error propagated")
	t.eq(errors, [failed.error], "diagnostic captured once")

	var ref := Expr.object_refs({"self": {"value": 3, "text": "3", "bad": INF, "nested": null}})
	t.eq(ref.call("self.value").value, 3, "objectRefs nested own property")
	for path: String in ["missing.value", "self.nope", "self.text", "self.bad", "self.nested.x", "self.toString", "toString"]:
		var result: Dictionary = ref.call(path)
		t.ok(not result.ok and result.error.contains(path), "objectRefs rejects " + path)
	var sorted: Array = Expr.collect_refs({"any": [{"ref": "self.😀"}, {"ref": "self."}, {"ref": "self.😀"}]})
	t.eq(sorted, ["self.😀", "self."], "refs deduplicated and sorted as UTF-16")
	t.eq(Expr.collect_refs(3), [], "collectRefs ignores number")


static func _check(t: RefCounted) -> void:
	t.eq(Expr.REF_ROOTS, ["self", "target", "part", "layer", "battle", "rng"], "reference roots")
	for root: String in Expr.REF_ROOTS:
		t.eq(Expr.check_num_expr({"ref": root + ".value", "mul": 1, "add": 0, "min": 0, "max": 10}), [], "allowed ref root")
	t.eq(Expr.check_num_expr({"pick": {"if": {}, "then": {"sum": []}, "else": {"product": [2]}}}), [], "nested expression valid")
	t.eq(Expr.check_cond({}), [], "empty condition valid")
	t.eq(Expr.check_cond({"tag": "pilot", "not": {}, "all": [], "any": [{}], "cmp": {"a": 1, "op": "<=", "b": 2}}), [], "combined condition valid")
	var invalid := Expr.check_num_expr({"sum": [{"ref": "wrong.value", "typo": 1, "mul": INF}]}, "ability.cost")
	t.eq(invalid, [
		"ability.cost.sum[0].typo: 未知鍵", "ability.cost.sum[0].ref: 必須是字串且根屬於 REF_ROOTS",
		"ability.cost.sum[0].mul: 必須是有限數字",
	], "nested expression diagnostics in source order")
	t.eq(Expr.check_num_expr(INF, "ability.cost"), ["ability.cost: 必須是有限數字"], "nonfinite literal validation")
