extends RefCounted

const Canonical := preload("res://game/core/canonical_json.gd")


# 只供手動指定套件。String.chr 對孤立代理碼元會主動印出 Unicode 診斷。
static func run(t) -> bool:
	var high := String.chr(0xd800)
	var low := String.chr(0xdc00)
	var replacement := String.chr(0xfffd)
	t.eq(high, replacement, "Godot 將孤立高代理碼元換成 U+FFFD")
	t.eq(low, replacement, "Godot 將孤立低代理碼元換成 U+FFFD")
	t.eq(Canonical.canonical_json(high), Canonical.canonical_json(replacement), "canonical 收到的是替代字元")
	t.eq(Canonical.fnv1a64(low), Canonical.fnv1a64(replacement), "FNV 收到的是替代字元")
	print("LIMITATION Godot String.chr 將孤立 UTF-16 代理碼元換成 U+FFFD")
	return true
