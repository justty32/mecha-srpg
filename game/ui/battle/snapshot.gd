extends RefCounted

const Mission = preload("res://game/ui/battle/mission.gd")

static func build(c: Variant) -> Dictionary:
	var session: Variant = c.session
	var s: Dictionary = session.state
	var actor: Variant = session.actor()
	var v: Rect2i = c.map_view.viewport
	c.units.capture_visible()
	var reachable: Dictionary = c.reachable() if c.mode.kind == "move" or (c.mode.kind == "idle" and c.selected == actor) else {}
	var path: Variant = c.checked(session.query.path_to(s, actor, c.cursor)) if actor != null and not reachable.is_empty() else null
	var ability: Variant = c.mode.get("ability") if c.mode.kind == "target" else null
	var span: Variant = c.checked(session.query.ability_range(s, actor, ability)) if ability != null and actor != null else null
	var cells: Array = []
	var dirty: Array = []
	var fingerprints: Dictionary = {}
	for y: int in range(v.position.y, v.end.y):
		for x: int in range(v.position.x, v.end.x):
			var cell: Dictionary = c.map_view.cell(x, y)
			var key: String = "%s,%s" % [x, y]
			cell["cursor"] = c.cursor.x == x and c.cursor.y == y
			cell["selected"] = cell.get("unit", {}).get("id") == c.selected and c.selected != null
			if reachable.has(key): cell["highlight"] = "reach"
			if path != null and path.any(func(at: Dictionary) -> bool: return at.x == x and at.y == y): cell["highlight"] = "path"
			if span != null and session.human():
				var distance: Variant = c.checked(session.query.distance(s.units[actor].pos, cell))
				if distance != null and distance >= span.min and distance <= span.max:
					cell["highlight"] = "range"
					if c.checked(session.query.check_ability(s, actor, ability, c.targeting.target_at(ability, cell))) == null and c.error.is_empty(): cell.highlight = "target"
			var fingerprint: String = str(cell)
			fingerprints[key] = fingerprint
			if c._last_cells.get(key) != fingerprint: dirty.append(key)
			cells.append(cell)
	c.presentation.collect(session)
	var inspected: Dictionary = c.map_view.cell(c.cursor.x, c.cursor.y)
	var inspect := {"x": c.cursor.x, "y": c.cursor.y, "terrainName": inspected.terrain.name, "terrainNote": "高度 %s／掩護 %s%s" % [inspected.terrain.height, inspected.terrain.cover, "／阻擋視線" if inspected.terrain.blocksLos else ""], "objects": inspected.objects}
	if inspected.has("feature"): inspect["feature"] = inspected.feature
	if inspected.has("exit"):
		inspect["exitNote"] = "明列出口：" + ("可使用「撤離」" if inspected.exit.retreatAllowed else "本場禁止撤離或本陣營無可用撤離格") if inspected.exit.kind == "explicit" else "邊界撤離點：須使用「撤離」，僅抵達邊界不算完成"
	if inspected.has("unit"): inspect["unit"] = c.units.unit(inspected.unit.id)
	var options: Array = c.commands_view.build()
	var outcome: Variant = c.checked(session.outcome())
	if outcome != null:
		outcome = outcome.duplicate()
		outcome["text"] = "戰鬥結束：" + ("平局" if outcome.winner == null else ("我方勝利" if outcome.winner == session.player_slot else "我方戰敗"))
	var selected: Variant = c.units.unit(c.selected) if c.selected != null else null
	var parts_unit: Variant = c.units.unit(c.mode.target) if c.mode.kind == "part" else inspect.get("unit", selected)
	var menu: Variant = null
	if session.human() and c.mode.kind == "idle" and actor != null and c.played.has(c.turn_key()):
		menu = {"at": s.units[actor].pos.duplicate(), "options": options.filter(func(o: Dictionary) -> bool: return o.id == "standby" or o.id == "move" or o.id.begins_with("ability:"))}
	if not c.units.error.is_empty(): c.error = c.units.error
	var result := {"title": c.title, "round": s.round, "maxRounds": s.get("rt", {}).get("maxRounds"), "map": {"width": s.map.width, "height": s.map.height}, "viewport": {"x": v.position.x, "y": v.position.y, "w": v.size.x, "h": v.size.y}, "cells": cells, "dirty": "all" if v != c._last_viewport else dirty, "cursor": c.cursor.duplicate(), "mode": c.mode.duplicate(true), "selected": selected, "operator": c.units.unit(actor) if actor != null else null, "partsUnit": parts_unit, "inspect": inspect, "commands": options, "mission": Mission.build(session), "outcome": outcome, "activeUnit": actor, "playerTurn": session.human(), "message": c.message, "error": c.error, "confirm": c.confirmation, "quickMenu": menu, "busy": {"actor": actor, "name": c.units.unit(actor).get("name", "")} if c.busy() else null, "log": c.presentation.log.duplicate(true), "fx": c.presentation.fx.duplicate(true), "showHelp": c.show_help}
	c._last_cells = fingerprints
	c._last_viewport = v
	return result
