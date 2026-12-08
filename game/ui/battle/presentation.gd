extends RefCounted

const Text = preload("res://game/ui/battle/text.gd")
var log: Array = []
var fx := {"epoch": 0, "items": []}
var cursor: int = 0
var next_id: int = 1

func clear_fx() -> void:
	fx = {"epoch": fx.epoch + 1, "items": []}

func collect(session: Variant, silent_ends: bool = false) -> void:
	var s: Dictionary = session.state
	var pending: Array = s.log.events.slice(cursor)
	if pending.is_empty(): return
	var positions: Dictionary = {}
	for id: String in s.units:
		positions[id] = s.units[id].pos.duplicate()
	var reverse_events: Array = pending.duplicate()
	reverse_events.reverse()
	for event: Dictionary in reverse_events:
		if event.type == "Moved" and event.payload.get("from") is Array:
			positions[event.payload.unit] = {"x": event.payload.from[0], "y": event.payload.from[1]}
	var by_seq: Dictionary = {}
	for batch: Dictionary in session.batches:
		if batch.events.is_empty() or batch.events[-1].seq < pending[0].seq: continue
		for event: Dictionary in batch.events:
			by_seq[event.seq] = batch
	var paths: Dictionary = {}
	for event: Dictionary in pending:
		var p: Dictionary = event.payload
		var id: String = str(p.get("unit", ""))
		if event.type == "Moved" and p.get("to") is Array:
			positions[id] = {"x": p.to[0], "y": p.to[1]}
		var visible: Array = by_seq.get(event.seq, {}).get("visible", s.knowledge.get(session.player_slot, {}).get("visible", []))
		var ids: Array = [p.get("unit"), p.get("target"), p.get("owner"), p.get("person")].filter(func(v: Variant) -> bool: return v is String)
		if not ids.is_empty() and not ids.any(func(u: String) -> bool: return u in visible or s.units.get(u, {}).get("owner") == session.player_slot or s.units.get(s.persons.get(u, {}).get("seat", {}).get("mech", ""), {}).get("owner") == session.player_slot):
			continue
		var effect: Variant = session.db.get_def("effect", str(p.get("effect", ""))) if event.type == "EffectApplied" else null
		if effect != null and effect.get("ui", {}).get("hidden", false):
			continue
		var at: Variant = positions.get(str(p.get("target", p.get("unit", p.get("owner", "")))))
		var text: String = Text.event_text(session.db, s, event, session.player_slot)
		var animate: bool = by_seq.has(event.seq) and not (silent_ends and by_seq[event.seq].command.kind == "end")
		if event.type == "Moved" and p.get("from") is Array:
			var key: String = "%s:%s" % [id, str(by_seq.get(event.seq, {}).get("command", {}))]
			if not paths.has(key):
				var item := {"id": next_id, "kind": "path", "cells": [{"x": p.from[0], "y": p.from[1]}], "group": 0}
				next_id += 1
				var line := {"seq": event.seq, "round": event.round, "text": text, "kind": "move", "at": at}
				paths[key] = {"item": item, "line": line}
				log.append(line)
				if animate: fx.items.append(item)
			paths[key].item.cells.append(at)
			var from: Dictionary = paths[key].item.cells[0]
			paths[key].line.text = "%s 移動（%s，%s）→（%s，%s）" % [Text.unit_name(session.db, s, id, s.units[id].owner == session.player_slot), from.x, from.y, at.x, at.y]
			paths[key].line.at = at
		elif not text.is_empty():
			log.append({"seq": event.seq, "round": event.round, "text": text, "kind": event.type, "at": at})
		if animate and event.type in ["Hit", "Miss"] and positions.has(id) and at != null:
			add_fx({"kind": "attack", "from": positions[id], "to": at, "hit": event.type == "Hit", "group": 1})
		if animate and at != null and event.type in ["LayerDamaged", "Miss", "PartBroken", "EffectApplied"]:
			add_fx({"kind": "float", "at": at, "text": "−%s" % p.get("amount", 0) if event.type == "LayerDamaged" else ("未命中" if event.type == "Miss" else text), "tone": "damage", "group": 2})
	cursor = s.log.events.size()
	log = log.slice(-200)
	fx.items = fx.items.slice(-64)

func add_fx(item: Dictionary) -> void:
	item["id"] = next_id
	next_id += 1
	fx.items.append(item)
