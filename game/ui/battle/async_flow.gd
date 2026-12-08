extends RefCounted

signal planning_started(job: Variant)
signal planning_finished(metrics: Dictionary)
const Reaper = preload("res://game/ui/shared/job_reaper.gd")

var job: Variant
var frames_while_planning: int = 0
var last_metrics: Dictionary = {}
var skip_requests: int = 0
var _page: WeakRef
var _fast: bool = false
var _waiting: bool = false
var _retry_at: int = 0
var _closed: bool = false
var _no_progress: int = 0
var _deferred_actions: Array[Dictionary] = []

func _init(page: Control) -> void:
	_page = weakref(page)
	Reaper.ensure(page.get_tree())

func intercept(action: Dictionary) -> bool:
	var page: Variant = _page.get_ref()
	if _closed or page == null or page.controller == null:
		return false
	var busy: bool = page.controller.busy()
	if action.type == "step" and busy:
		request_step()
		return true
	if busy and action.type in ["skip", "cancel", "confirm"]:
		_fast = true
		skip_requests += 1
		page.controller.presentation.clear_fx()
		page.effects.clear()
		page._timer.stop()
		request_step()
		return true
	if busy_view():
		if action.type == "toggleHelp":
			page.controller.show_help = not page.controller.show_help
			page.help.visible = page.controller.show_help
		elif action.type in ["hoverCell", "clickCell", "cursor", "scroll", "setViewport", "centerActive", "nextUnit", "focusLog"]:
			if action.type == "hoverCell" and not _deferred_actions.is_empty() and _deferred_actions[-1].type == "hoverCell":
				_deferred_actions.pop_back()
			if _deferred_actions.size() < 64: _deferred_actions.append(action.duplicate(true))
		page.status.text = status()
		return true
	return false

func busy_view() -> bool:
	return job != null or _waiting

func schedule_allowed() -> bool:
	return not _closed and job == null and not _waiting and not _fast

func status() -> String:
	return "AI 規劃中…仍可切頁或略過演出" if job != null else ("等待上一個背景工作結束…" if _waiting else "")

func request_step() -> void:
	var page: Variant = _page.get_ref()
	if _closed or page == null or page.controller == null or not page.is_visible_in_tree():
		return
	page._timer.stop()
	if not page.controller.busy():
		_fast = false
		_waiting = false
		return
	if job != null:
		return
	var native: Variant = page.controller.session.inner
	if native.has_pending_ai() or page.controller.focused != page.controller.session.actor():
		_replay_step(page)
		return
	if Reaper.ensure(page.get_tree()).pending_count() > 0:
		_wait(page)
		return
	var started: Dictionary = native.start_ai_plan()
	if not started.ok:
		if started.get("error") in ["ai-plan-capacity", "ai-plan-busy"]:
			_wait(page)
		else:
			page.controller.error = "無法啟動背景AI：" + str(started.get("error", "unknown"))
			_fast = false
			page.refresh()
		return
	job = started.value
	_waiting = false
	frames_while_planning = 0
	page.status.text = status()
	planning_started.emit(job)

func poll() -> void:
	var page: Variant = _page.get_ref()
	if _closed or page == null or page.controller == null or not page.is_visible_in_tree():
		return
	if job != null:
		frames_while_planning += 1
		if not job.is_done():
			return
		var collected: Variant = job
		var accepted: Dictionary = page.controller.session.inner.accept_ai_plan(collected)
		last_metrics = collected.timings()
		last_metrics["uiFrames"] = frames_while_planning
		last_metrics["accepted"] = accepted.ok
		job = null
		planning_finished.emit(last_metrics)
		if not accepted.ok:
			Reaper.ensure(page.get_tree()).retain(collected)
			page.controller.checked(accepted)
			_fast = false
			page.refresh()
			return
		_replay_step(page)
	elif _waiting:
		if Time.get_ticks_msec() >= _retry_at:
			_waiting = false
			request_step()
	elif not _deferred_actions.is_empty():
		page._action(_deferred_actions.pop_front())
	elif _fast and page.controller.busy():
		# 每frame至多8ms/8步；不把skip做成同步整場while。
		var began: int = Time.get_ticks_usec()
		for _step: int in range(8):
			request_step()
			if job != null or _waiting or not page.controller.busy() or Time.get_ticks_usec() - began >= 8000:
				break
	elif not page.controller.busy():
		_fast = false

func _replay_step(page: Variant) -> void:
	var count: int = page.controller.session.inner.commands.size()
	var actual_step: bool = page.controller.focused == page.controller.session.actor()
	page.controller.step()
	if actual_step:
		_no_progress = _no_progress + 1 if count == page.controller.session.inner.commands.size() else 0
		if _no_progress > 4:
			page.controller.error = "AI 無法繼續推進"
			_fast = false
	if _fast:
		page.controller.presentation.clear_fx()
	page.refresh()

func _wait(page: Variant) -> void:
	_waiting = true
	_retry_at = Time.get_ticks_msec() + 100
	page.status.text = status()

func suspend() -> void:
	var page: Variant = _page.get_ref()
	if job != null and page != null:
		page.controller.session.inner.cancel_ai_plan(job)
		Reaper.ensure(page.get_tree()).retain(job)
		job = null
	_fast = false
	_waiting = false
	_deferred_actions.clear()

func close() -> void:
	if _closed:
		return
	suspend()
	_closed = true
