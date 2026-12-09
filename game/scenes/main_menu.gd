extends Node2D
## 主界面壳：新游戏 / 继续 / 结局栏。
##
## 全部用程序画（ColorRect + 像素字），不依赖任何外部贴图 —— 这样任何时候都能过像素门禁，
## 也不会因为「等美术」把流程卡住。将来要换成生图背景，走 tools/quantize_map.py 量化后再替换。

const VIEW := Vector2i(384, 216)
const INK := Color("#9fb2bd")
const BRIGHT := Color("#f6f6f0")
const DIM := Color("#354b60")
const FRAME := Color("#635e57")
const BG := Color("#0b1119")

const ITEMS := ["新游戏", "继续", "结局栏", "设置"]
const ENDING_TEMPLATE := "school"
const BG_PATH := "res://art/generated_candidates/maps/menu_bg.png"
## 背景是生图量化来的，压一层暗罩保证文字对比度（这是 UI 罩层，不是资产，允许半透明）。
const SCRIM := Color(0.043, 0.067, 0.098, 0.55)

var _index := 0
var _settings_row := 0        # 设置页光标：0 分析 / 1 振动 / 2 声音 / 3 宽松 / 4 存档码 / 5 触控
var _touch_row := 0           # 触控设置页光标：0 按键大小 / 1 摇杆模式
var _savecode_row := 0        # 存档码页光标：0 复制 / 1 从剪贴板导入
var _savecode_message := ""   # 存档码页的结果提示（成功/失败都写在这里，不静默）
var _view := "root"          # root / endings / settings / consent
var _message := ""
var _message_frames := 0
## TapDB 首次启动同意界面：导出构建且未决策时才出现；编辑器/门禁不弹。
## 菜单与走廊共用同一个 RunState（静态引用），否则「新游戏」会丢掉结局档案。
var _run: RunState = RunState.ensure()
var _book := EndingBook.new()
var _item_root: Node2D
var _body_root: Node2D
## 手机触摸层（null = 桌面）。见 design/MOBILE.md
var _mobile: TouchControls


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# 手游：先切到 expand（画布 555x256）并等一帧让视口生效，再按画布搭界面。
	# 反过来的话界面会按 384x216 搭好、再扩画布，右边会留一块黑。
	MobileSupport.apply_fill_screen(self)
	if MobileSupport.fill_screen_enabled():
		await get_tree().process_frame
	_ensure_actions()
	_build_chrome()
	_item_root = _node("Items")
	_body_root = _node("Body")
	# 手游：内容在更大的画布里居中（桌面/门禁下 origin 恒为 (0,0)，不引入任何偏移）。
	var origin := ScreenLayout.origin_of(self)
	_item_root.position = Vector2(origin)
	_body_root.position = Vector2(origin)
	if not _book.load_template(ENDING_TEMPLATE):
		push_error("ENDING_BOOK_FAILED: " + _book.load_error())
	# TapDB 合规：同意前不初始化收集；首次启动先让玩家选。
	if Analytics.should_prompt_consent():
		_view = "consent"
		_index = 0
	# 手机：菜单同样要能点。触摸层只补「上/下/确认/返回」四个键的事件（见 design/MOBILE.md）。
	# 主界面不挂游戏触控层：未进游戏前不该露出「背包/≡/蹲下/手电筒/奔跑/攻击」。
	# 菜单的点选走下面 _input 的按行命中，不需要任何常驻按钮；进游戏后由走廊自己挂。
	_mobile = null
	# 安卓返回键（与 corridor 同口径，实机 2026-12-09 复现）：引擎默认 quit_on_go_back=true
	# 会让「在设置/结局栏/存档码/触控子页按返回」直接杀进程，而不是回上级。先关掉两个开关，
	# 交给下面 _notification 处理；_exit_tree 再还给引擎。桌面没有 WM_GO_BACK_REQUEST，
	# 这两行不影响键鼠 / Esc / 窗口关闭。
	get_tree().auto_accept_quit = false
	get_tree().quit_on_go_back = false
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
	var origin := ScreenLayout.origin_of(self)
	var background := ColorRect.new()
	background.name = "Background"
	background.color = BG
	background.size = Vector2(canvas)
	add_child(background)

	# 生图背景（若已量化入库）。手机 expand 后画布更大：等比拉伸铺满，仍然最近邻
	# （像素不糊，只是格子变粗一点），不再留左右黑边。
	var texture := load(BG_PATH) as Texture2D
	if texture != null:
		var art := Sprite2D.new()
		art.name = "KeyArt"
		art.texture = texture
		art.centered = false
		art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var tex_size := texture.get_size()
		if tex_size.x > 0 and tex_size.y > 0:
			art.scale = Vector2(float(canvas.x) / tex_size.x, float(canvas.y) / tex_size.y)
		add_child(art)
		var scrim := ColorRect.new()
		scrim.name = "Scrim"
		scrim.color = SCRIM
		scrim.size = Vector2(canvas)
		add_child(scrim)

	# 底部一条暗带 + 顶部一条细线：给标题和菜单分层次，不靠渐变。
	var band := ColorRect.new()
	band.name = "Band"
	band.color = Color(0.067, 0.102, 0.149, 0.85)
	band.position = Vector2(0, origin.y + 150)
	band.size = Vector2(canvas.x, 66)
	add_child(band)
	var rule := ColorRect.new()
	rule.name = "Rule"
	rule.color = FRAME
	rule.position = Vector2(origin.x + 16, origin.y + 44)
	rule.size = Vector2(VIEW.x - 32, 1)
	add_child(rule)


## 输入提示统一走 InputHints：桌面是键鼠文案，手机是空/触屏文案（空就不画）。
func _draw_hint(key: String, at: Vector2, color: Color) -> void:
	var text := InputHints.get_hint(key)
	if not text.is_empty():
		PixelFont.draw(_body_root, text, at, color)


func _clear(root: Node2D) -> void:
	for child: Node in root.get_children():
		child.queue_free()


func _render() -> void:
	_clear(_item_root)
	_clear(_body_root)
	if _view == "endings":
		_render_endings()
		return
	if _view == "settings":
		_render_settings()
		return
	if _view == "consent":
		_render_consent()
		return
	if _view == "savecode":
		_render_savecode()
		return
	if _view == "touch":
		_render_touch()
		return
	_render_root()


func _render_root() -> void:
	PixelFont.draw(_body_root, "残余信号", Vector2(16, 12), BRIGHT)
	PixelFont.draw(_body_root, "RESIDUAL SIGNAL", Vector2(16, 30), DIM)
	for index in range(ITEMS.size()):
		var y := 62 + index * 22
		if index == _index:
			_add_rect(Vector2(12, y - 4), Vector2(140, 20), DIM)
		PixelFont.draw(_item_root, ITEMS[index], Vector2(20, y), BRIGHT if index == _index else INK)
	var has_key_hint := InputHints.has_hint("menu_list")
	_draw_hint("menu_list", Vector2(16, 158), INK)
	# 触屏没有提示行，把天数/沉积上提到 158：否则会被左下方向键压住（真机反馈）。
	PixelFont.draw(_body_root, "第 %d / %d 天 · 沉积 %d" % [_run.day + 1, RunState.MAX_DAY, _run.sediment],
		Vector2(16, 176 if has_key_hint else 158), DIM)
	if _message_frames > 0:
		PixelFont.draw(_body_root, _message, Vector2(16, 194), BRIGHT)


func _render_settings() -> void:
	PixelFont.draw(_body_root, "设置", Vector2(16, 12), BRIGHT)
	var status := "开启" if Analytics.has_consent() else "关闭"
	var state_text := "分析数据：%s" % status
	if not Analytics.is_available():
		state_text += "（未配置）"
	# 第二行：振动反馈开关（手游优先；桌面没有振动硬件，开关照常显示，保持两端一致）。
	var haptic_text := "振动反馈：%s" % ("开启" if MobileSupport.haptics_enabled() else "关闭")
	# 第三行：声音开关（P0-3）。关掉就一句都不出，连脚步也没有 —— 玩家自己的静音权。
	var audio_text := "声音：%s" % ("关闭" if AudioDirector.muted() else "开启")
	# 第四行：宽松模式（OPT-07）。只放宽反应时间，不改世界规则。
	var assist_text := "宽松模式：%s" % ("开启" if Difficulty.assist_enabled() else "关闭")
	# 第五行：存档码（OPT-06）。换机/清数据后靠一段文本把这一局带回来。
	# 第六行：触控设置（OPT-04）。手机上是子页（按键大小三档 / 摇杆跟随或固定）。
	var rows: Array[String] = [state_text, haptic_text, audio_text, assist_text, "存档码…", "触控设置…"]
	for index in range(rows.size()):
		var row_y := 44.0 + index * 21.0
		if index == _settings_row:
			_add_rect(Vector2(12, row_y - 4), Vector2(200, 17), DIM)
		PixelFont.draw(_body_root, rows[index], Vector2(16, row_y), BRIGHT)
	# 隐私全文在「隐私与数据」同意页；这里只留一句指路，避免六行开关把它压出屏幕。
	PixelFont.draw(_body_root, "隐私与分析说明见「隐私与数据」页", Vector2(16, 170), INK)
	_draw_hint("menu_toggle", Vector2(16, 194), INK)


## 设置页共六行：0 分析 / 1 振动 / 2 声音 / 3 宽松 / 4 存档码 / 5 触控（后两行打开子页）。
func _toggle_settings_row() -> void:
	if _settings_row == 0:
		if Analytics.has_consent():
			Analytics.revoke_consent()
		else:
			Analytics.grant_consent()
		return
	if _settings_row == 2:
		var was_audible := not AudioDirector.muted()
		AudioDirector.set_muted(was_audible)
		# 打开时给一声底噪做确认；关闭后 play 会被静音拦下，不会「关了还响」。
		if not was_audible:
			AudioDirector.play("ambience.room_tone", Vector2.INF, Vector2.ZERO)
		return
	if _settings_row == 3:
		Difficulty.set_assist_enabled(not Difficulty.assist_enabled())
		return
	if _settings_row == 4:
		_savecode_row = 0
		_savecode_message = ""
		_view = "savecode"
		_render()
		return
	if _settings_row == 5:
		_touch_row = 0
		_view = "touch"
		_render()
		return
	var enabled := not MobileSupport.haptics_enabled()
	MobileSupport.set_haptics_enabled(enabled)
	# 打开时轻振一下作为确认；关闭时 haptic 自己会被开关拦下，不会「关了还振」。
	MobileSupport.haptic("light")


func _render_consent() -> void:
	PixelFont.draw(_body_root, "隐私与数据", Vector2(16, 12), BRIGHT)
	var y := 40.0
	for line: String in Analytics.privacy_lines():
		y = _draw_wrapped(_body_root, line, Vector2(16, y), INK, 25, 14.0)
	var options := ["允许并继续", "不允许"]
	for index in range(options.size()):
		var option_y := 154 + index * 20
		if index == _index:
			_add_rect(Vector2(12, option_y - 4), Vector2(160, 18), DIM)
		PixelFont.draw(_item_root, options[index], Vector2(20, option_y),
			BRIGHT if index == _index else INK)
	_draw_hint("menu_list", Vector2(16, 194), INK)


## 存档码页（OPT-06）：只做两件事 —— 复制本局、从剪贴板导入。
## 不做云同步：云存档要服务器/ICP/防沉迷，离线单机不背这个成本。
func _render_savecode() -> void:
	PixelFont.draw(_body_root, "存档码", Vector2(16, 12), BRIGHT)
	PixelFont.draw(_body_root, "换机或清数据后，用这段文本把这一局带回来", Vector2(16, 30), INK)
	var options := ["复制本局存档码", "从剪贴板导入"]
	for index in range(options.size()):
		var option_y := 56 + index * 22
		if index == _savecode_row:
			_add_rect(Vector2(12, option_y - 4), Vector2(200, 18), DIM)
		PixelFont.draw(_item_root, options[index], Vector2(20, option_y),
			BRIGHT if index == _savecode_row else INK)
	if not _savecode_message.is_empty():
		_draw_wrapped(_body_root, _savecode_message, Vector2(16, 116), BRIGHT, 25, 14.0)
	_draw_hint("menu_list", Vector2(16, 194), INK)


## 复制 / 导入。失败也要说话：静默失败会让玩家以为存档已经带上了。
func _apply_savecode_option() -> void:
	if _savecode_row == 0:
		var payload: Variant = SaveStore.read()
		if not (payload is Dictionary):
			_savecode_message = "还没有可导出的存档：先开一局再回来"
		else:
			var code := SaveCode.encode(payload as Dictionary)
			DisplayServer.clipboard_set(code)
			_savecode_message = "已复制到剪贴板（%d 字符），粘到备忘录或发给自己" % code.length()
		MobileSupport.haptic("light")
	else:
		var code := DisplayServer.clipboard_get()
		var result := SaveCode.decode(code)
		if not bool(result.get("ok", false)):
			_savecode_message = "导入失败：%s" % str(result.get("error", "存档码无效"))
		elif not SaveStore.write(result["payload"] as Dictionary):
			_savecode_message = "导入失败：写存档没有成功（磁盘只读？）"
		else:
			# 立刻让主菜单指向导入的这一局；「继续」就能直接进去。
			var restored := RunState.load_saved()
			if restored != null:
				RunState.current = restored
				_run = restored
			_savecode_message = "导入成功：返回主菜单点「继续」即可"
		MobileSupport.haptic("light")
	_render()


## 触控设置页（OPT-04）：只开放两个真正影响手感的维度，位置仍由布局算法兜底。
func _render_touch() -> void:
	PixelFont.draw(_body_root, "触控设置", Vector2(16, 12), BRIGHT)
	PixelFont.draw(_body_root, "按键越大越不容易按空，但也越挡视线", Vector2(16, 30), INK)
	var options := [
		"按键大小：%s" % TouchLayout.size_label(),
		"摇杆：%s" % TouchLayout.stick_label(),
	]
	for index in range(options.size()):
		var option_y := 62 + index * 24
		if index == _touch_row:
			_add_rect(Vector2(12, option_y - 4), Vector2(200, 19), DIM)
		PixelFont.draw(_item_root, options[index], Vector2(20, option_y),
			BRIGHT if index == _touch_row else INK)
	var hint := "摇杆「跟随」：按下才出现；「固定」：左下角常驻"
	_draw_wrapped(_body_root, hint, Vector2(16, 128), INK, 25, 14.0)
	_draw_hint("menu_list", Vector2(16, 194), INK)


## 改完立刻落盘；局内触控层在下次进楼时按新值重建（不做热重载，避免战斗中布局跳动）。
func _toggle_touch_row() -> void:
	if _touch_row == 0:
		TouchLayout.cycle_size()
	else:
		TouchLayout.toggle_stick_mode()
	MobileSupport.haptic("light")
	_render()


## 按固定字宽折行（中文等宽，简单可靠；不做词边界）。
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


func _render_endings() -> void:
	# 结局栏必须先把存档里的解锁记录并进来，否则永远显示全灰。
	_book.adopt(_run.unlocked)
	PixelFont.draw(_body_root, "结局 · 学校", Vector2(16, 12), BRIGHT)
	var rows := _book.entries(ENDING_TEMPLATE)
	PixelFont.draw(_body_root, "已解锁 %d / %d" % [_book.unlocked_count(ENDING_TEMPLATE), _book.slot_count(ENDING_TEMPLATE)],
		Vector2(250, 12), INK)
	for index in range(rows.size()):
		var row: Dictionary = rows[index]
		var y := 40 + index * 30
		_add_frame(Vector2(16, y - 4), Vector2(VIEW.x - 32, 26), DIM if bool(row["unlocked"]) else FRAME)
		var label := str(row["label"])
		PixelFont.draw(_item_root, label, Vector2(24, y), BRIGHT if bool(row["unlocked"]) else INK)
		PixelFont.draw(_body_root, str(row["summary"]), Vector2(24, y + 14), INK if bool(row["unlocked"]) else DIM)
	_draw_hint("menu_back", Vector2(16, 194), INK)


func _add_rect(at: Vector2, size: Vector2, color: Color) -> void:
	var rect := ColorRect.new()
	rect.position = at
	rect.size = size
	rect.color = color
	_item_root.add_child(rect)


func _add_frame(at: Vector2, size: Vector2, color: Color) -> void:
	for rect: Array in [
		[at, Vector2(size.x, 1)], [at + Vector2(0, size.y - 1), Vector2(size.x, 1)],
		[at, Vector2(1, size.y)], [at + Vector2(size.x - 1, 0), Vector2(1, size.y)],
	]:
		_add_rect(rect[0], rect[1], color)


func _process(delta: float) -> void:
	if _message_frames > 0:
		_message_frames -= 1
		if _message_frames == 0:
			_message = ""
			_render()
	if delta > 0.0:
		pass


# ── 输入（供门禁直接调用的同时，也接受真按键）─────────────

## 触屏点选走 `_input` 而不是 `_unhandled_input`：
## 主菜单背景/色带都是 ColorRect，默认 mouse_filter=STOP，会把触摸当 GUI 事件吃掉，
## 导致 `_unhandled_input` 根本收不到——真机表现就是「点新游戏没反应」（只能用硬件键进游戏）。
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if not touch.pressed:
			return
		if _mobile != null and _mobile.hits_any(touch.position):
			return
		# 先消费再处理：_handle_tap 可能触发换场景，之后 viewport 已不是原来那个。
		_consume_input()
		call_deferred("_handle_tap", touch.position)


func _unhandled_input(event: InputEvent) -> void:
	# 触屏已在 _input 处理，这里只接键盘。
	if not event is InputEventKey or event.is_echo() or not event.is_pressed():
		return
	if event.is_action_pressed("menu_back"):
		if _view != "root":
			# 同意界面按 Esc 视为「这次先不选」：不收集，下次启动再问。
			_view = "root"
			_index = 0
			_render()
		_consume_input()
		return
	if _view == "consent":
		if event.is_action_pressed("menu_up"):
			move(-1)
		elif event.is_action_pressed("menu_down"):
			move(1)
		elif event.is_action_pressed("menu_confirm"):
			confirm()
		_consume_input()
		return
	if _view == "settings":
		if event.is_action_pressed("menu_up"):
			_settings_row = clampi(_settings_row - 1, 0, 5)
			_render()
		elif event.is_action_pressed("menu_down"):
			_settings_row = clampi(_settings_row + 1, 0, 5)
			_render()
		elif event.is_action_pressed("menu_confirm"):
			_toggle_settings_row()
			_render()
		_consume_input()
		return
	if _view == "touch":
		if event.is_action_pressed("menu_up"):
			_touch_row = clampi(_touch_row - 1, 0, 1)
			_render()
		elif event.is_action_pressed("menu_down"):
			_touch_row = clampi(_touch_row + 1, 0, 1)
			_render()
		elif event.is_action_pressed("menu_confirm"):
			_toggle_touch_row()
		_consume_input()
		return
	if _view == "savecode":
		if event.is_action_pressed("menu_up"):
			_savecode_row = clampi(_savecode_row - 1, 0, 1)
			_render()
		elif event.is_action_pressed("menu_down"):
			_savecode_row = clampi(_savecode_row + 1, 0, 1)
			_render()
		elif event.is_action_pressed("menu_confirm"):
			_apply_savecode_option()
		_consume_input()
		return
	if _view != "root":
		if event.is_action_pressed("menu_confirm"):
			_consume_input()
		return
	if event.is_action_pressed("menu_up"):
		move(-1)
	elif event.is_action_pressed("menu_down"):
		move(1)
	elif event.is_action_pressed("menu_confirm"):
		confirm()
	_consume_input()


## 触屏点选：把触点换算到设计坐标后按「行」判定。
## 触控层自己的按钮（包/≡/打/灯/跑/搜）先避让，别把点它们的操作当成菜单点击。
func _handle_tap(canvas_point: Vector2) -> void:
	if _mobile != null and _mobile.hits_any(canvas_point):
		return
	var origin := Vector2(ScreenLayout.origin_of(self))
	var point := canvas_point - origin
	if _view == "consent":
		for index in range(2):
			var option_y := 154 + index * 20
			if Rect2(12, option_y - 4, 160, 20).has_point(point):
				_index = index
				confirm()
				return
		return
	if _view == "savecode":
		for index in range(2):
			var option_y := 56 + index * 22
			if Rect2(12, option_y - 4, 200, 20).has_point(point):
				_savecode_row = index
				_apply_savecode_option()
				return
		if point.y > 180:
			_view = "root"
			_index = 0
			_render()
		return
	if _view == "settings":
		for row in range(6):
			if Rect2(12, 40 + row * 21, 200, 21).has_point(point):
				_settings_row = row
				_toggle_settings_row()
				_render()
				return
		if point.y > 180:
			_view = "root"
			_index = 0
			_render()
		return
	if _view == "endings":
		if point.y > 180:
			_view = "root"
			_index = 0
			_render()
		return
	for index in range(ITEMS.size()):
		var row_y := 62 + index * 22 - 4
		if Rect2(12, row_y, 160, 20).has_point(point):
			_index = index
			confirm()
			return


func move(delta: int) -> void:
	if _view == "consent":
		_index = clampi(_index + delta, 0, 1)
		_render()
		return
	_index = wrapi(_index + delta, 0, ITEMS.size())
	_render()


func confirm() -> void:
	if _view == "consent":
		if _index == 0:
			Analytics.grant_consent()
		else:
			Analytics.revoke_consent()
		_view = "root"
		_index = 0
		_render()
		return
	if _view == "settings":
		if Analytics.has_consent():
			Analytics.revoke_consent()
		else:
			Analytics.grant_consent()
		_render()
		return
	if _view != "root":
		return
	match _index:
		0:
			_run = RunState.start_new()
			# 新游戏 → 领一张开场票：走廊那次 _ready 会播一段过场（见 game/ui/intro_sequence.gd）。
			IntroFlag.request()
			Analytics.track("run_start", {"mode": "story", "from_save": 0, "day": 0})
			_flash("新的一天。")
			_enter_game()
		1:
			var saved := RunState.load_saved()
			if saved == null:
				_flash("没有可继续的进度。")
			else:
				# 继续时把菜单持有的引用也换成读回来的那局，否则后续解锁会写到旧对象上。
				_run = saved
				RunState.current = saved
				Analytics.track("run_start", {"mode": "story", "from_save": 1, "day": int(saved.day)})
				_flash("从第 %d 天继续。" % (saved.day + 1))
				_enter_game()
		2:
			Analytics.track("endings_view", {"unlocked": _book.unlocked_count(ENDING_TEMPLATE)})
			_view = "endings"
			_render()
		3:
			_view = "settings"
			_index = 0
			_render()


## D14：菜单 → 走廊的真切换。
## 门禁/手动 add 的实例里 current_scene 不是自己（测试用 root.add_child），
## 这种情况下只让状态生效、不换场景，保证既有门禁可直接调 confirm() 做断言。
func _enter_game() -> void:
	var tree := get_tree()
	if tree == null or tree.current_scene != self:
		return
	# 必须 deferred：触屏/按键是在输入分发的调用栈里进来的，
	# 当场 change_scene 会把正在处理的节点连同 viewport 一起换掉 → 真机闪退。
	tree.call_deferred("change_scene_to_file", "res://game/scenes/corridor.tscn")


func _flash(text: String) -> void:
	_message = text
	_message_frames = 90
	_render()


func view_name() -> String:
	return _view


func current_index() -> int:
	return _index


func run_state() -> RunState:
	return _run


func ending_book() -> EndingBook:
	return _book

## 输入消费的安全包装：切场景/节点已出树时 get_viewport() 会是 null，
## 直接调用会抛「Cannot call method 'set_input_as_handled' on a null value」并中断该次输入处理
## （真机 logcat 抓到过）。所有 _unhandled_input 里都改走这里。
func _consume_input() -> void:
	if not is_inside_tree():
		return
	var viewport := get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()


## 安卓返回键：子页（设置/结局栏/存档码/触控/同意）按返回回根菜单；
## 已在根菜单再按一次 = 退出游戏（安卓标准行为，否则卡在主菜单退不出去）。
## 桌面不会收到 NOTIFICATION_WM_GO_BACK_REQUEST，所以 Esc 仍走上面 _unhandled_input。
func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST:
		return
	if _view != "root":
		_view = "root"
		_index = 0
		_render()
		MobileSupport.haptic("light")
	else:
		get_tree().quit()


## 离开主菜单（进游戏）时把「返回=退出」还给引擎，与 corridor._exit_tree 对称。
func _exit_tree() -> void:
	var tree := get_tree()
	if tree != null:
		tree.auto_accept_quit = true
		tree.quit_on_go_back = true
