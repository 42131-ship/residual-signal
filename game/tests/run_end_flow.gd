extends SceneTree
## 门禁 RUNEND：终局画面与跨天报告跨场景保留（P0-1 / P0-2）。
##
## 与其他门禁的关键差异：这里把 current_scene 指向被测场景，走真机
## change_scene_to_file 路径。root.add_child 的门禁里 current_scene 不是自己，
## _depart_to 根本不换场景，因此测不到「面板被帧末换场景冲掉」这个缺陷。

const CORRIDOR: PackedScene = preload("res://game/scenes/corridor.tscn")
const RUN_END: PackedScene = preload("res://game/scenes/run_end.tscn")
const MAIN_MENU := "res://game/scenes/main_menu.tscn"
const CORRIDOR_PATH := "res://game/scenes/corridor.tscn"

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("RUNEND_FAIL " + message)


func _frames(count: int = 2) -> void:
	for _i in range(count):
		await process_frame


func _is_script(node: Node, fragment: String) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	var script: Variant = node.get_script()
	return script != null and fragment in str((script as Script).resource_path)


func _panel(node: Node) -> CanvasItem:
	return node.get("_inspection_panel_root") as CanvasItem


func _run() -> void:
	RegionState.reset()
	RunState.current = null
	RunState.clear_saved()

	# ── ① 跨天：报告必须落到唯一真源，且能随存档往返 ──────────────
	var first := CORRIDOR.instantiate() as Node2D
	root.add_child(first)
	current_scene = first
	await _frames()
	first.disarm_enemies()
	first._card = null
	_check(not _panel(first).visible, "开局不该有结算面板（反向用例基线）")

	first._depart_to("gas_station")
	var written: Dictionary = RunState.current.pending_report
	_check(str(written.get("kind", "")) == "day", "跨天必须写出 day 报告")
	_check(str(written.get("title", "")).contains("天结束"), "报告标题必须是第 N 天结束")

	var from_disk := RunState.load_saved()
	_check(from_disk != null, "存档必须可读")
	if from_disk != null:
		_check(str(from_disk.pending_report.get("kind", "")) == "day",
			"pending_report 必须随存档往返（to_dict / from_dict）")
		_check(str(from_disk.pending_report.get("title", "")) == str(written.get("title", "")),
			"读回的报告标题必须与写入一致")

	# ── ② 真机换场景后，新实例补弹面板并消费掉报告 ────────────────
	await _frames()
	var reloaded := current_scene
	_check(_is_script(reloaded, "corridor.gd"), "跨天必须重载走廊场景")
	_check(_panel(reloaded).visible, "换场景后必须由新实例补弹跨天结算面板")
	_check(str(reloaded.get("_panel_title")) == str(written.get("title", "")),
		"补弹的面板标题必须来自报告")
	_check(RunState.current.pending_report.is_empty(), "报告消费后必须清空，避免每次读档重复弹")

	# ── ③ 反向用例：空报告不得弹面板（证明面板确实来自报告） ────────
	reloaded._close_inspection()
	_check(not _panel(reloaded).visible, "关闭面板后应不可见")
	reloaded._consume_pending_report()
	_check(not _panel(reloaded).visible, "空报告时 _consume_pending_report 不得弹面板")

	# ── ④ 第 30 天收束：切终局画面，并现场展示命中的结局 ──────────
	reloaded.disarm_enemies()
	var day: DayCycle = reloaded.get("_day")
	day.day = 29
	RunState.current.day = 29
	reloaded._run.companions_alive = 0
	reloaded._run.bond = 0.0
	reloaded._card = null
	if reloaded._state != null:
		reloaded._state.set_var("control", 0.6)
		reloaded._state.set_var("knowledge", 0.5)
	reloaded._inventory.add("sewer_map")
	reloaded._depart_to("school")
	var finale_report: Dictionary = RunState.current.pending_report
	_check(str(finale_report.get("kind", "")) == "finale", "第 30 天必须写 finale 报告")
	_check(str(finale_report.get("ending_id", "")) == "lone_wolf",
		"孤狼结局必须命中并回填进报告，got " + str(finale_report.get("ending_id", "")))
	_check(str(finale_report.get("ending_label", "")) == "孤狼", "结局标题必须随报告带出")

	await _frames()
	var end_scene := current_scene
	_check(_is_script(end_scene, "run_end.gd"), "第 30 天必须切到终局画面 run_end.tscn")
	_check(end_scene != null and end_scene.has_method("choice_count") and end_scene.choice_count() == 2,
		"终局画面必须给两个出口")
	_check(end_scene != null and str(end_scene.ending_label()) == "孤狼",
		"终局画面必须现场显示本局解锁的结局标题")
	if end_scene != null and end_scene.has_method("report"):
		_check(int((end_scene.report().get("stats", {}) as Dictionary).get("day", 0)) == 30,
			"终局结算必须带第 30 天的统计")
	_check(not RunState.current.pending_report.is_empty(),
		"finale 报告要保留，供「回主界面 → 继续」再送回终局画面")

	# ── ⑤ 两个出口：用独立实例，避免 call_deferred 真的换掉场景 ─────
	var probe := RUN_END.instantiate() as Node2D
	root.add_child(probe)
	await _frames()
	_check(str(probe.apply_choice(0)) == MAIN_MENU, "「回主界面」必须返回主菜单场景")
	_check(not RunState.current.pending_report.is_empty(), "回主界面不得清掉 finale 报告")
	_check(str(probe.apply_choice(1)) == CORRIDOR_PATH, "「再来一局」必须返回走廊场景")
	_check(RunState.current.pending_report.is_empty(), "再来一局必须清空一局状态与待消费报告")

	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("RUNEND_OK report=roundtrip panel=restored reversed=empty finale=screen ending=shown choices=2 new_run=cleared")
		quit(0)
		return
	print("RUNEND_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)
