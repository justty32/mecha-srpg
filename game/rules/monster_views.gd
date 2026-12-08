extends RefCounted

static var _entries: Dictionary = {}
static var _lock := Mutex.new()

static func find(db: Object, kind: String, key: String) -> Variant:
	_lock.lock()
	var entry := _for_database(db)
	var value: Variant = entry[kind].get(key)
	_lock.unlock()
	return value

static func publish(db: Object, kind: String, key: String, candidate: Variant) -> Variant:
	_lock.lock()
	var bucket: Dictionary = _for_database(db)[kind]
	if not bucket.has(key):
		bucket[key] = candidate
	var value: Variant = bucket[key]
	_lock.unlock()
	return value

static func _for_database(db: Object) -> Dictionary:
	var id := db.get_instance_id()
	var entry: Variant = _entries.get(id)
	if entry != null and entry.owner.get_ref() == db:
		return entry
	for stale: int in _entries.keys():
		if _entries[stale].owner.get_ref() == null:
			_entries.erase(stale)
	var cache := {"owner": weakref(db), "frames": {}, "parts": {}}
	_entries[id] = cache
	return cache
