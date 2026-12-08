extends Node

# 只有明確的發行驗證旗標啟動；共用真頁面、controller與背景job。
var shell: Control
var before_hash: String = ""
var metrics: Dictionary = {}
var began: int = 0
var finished: bool = false
var completed: bool = false

static func enabled() -> bool:
	if "--release-smoke" in OS.get_cmdline_user_args(): return true
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var bridge: Object = Engine.get_singleton("JavaScriptBridge")
		return bool(bridge.eval("new URLSearchParams(location.search).get('release-smoke') === '1'"))
	return false

static func stage(label: String, details: Dictionary = {}) -> void:
	var payload: Dictionary = details.duplicate()
	payload["stage"] = label
	payload["ticksMs"] = Time.get_ticks_msec()
	print("RELEASE_STAGE " + JSON.stringify(payload))

func start(owner_shell: Control) -> void:
	shell = owner_shell
	began = Time.get_ticks_msec()
	stage("controller-check")
	var page: Variant = shell.pages.get("battle")
	if page == null or not "controller" in page or page.controller == null:
		_fail("startup", "正式戰鬥controller未建立")
		return
	var hashed: Dictionary = page.controller.session.inner.hash()
	if not hashed.ok:
		_fail("before-hash", str(hashed.get("error", "hash failed")))
		return
	before_hash = str(hashed.value)
	stage("session-built", {"beforeHash": before_hash})
	page.ai_flow.planning_started.connect(func(_job: Variant) -> void: stage("job-started"))
	page.ai_flow.planning_finished.connect(_planned)
	page.animation.select(2)
	stage("job-request")
	page._action({"type": "step"})

func _planned(value: Dictionary) -> void:
	metrics = value.duplicate(true)
	completed = true
	stage("plan-finished", {"accepted": metrics.get("accepted", false), "timings": metrics})

func _process(_delta: float) -> void:
	if finished or shell == null: return
	var page: Variant = shell.pages.get("battle")
	if page == null or page.controller == null:
		_fail("controller", "controller已遺失")
		return
	if not str(page.controller.error).is_empty():
		_fail("ai", page.controller.error)
		return
	var native: Variant = page.controller.session.inner
	if completed and metrics.get("accepted", false) and native.commands.size() > 0:
		var hashed: Dictionary = native.hash()
		if not hashed.ok:
			_fail("after-hash", str(hashed.get("error", "hash failed")))
			return
		finished = true
		page._timer.stop()
		page.ai_flow.suspend()
		page.set_process(false)
		print("RELEASE_READY " + JSON.stringify({"sessionBuilt": true, "jobCompleted": true, "accepted": true, "commandCount": native.commands.size(), "beforeHash": before_hash, "afterHash": str(hashed.value), "timings": metrics}))
		if not OS.has_feature("web"): shell.request_close(0)
	elif Time.get_ticks_msec() - began > 120000:
		_fail("timeout", "背景AI未於120秒內完成並接受")

func _fail(stage: String, error: String) -> void:
	finished = true
	print("RELEASE_FAILURE " + JSON.stringify({"stage": stage, "error": error}))
	if shell != null:
		if not OS.has_feature("web"): shell.request_close(1)
		else:
			var page: Variant = shell.pages.get("battle")
			if page != null and page.has_method("dispose"): page.dispose()
