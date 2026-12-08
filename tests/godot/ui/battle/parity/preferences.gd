extends RefCounted

const Store = preload("res://game/ui/shared/preferences.gd")
const Memory = preload("res://tests/godot/ui/battle/parity/memory.gd")
const Shortcuts = preload("res://game/ui/battle/shortcuts.gd")
const Storage = preload("res://game/ui/shared/storage.gd")

static func run(t: Variant, _db: Variant) -> void:
	t.begin("preferences/limits-and-order")
	var store := Store.new("battle")
	for index: int in range(9): store.record("ability:test/%s" % index)
	store.record("ability:test/5")
	t.eq(store.snapshot().recent, [5, 8, 7, 6, 4, 3].map(func(i: int) -> String: return "ability:test/%s" % i), "recent six distinct move-to-front")
	for index: int in range(8): t.eq(store.toggle_pin("ability:test/%s" % index), "added", "favorite slots accept first eight")
	t.eq(store.toggle_pin("move"), "full", "full favorites never replace")
	t.eq(store.snapshot().favorites.size(), 8, "favorite cap eight")
	var recent: Array = store.snapshot().recent
	t.eq(store.toggle_pin("ability:test/0"), "removed", "unpin existing")
	t.eq(store.snapshot().recent, recent, "pin state does not alter recent")
	t.end()
	t.begin("preferences/scope-persistence")
	var disk := Memory.new()
	var battle := Store.new("battle", disk.read, disk.write)
	var ops := Store.new("ops", disk.read, disk.write)
	battle.toggle_pin("end")
	ops.record("tab:world")
	battle.record("move")
	t.eq(Store.new("battle", disk.read, disk.write).snapshot(), {"favorites": ["end"], "recent": ["move"]}, "remount battle preferences")
	t.eq(Store.new("ops", disk.read, disk.write).snapshot().recent, ["tab:world"], "remount independent ops scope")
	var keys: Array = disk.value.keys()
	keys.sort()
	t.eq(keys, ["battle", "ops", "version"], "persist only version and safe ID arrays")
	t.end()
	t.begin("preferences/storage-failure-snapshot")
	var bad := Memory.new()
	bad.fail_write = true
	var local := Store.new("battle", bad.read, bad.write)
	var calls: Array[int] = [0]
	var notify := func() -> void: calls[0] += 1
	local.changed.connect(notify)
	local.record("move")
	local.toggle_pin("standby")
	var external: Dictionary = local.snapshot()
	external.recent.clear()
	t.eq(local.snapshot().recent, ["move"], "snapshot cannot mutate store")
	t.eq(local.snapshot().favorites, ["standby"], "failed persistence keeps usable local state")
	t.eq(calls[0], 2, "two changes notify despite failed writer")
	local.changed.disconnect(notify)
	local.record("defer")
	t.eq(calls[0], 2, "unsubscribe stops notification")
	t.end()
	t.begin("preferences/invalid-data-and-dangerous-ids")
	for invalid: Variant in [null, "", "{", "undefined", {"version": 2, "battle": {"recent": ["move"]}}]:
		var memory := Memory.new()
		memory.value = invalid
		var clean := Store.new("battle", memory.read, memory.write)
		t.eq(clean.snapshot(), {"recent": [], "favorites": []}, "invalid version/value starts empty")
		clean.record("move")
		t.eq(Store.new("battle", memory.read, memory.write).snapshot(), {"recent": ["move"], "favorites": []}, "record repairs persisted shape")
	for name: String in ["empty", "open", "null", "undefined", "broken-array", "version"]:
		var reader := Storage.new("res://tests/godot/oracles/ui/battle-parity/storage-" + name + ".txt")
		var repaired := Memory.new()
		var clean := Store.new("battle", reader.read_value, repaired.write)
		t.eq(clean.snapshot(), {"recent": [], "favorites": []}, "actual JSON storage invalid: " + name)
		clean.record("move")
		clean.toggle_pin("end")
		t.eq(Store.new("battle", repaired.read, repaired.write).snapshot(), {"recent": ["move"], "favorites": ["end"]}, "real parser failure repaired on later write")
	var malicious := Memory.new()
	malicious.value = {"version": 1, "battle": {"recent": ["move", "move", "eject", "attackFeature:a", "ability:<img>", {}, "end"], "favorites": "move"}}
	var guarded := Store.new("battle", malicious.read, malicious.write)
	t.eq(guarded.snapshot().recent, ["move", "end"], "drop duplicates/malicious/dangerous IDs")
	t.eq(guarded.toggle_pin("retreat"), "invalid", "cannot pin retreat")
	guarded.record("map:sail")
	t.eq(guarded.snapshot().recent, ["move", "end"], "cannot record dangerous map action")
	t.end()
	_catalog(t)

static func _catalog(t: Variant) -> void:
	t.begin("shortcuts/action-allowlist-and-blockers")
	var s := {"commands": [{"id": "move", "action": {"type": "beginMove"}, "enabled": true}, {"id": "ability:a", "action": {"type": "beginAbility", "ability": "a"}, "enabled": true}, {"id": "ability:forged", "action": {"type": "eject"}, "enabled": true}, {"id": "end", "action": {"type": "endTurn"}, "enabled": true}], "mode": {"kind": "idle"}, "busy": null, "confirm": null, "showHelp": false}
	t.eq(Shortcuts.catalog(s).map(func(o: Dictionary) -> String: return o.id), ["move", "ability:a", "end"], "safe IDs also require matching live action")
	t.eq(Shortcuts.catalog(s)[2].action.type, "endTurn", "end shortcut retains confirmation path")
	var recorder := Shortcuts.new()
	recorder.store = Store.new("battle")
	recorder.snapshot = s
	recorder.record({"type": "abilitySlot", "n": 1})
	t.eq(recorder.store.snapshot().recent, ["ability:a"], "number slot resolves current ability catalog")
	recorder.record({"type": "endTurn"})
	t.eq(recorder.store.snapshot().recent, ["end", "ability:a"], "end records safe endTurn action")
	recorder.record({"type": "eject"})
	t.eq(recorder.store.snapshot().recent, ["end", "ability:a"], "eject cannot become shortcut")
	for blocker: String in ["confirm", "busy", "part", "help"]:
		s.confirm = {"action": "endTurn"} if blocker == "confirm" else null
		s.busy = {"actor": null} if blocker == "busy" else null
		s.mode = {"kind": "part"} if blocker == "part" else {"kind": "idle"}
		s.showHelp = blocker == "help"
		t.ok(Shortcuts.catalog(s).all(func(o: Dictionary) -> bool: return not o.enabled), "blocked shortcut activation: " + blocker)
		recorder.record({"type": "abilitySlot", "n": 1})
		t.eq(recorder.store.snapshot().recent, ["end", "ability:a"], "blocked number slot never records: " + blocker)
	recorder.free()
	t.end()
