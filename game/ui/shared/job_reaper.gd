extends Node

signal drained
static var _instance: WeakRef
static var _tree_id: int = 0
var _jobs: Array = []
var _shutdown: Callable

static func ensure(tree: SceneTree) -> Variant:
	var current: Variant = _instance.get_ref() if _instance != null else null
	if current != null and _tree_id == tree.get_instance_id():
		return current
	var node := new()
	node.name = "MechaUiJobReaper"
	node.process_mode = Node.PROCESS_MODE_ALWAYS
	node.set_process(false)
	_instance = weakref(node)
	_tree_id = tree.get_instance_id()
	# 頁面_ready可能還在Root設定子樹；deferred加入不改正在遍歷的children。
	tree.root.add_child.call_deferred(node)
	return node

func retain(job: Variant) -> void:
	if job == null or job in _jobs:
		return
	if not job.discard():
		_jobs.append(job)
		set_process(true)
	else:
		_finish_if_drained()

func pending_count() -> int:
	return _jobs.size()

func request_shutdown(callback: Callable) -> void:
	_shutdown = callback
	_poll()

func _process(_delta: float) -> void:
	_poll()

func _poll() -> void:
	var had_jobs: bool = not _jobs.is_empty()
	for index: int in range(_jobs.size() - 1, -1, -1):
		if _jobs[index].discard():
			_jobs.remove_at(index)
	if had_jobs and _jobs.is_empty():
		drained.emit()
	_finish_if_drained()

func _finish_if_drained() -> void:
	if not _jobs.is_empty():
		return
	set_process(false)
	if _shutdown.is_valid():
		var callback: Callable = _shutdown
		_shutdown = Callable()
		callback.call_deferred()

func wait_until_drained() -> void:
	while not _jobs.is_empty():
		_poll()
		if not _jobs.is_empty():
			await get_tree().process_frame
