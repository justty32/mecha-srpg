extends RefCounted

const Result = preload("res://game/core/result.gd")
const Worker = preload("res://game/sim/session_plan_worker.gd")

const MAX_JOBS := 2
# 只有主執行緒新增、移除。取消中的工作仍佔一席直到安全 join。
static var _live: Array = []

var _thread := Thread.new()
var _cancel_lock := Mutex.new()
var _canceled := false
var _joined := false
var _taken := false
var _reply: Dictionary = {}
var _timings: Dictionary = {}


static func threads_available() -> bool:
	return OS.has_feature("threads")


static func has_capacity() -> bool:
	return _live.size() < MAX_JOBS


static func launch(request: Dictionary, preparation_us: int) -> Dictionary:
	if not threads_available():
		return Result.failure("ai-plan-threads-unavailable")
	if not has_capacity():
		return Result.failure("ai-plan-capacity")
	var job := new()
	job._timings["preparationUs"] = preparation_us
	var err := job._thread.start(Worker.run.bind(request, job._is_canceled), Thread.PRIORITY_LOW)
	if err != OK:
		return Result.failure("ai-plan-thread: " + error_string(err))
	_live.append(job)
	return Result.success(job)


func is_done() -> bool:
	return _joined or not _thread.is_alive()


func timings() -> Dictionary:
	return _timings.duplicate()


func discard() -> bool:
	_request_cancel()
	if not _join_if_done():
		return false
	_taken = true
	_reply = {}
	return true


func _request_cancel() -> void:
	_cancel_lock.lock()
	_canceled = true
	_cancel_lock.unlock()


func _is_canceled() -> bool:
	_cancel_lock.lock()
	var canceled := _canceled
	_cancel_lock.unlock()
	return canceled


func _consume() -> Dictionary:
	if _taken:
		return Result.failure("ai-plan-stale")
	if not _join_if_done():
		return Result.failure("ai-plan-not-done")
	_taken = true
	var reply := _reply
	_reply = {}
	return Result.failure("ai-plan-canceled") if _is_canceled() else reply


func _join_if_done() -> bool:
	if _joined:
		return true
	if not is_done():
		return false
	var began := Time.get_ticks_usec()
	var output: Variant = _thread.wait_to_finish()
	_timings["collectUs"] = Time.get_ticks_usec() - began
	if output is Dictionary and output.has("reply"):
		_reply = output.reply
		_timings.merge(output.timings)
	else:
		_reply = Result.failure("ai-plan-worker-failed")
	_joined = true
	_live.erase(self)
	return true
