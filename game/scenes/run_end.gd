extends Node2D
## 终局画面：30 天收束后的结算与两个出口（回主界面 / 再来一局）。
##
## 为什么是独立场景而不是走廊里的一层面板：一局在这里明确结束，玩家要能
## 「看到结局 + 主动选择下一步」；走廊里那个模态面板只有「点任意处关闭」，
## 关掉之后仍站在第 30 天的走廊里，等于没有终点。
##
## 全部程序画（ColorRect + 像素字），不依赖新贴图，任何时候都过像素门禁。

const VIEW := Vector2i(384, 216)
const INK := Color("#9fb2bd")
const BRIGHT := Color("#f6f6f0")
const DIM := Color("#354b60")
const FRAME := Color("#635e57")
const BG := Color("#0b1119")
const ENDING_TEMPLATE := "school"
const ITEMS := ["回主界面", "再来一局"]
const MENU_MAIN := "res://game/scenes/main_menu.tscn"
const MENU_CORRIDOR := "res://game/scenes/corridor.tscn"

var _index := 0
var _report: Dictionary = {}
var _book := EndingBook.new()
var _run: RunState = RunState.ensure()
var _item_root: Node2D
var _body_root: Node2D


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	MobileSupport.apply_fill_screen(self)
	if MobileSupport.fill_screen_enabled():
		await get_tree().process_frame
	_ensure_actions()
	_build_chrome()
	_item_root = _node("Items")
	_body_root = _node("Body")
	var origin := Vector2(ScreenLayout.origin_of(self))
	_item_root.position = origin
	_body_root.position = origin
	# finale 报告不清空：「回主界面 → 继续」还要靠它把 finished 档送回这里。
	_report = _run.pending_report.duplicate(true)
	if not _book.load_template(ENDING_TEMPLATE):
		push_error("ENDING_BOOK_FAILED: " + _book.load_error())
	_book.adopt(_run.unlocked)
	_render()


func _node(node_name: String) -> Node2D:
	var root := Node2D.new()
	root.name = node_name
	add_child(root)
	return root


func _ensure_actions() -> void:
	for action: String in ["menu_up", "menu_down", "menu_confirm", "menu_back"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
	_add_key("menu_up", KEY_W)
	_add_key("menu_up", KEY_UP)
	_add_key("menu_down", KEY_S)
	_add_key("menu_down", KEY_DOWN)
	_add_key("menu_confirm", KEY_E)
	_add_key("menu_confirm", KEY_ENTER)
	_add_key("menu_back", KEY_ESCAPE)


func _add_key(action: String, keycode: Key) -> void:
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey and (event as InputEventKey).physical_keycode == keycode:
			return
	var key := InputEventKey.new()
	key.physical_keycode = keycode
	InputMap.action_add_event(action, key)


func _build_chrome() -> void:
	var canvas := ScreenLayout.canvas_of(self)
	var background := ColorRect.new()
	background.name = "Background"
	background.color = BG
	background.size = Vector2(canvas)
	add_child(background)
	var rule := ColorRect.new()
	rule.name = "Rule"
	rule.color = FRAME
	rule.position = Vector2(Vector2(ScreenLayout.origin_of(self)).x + 16, 44)
	rule.size = Vector2(VIEW.x - 32, 1)
	add_child(rule)
	var band := ColorRect.new()
	band.name = "Band"
	band.color = Color(0.067, 0.102, 0.149, 0.85)
	band.position = Vector2(0, Vector2(ScreenLayout.origin_of(self)).y + 150)
	band.size = Vector2(canvas.x, 66)
	add_child(band)


func _clear(root: Node2D) -> void:
	for child: Node in root.get_children():
		child.queue_free()


func _render() -> void:
	_clear(_item_root)
	_clear(_body_root)
	var stats: Dictionary = _report.get("stats", {}) if _report.get("stats", {}) is Dictionary else {}
	PixelFont.draw(_body_root, "三十天", Vector2(16, 12), BRIGHT)
	PixelFont.draw(_body_root, "这一局结束了", Vector2(16, 30), DIM)
	PixelFont.draw(_body_root, "第 %d / 30 天 · 沉积 %d" % [
		int(stats.get("day", 30)), int(stats.get("sediment", _run.sediment))], Vector2(16, 54), INK)
	PixelFont.draw(_body_root, "击杀 %d · 倒下 %d 次" % [
		int(stats.get("kills", _run.enemies_killed)), int(stats.get("down_count", _run.down_count))],
		Vector2(16, 68), INK)
	# PixelFont 图集里没有 '%' 字形（真机探针实测会告警并缺字），一律写成 x/100。
	PixelFont.draw(_body_root, "物资 %d/100 · 体力 %d/100" % [
		int(round(100.0 * float(stats.get("supplies", _run.supplies)))),
		int(round(100.0 * float(stats.get("health", _run.health))))], Vector2(16, 82), INK)

	var ending_label := str(_report.get("ending_label", ""))
	if not ending_label.is_empty():
		PixelFont.draw(_body_root, "结局 · %s" % ending_label, Vector2(16, 102), BRIGHT)
		_draw_wrapped(_body_root, str(_report.get("ending_summary", "")), Vector2(16, 118), INK, 25, 14.0)
	else:
		PixelFont.draw(_body_root, "本局没有走到结局", Vector2(16, 102), INK)
		PixelFont.draw(_body_root, "结局档案已保存，回主界面可查看", Vector2(16, 118), DIM)
	PixelFont.draw(_body_root, "已解锁 %d / %d" % [
		_book.unlocked_count(ENDING_TEMPLATE), _book.slot_count(ENDING_TEMPLATE)],
		Vector2(250, 12), INK)

	for index in range(ITEMS.size()):
		var y := 158 + index * 20
		if index == _index:
			_add_rect(Vector2(12, y - 4), Vector2(120, 18), DIM)
		PixelFont.draw(_item_root, ITEMS[index], Vector2(20, y), BRIGHT if index == _index else INK)
	var hint := InputHints.get_hint("menu_list")
	if not hint.is_empty():
		PixelFont.draw(_body_root, hint, Vector2(16, 200), DIM)


## 按固定字宽折行（与 main_menu 同一套，中文等宽）。
func _draw_wrapped(canvas: Node2D, text: String, at: Vector2, color: Color,
		max_chars: int, line_height: float) -> float:
	var line := ""
	var y := at.y
	for index in range(text.length()):
		line += text[index]
		if line.length() >= max_chars or index == text.length() - 1:
			PixelFont.draw(canvas, line, Vector2(at.x, y), color)
			line = ""
			y += line_height
	return y


func _add_rect(at: Vector2, size: Vector2, color: Color) -> void:
	var rect := ColorRect.new()
	rect.position = at
	rect.size = size
	rect.color = color
	_item_root.add_child(rect)


## 触屏点选走 _input，理由同 main_menu：背景 ColorRect 默认会吃掉触摸。
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if not touch.pressed:
			return
		_consume_input()
		call_deferred("_handle_tap", touch.position)


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or event.is_echo() or not event.is_pressed():
		return
	if event.is_action_pressed("menu_up"):
		move(-1)
	elif event.is_action_pressed("menu_down"):
		move(1)
	elif event.is_action_pressed("menu_confirm") or event.is_action_pressed("menu_back"):
		confirm()
	_consume_input()


func _handle_tap(canvas_point: Vector2) -> void:
	var point := canvas_point - Vector2(ScreenLayout.origin_of(self))
	for index in range(ITEMS.size()):
		var row_y := 158 + index * 20 - 4
		if Rect2(12, row_y, 140, 20).has_point(point):
			_index = index
			confirm()
			return


func move(delta: int) -> void:
	_index = wrapi(_index + delta, 0, ITEMS.size())
	_render()


func confirm() -> void:
	apply_choice(_index)


## 返回目标场景路径；真机才真的换场景（门禁/manual add 时只返回路径供断言）。
func apply_choice(index: int) -> String:
	var target := MENU_MAIN
	if index == 1:
		# 再来一局：清空一局状态（含 pending_report），保留结局档案，并领一张开场票。
		RunState.start_new()
		IntroFlag.request()
		target = MENU_CORRIDOR
	var tree := get_tree()
	if tree != null and tree.current_scene == self:
		tree.call_deferred("change_scene_to_file", target)
	return target


func _consume_input() -> void:
	if not is_inside_tree():
		return
	var viewport := get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()


# ── 门禁接口 ──────────────────────────────────────────────

func current_index() -> int:
	return _index


func report() -> Dictionary:
	return _report.duplicate(true)


func ending_label() -> String:
	return str(_report.get("ending_label", ""))


func unlocked_count() -> int:
	return _book.unlocked_count(ENDING_TEMPLATE)


func choice_count() -> int:
	return ITEMS.size()
