extends SceneTree
## 菜单返回键回归门禁（2026-12-09 实机修复）：
##   设置 / 结局栏 / 存档码 / 触控 子页按安卓返回必须回根菜单，绝不能退进程。
##   真机复现：main_menu 没关 quit_on_go_back，子页按返回直接杀进程（pidof 变空）。
## 运行：
##   .tools\Godot_v4.7.2-stable_win64_console.exe --headless --path . \
##     --script res://game/tests/menu_back.gd -- MENU-BACK

const SCENE: PackedScene = preload("res://game/scenes/main_menu.tscn")

var _failures: Array[String] = []
var _menu: Node2D


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# 清掉上一局留下的存档，避免 _ready 里的 RunState 读到脏数据。
	RunState.current = null
	RunState.clear_saved()
	_menu = SCENE.instantiate() as Node2D
	root.add_child(_menu)
	await process_frame
	await process_frame

	# ① 进主菜单必须关掉两个会让返回键杀进程的开关（与 corridor._ready 同口径）。
	_check(not auto_accept_quit, "main_menu must disable SceneTree.auto_accept_quit")
	_check(not quit_on_go_back, "main_menu must disable SceneTree.quit_on_go_back (Android back)")
	_check(_menu.view_name() == "root", "menu must start on the root view")

	# ② 每个子页按一次返回：必须回根菜单，且场景仍在树里（= 进程没退）。
	#    根菜单再按返回会走 get_tree().quit()，那是安卓标准退出，不在这条门禁里断言
	#    （真 quit 会把测试 runner 一起带走），由实机覆盖。
	for sub: String in ["settings", "endings", "savecode", "touch"]:
		_menu._view = sub
		_menu._render()
		await process_frame
		_menu._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
		await process_frame
		_check(_menu.is_inside_tree(), "back from %s must NOT quit / free the menu" % sub)
		_check(_menu.view_name() == "root",
			"back from %s must return to root, got %s" % [sub, _menu.view_name()])

	# ③ 离开主菜单要把开关还给引擎（与 corridor._exit_tree 对称，否则桌面关窗会被卡住）。
	_menu.queue_free()
	await process_frame
	_check(auto_accept_quit, "leaving main_menu must restore auto_accept_quit")
	_check(quit_on_go_back, "leaving main_menu must restore quit_on_go_back")

	if _failures.is_empty():
		print("MENU_BACK_OK subpages_return no_quit=yes restore=yes")
		quit(0)
		return
	print("MENU_BACK_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("MENU_BACK_FAIL " + message)
