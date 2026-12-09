extends SceneTree
## 模态面板收口门禁（RS_TOUCH=1，真接线）：
##   ① 背包打开 → 点任意处（panel_dismissed）必须能关掉（之前只连 _close_inspection，背包死反馈）
##   ② 背包打开 → 返回键先关背包，不能在背包上再叠一层 ≡ 菜单（场景 bug）
##   ③ 没有面板时 → 返回键仍只开关 ≡ 菜单（android-back 契约不回退）
##   ④ 共享收口：检视面板同样能被 panel_dismissed / 返回键关掉
##   ⑤ 背包面板必须画出「怎么出去」的提示（点任意处关闭），和检视面板一致
## 运行：.tools/Godot_v4.7.2-stable_win64_console.exe --headless --path . --fixed-fps 60 \
##   --script res://game/tests/panel_dismiss.gd -- PANEL-DISMISS

const SCENE: PackedScene = preload("res://game/scenes/corridor.tscn")

var _corridor: Node2D
var _failures: Array[String] = []
var _ran := false


func _initialize() -> void:
	# 让 MobileSupport.attach 真建触控层并把 panel_dismissed 接到 _dismiss_panel（桌面跑默认不建）。
	OS.set_environment("RS_TOUCH", "1")
	call_deferred("_go")


func _go() -> void:
	_corridor = SCENE.instantiate() as Node2D
	root.add_child(_corridor)
	await process_frame
	await process_frame
	_corridor.disarm_enemies()
	await process_frame

	var mobile = _corridor.get("_mobile")
	_check(mobile != null, "RS_TOUCH=1 must attach a real touch layer")
	if mobile == null:
		_finish()
		return

	# 基线：什么都没开。
	_check(not bool(_corridor._inspection_open), "inspection must start closed")
	_check(not bool(_corridor._inventory_open), "inventory must start closed")
	_check(not bool(mobile.menu_open()), "menu must start closed")

	# ① 背包：点任意处（panel_dismissed）必须关掉。
	_corridor._open_inventory()
	_check(bool(_corridor._inventory_open), "open_inventory did not open the backpack")
	mobile.panel_dismissed.emit()
	await process_frame
	_check(not bool(_corridor._inventory_open), "panel_dismissed must close an open backpack (was dead feedback)")
	_check(not bool(mobile.menu_open()), "dismissing the backpack must NOT open the menu")

	# ② 背包：返回键关背包，且不叠菜单。
	_corridor._open_inventory()
	_check(bool(_corridor._inventory_open), "reopen backpack before back test")
	_corridor._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	_check(not bool(_corridor._inventory_open), "back must close an open backpack first")
	_check(not bool(mobile.menu_open()), "back over backpack must not stack the menu on top")

	# ③ 无面板：返回键仍只开关菜单（android-back 契约）。
	_check(not bool(mobile.menu_open()), "menu must be closed before back-toggle test")
	_corridor._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	_check(bool(mobile.menu_open()), "back with no panel must open the menu")
	_corridor._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	_check(not bool(mobile.menu_open()), "a second back must close the menu")

	# ④ 共享收口：检视面板。
	_corridor._show_panel("收口测试", ["检视也得能关"], "panel_dismiss_test")
	_check(bool(_corridor._inspection_open), "show_panel did not open inspection")
	mobile.panel_dismissed.emit()
	await process_frame
	_check(not bool(_corridor._inspection_open), "panel_dismissed must close inspection (shared handler)")
	_check(not bool(mobile.menu_open()), "dismissing inspection must not open the menu")
	# 返回键也关检视、不叠菜单。
	_corridor._show_panel("收口测试", ["再关一次"], "panel_dismiss_test2")
	_check(bool(_corridor._inspection_open), "reopen inspection before back test")
	_corridor._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await process_frame
	_check(not bool(_corridor._inspection_open), "back must close an open inspection first")
	_check(not bool(mobile.menu_open()), "back over inspection must not stack the menu")

	# ⑤ 背包面板必须画「点任意处关闭」提示（和检视面板一致，避免玩家以为卡死）。
	_corridor._open_inventory()
	_check(_inventory_close_hint_present(), "backpack panel must show how to close it (点任意处关闭)")

	_finish()


## 背包关闭提示画在 panel_y + panel_h - 12；PixelFont 按字形生成 Sprite2D，数那一排够不够。
func _inventory_close_hint_present() -> bool:
	var panel_root: Node = _corridor._inventory_panel_root
	if panel_root == null:
		return false
	var expected := InputHints.get_hint("panel_close")
	if expected.is_empty():
		return false
	var count := 0
	for child: Node in panel_root.get_children():
		var sprite := child as Sprite2D
		if sprite != null and absf(sprite.position.y - 202.0) < 6.0:
			count += 1
	return count >= maxi(1, expected.length() - 2)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("PANEL_DISMISS_FAIL " + message)


func _finish() -> void:
	if _corridor != null and is_instance_valid(_corridor):
		_corridor.queue_free()
		await process_frame
	if _failures.is_empty():
		print("PANEL_DISMISS_OK tap_close=backpack back_close=backpack back_toggle=menu shared=inspection hint=backpack")
		quit(0)
		return
	print("PANEL_DISMISS_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)
