extends RefCounted

const NumberText = preload("res://game/core/number_text.gd")


# 平台 JSON 保留既有 Result 介面。
static func correct(text: String, approximate: float) -> Dictionary:
	return NumberText.correct(text, approximate)
