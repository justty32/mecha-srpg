extends RefCounted

# undefined 與 null 分開，以便保留 JS 物件及陣列的省略語義。
class UndefinedValue extends RefCounted:
	pass

static var _value := UndefinedValue.new()


static func value() -> RefCounted:
	return _value


static func is_undefined(input: Variant) -> bool:
	return input is UndefinedValue
