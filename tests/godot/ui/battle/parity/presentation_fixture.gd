extends RefCounted

# Direct field port of src/ui-adapter/dom/fixtures.ts. The adapter below only
# supplies native required fields absent from the source presentation fixture.
static func unit() -> Dictionary:
	return {"id": "test:unit", "name": "蒼鷹一號", "frameName": "斥候機", "owner": "player", "side": "self", "pos": {"x": 12, "y": 18}, "controlMode": "pilot", "status": "active", "stale": false, "seenRound": null,
		"persons": [{"id": "test:pilot", "name": "林霧", "seat": "pilot", "role": "主駕", "morale": "穩定"}],
		"parts": [{"id": "body", "name": "軀幹", "broken": false, "layers": [{"type": "armor", "hp": 30, "max": 60, "broken": false, "structural": false}, {"type": "core", "hp": null, "max": 40, "broken": false, "structural": true}]}],
		"pools": [{"id": "energy", "name": "能源", "cur": 8, "max": 10}],
		"effects": [{"id": "test:guard", "name": "防禦", "stacks": 2, "remaining": 1}]}

static func snapshot(x: int = 12, y: int = 18, w: int = 30, h: int = 20) -> Dictionary:
	var selected: Dictionary = unit()
	selected.pos = {"x": x, "y": y}
	var cells: Array = []
	for index: int in range(w * h):
		var cell := {"x": x + index % w, "y": y + floori(float(index) / w), "terrain": {"id": "test:plain", "name": "平原", "glyph": "·", "color": "#334455"}}
		if index == 0:
			cell["unit"] = {"id": selected.id, "label": "蒼鷹", "name": selected.name, "owner": selected.owner, "side": selected.side, "active": true, "hpRatio": 0.5, "status": "active"}
			cell["selected"] = true
			cell["cursor"] = true
		cells.append(cell)
	return {"title": "地月前線", "round": 2, "maxRounds": 30, "activeUnit": selected.id, "playerTurn": true, "outcome": null, "map": {"width": 160, "height": 160}, "viewport": {"x": x, "y": y, "w": w, "h": h}, "cells": cells,
		"dirty": "all", "cursor": {"x": x, "y": y}, "mode": {"kind": "idle"}, "selected": selected,
		"inspect": {"x": x, "y": y, "terrainName": "平原", "terrainNote": "開闊地帶", "unit": selected},
		"commands": [{"id": "move", "label": "移動", "group": "move", "key": "M", "tooltip": "選擇目的地\n快捷鍵：M", "enabled": true, "active": true, "action": {"type": "beginMove"}},
			{"id": "ability:test:beam", "label": "光束", "group": "ability", "key": "1", "tooltip": "消耗能源 12\n快捷鍵：1", "reason": "能源不足", "enabled": false, "action": {"type": "beginAbility", "ability": "test:beam"}},
			{"id": "end", "label": "結束回合", "group": "turn", "key": "E", "tooltip": "結束行動\n快捷鍵：E", "enabled": true, "action": {"type": "endTurn"}}],
		"log": [{"seq": 1, "round": 1, "kind": "turn", "text": "第一輪開始"}, {"seq": 2, "round": 2, "kind": "damage", "text": "蒼鷹受到傷害"}],
		"message": null, "keyHints": [{"action": "endTurn", "label": "結束回合", "keys": ["e"]}], "showHelp": false, "quickMenu": null, "confirm": null, "busy": null, "fx": {"epoch": 0, "items": []}}

static func native_fields(source: Dictionary) -> Dictionary:
	var result: Dictionary = source.duplicate(true)
	result["partsUnit"] = result.selected
	result["operator"] = result.selected
	result["mission"] = {"objectives": [], "retreat": "", "timeout": ""}
	result["error"] = ""
	if result.message == null: result.message = ""
	if not result.inspect.has("objects"): result.inspect["objects"] = []
	for command: Dictionary in result.commands:
		if not command.has("reason"): command["reason"] = ""
	for line: Dictionary in result.log:
		if not line.has("at"): line["at"] = null
	if result.mode.kind == "part":
		for option: Dictionary in result.mode.options:
			for field: String in ["reason", "defenseNote"]:
				if not option.has(field): option[field] = ""
			if not option.has("hitNotes"): option["hitNotes"] = []
	return result
