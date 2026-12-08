extends RefCounted

static var _index_lock := Mutex.new()
static var _threads: Dictionary = {}


## 只保護執行緒索引。每個 bucket 的呼叫和資料都由該執行緒獨占。
static func entries() -> Array:
	var id := OS.get_thread_caller_id()
	_index_lock.lock()
	var bucket: Array = _threads.get_or_add(id, [])
	_index_lock.unlock()
	return bucket


static func slots(bucket: Array, view: Dictionary) -> Dictionary:
	for entry: Dictionary in bucket:
		if is_same(entry.view, view):
			return entry.slots
	var created: Dictionary = {}
	bucket.append({"view": view, "slots": created})
	return created


static func release(view: Dictionary) -> void:
	var bucket := entries()
	for index in bucket.size():
		if is_same(bucket[index].view, view):
			bucket.remove_at(index)
			return


static func clear_thread() -> void:
	var id := OS.get_thread_caller_id()
	_index_lock.lock()
	var bucket: Array = _threads.get(id, [])
	_threads.erase(id)
	_index_lock.unlock()
	bucket.clear()
