extends SceneTree
## 安卓返回键门禁（2026-12-09 实机修复）：
##   走廊里按返回必须打开 ≡ 菜单，再按一次关掉；**绝不能直接退进程**（一局直接没）。
## 运行：.tools\Godot_v4.7.2-stable_win64_console.exe --headless --path . \
##   --script res://game/tests/android_back.gd -- ANDROID_BACK

const SCENE: PackedScene = preload("res://game/scenes/corridor.tscn")

var _failures: Array[String] = []
var _corridor: Node2D
var _ran := false


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	_corridor = SCENE.instantiate() as Node2D
	root.add_child(_corridor)
	await process_frame
	await process_frame

	# headless 不是移动端，MobileSupport 不会建触控层；这里手动挂一层，
	# 只为验证「走廊收到返回键之后做什么」，不测尺寸/绘制。
	var mobile: TouchControls = TouchControls.new()
	mobile.name = "TouchForBackTest"
	_corridor.add_child(mobile)
	_corridor._mobile = mobile
	await process_frame

	_check(mobile != null, "test must provide a touch layer")
	if mobile != null:
		_check(not bool(mobile.menu_open()), "menu must start closed")
		# 关键：引擎默认 auto_accept_quit=true 会在 WM_GO_BACK 时直接退出进程。
		_check(not auto_accept_quit, "corridor must disable SceneTree.auto_accept_quit")
		_check(not quit_on_go_back, "corridor must disable SceneTree.quit_on_go_back (Android back)")
		_corridor._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
		await process_frame
		_check(bool(mobile.menu_open()), "back must open the pause menu instead of quitting")
		_check(bool(_corridor.is_inside_tree()), "back must NOT quit the app / free the corridor")
		_corridor._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
		await process_frame
		_check(not bool(mobile.menu_open()), "a second back must close the menu")

	_corridor._mobile = null
	mobile.queue_free()
	_corridor.queue_free()
	await process_frame
	_check(auto_accept_quit, "leaving the corridor must restore auto_accept_quit (back still exits from menu)")
	_check(quit_on_go_back, "leaving the corridor must restore quit_on_go_back")
	if _failures.is_empty():
		print("ANDROID_BACK_OK toggle=menu no_quit=yes")
		quit(0)
		return
	print("ANDROID_BACK_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("ANDROID_BACK_FAIL " + message)
