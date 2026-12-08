extends SceneTree
## 面板/威胁/开场跳过的三条真机修复门禁（2026-12-08 评审后）。
## 覆盖：
##   ① 搜刮面板出「点任意处关闭」提示，且点一下真的关（触屏与鼠标两条路）；
##   ② B 段的感染体只警告不咬人；玩家走进 C 段之后才开始咬；
##   ③ 开场过场有独立的跳过提示节点。
## 运行（要渲染）：
##   .tools\Godot_v4.7-stable_win64_console.exe --path . --fixed-fps 60 \
##     --script res://game/tests/review_fixes.gd -- FIXES

const SCENE: PackedScene = preload("res://game/scenes/corridor.tscn")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	RegionState.reset()
	IntroFlag.reset()
	RunState.current = null
	RunState.clear_saved()

	var corridor := SCENE.instantiate() as Node2D
	root.add_child(corridor)
	await process_frame
	await process_frame

	# ① 面板：文案 + 点任意处关闭（触屏）
	var player: Player = corridor._player
	corridor.disarm_enemies()
	player.global_position = Vector2(80.0, 136.0)
	player.velocity = Vector2.ZERO
	await process_frame
	await process_frame
	# 「按 E 开始搜索」由 corridor-loot 覆盖；这里直接起搜索，专测面板的关闭提示与关闭路径
	# （门禁里模拟按键的时序和真机不同，没必要在这里重复验证一遍输入链）。
	corridor._begin_search("locker_bank")
	_check(not str(corridor._search_id).is_empty(), "the search helper must start")
	Input.action_press("pickup")
	var required: float = float(corridor._loot.search_seconds_of("locker_bank"))
	for _step in range(int(ceil(required / 0.1)) + 3):
		corridor._update_search(0.1)
	Input.action_release("pickup")
	await process_frame
	_check(bool(corridor._inspection_open), "searching must open the panel")
	var hint_ok := _has_panel_hint(corridor)
	_check(hint_ok, "the panel must spell out how to close it (点任意处关闭 / ESC)")
	corridor._unhandled_input(_touch_event(Vector2(200, 150), true))
	await process_frame
	_check(not bool(corridor._inspection_open), "a touch anywhere must close the panel")
	_check(not player._movement_locked, "closing the panel must unlock movement")

	# ①c 触屏层：面板开着时第一下触屏只用来关（触摸事件被这一层吃掉，走廊收不到）
	var touch := TouchControls.new()
	var dismissed := [false]
	touch.panel_dismissed.connect(func() -> void: dismissed[0] = true)
	touch.set_panel_open(true)
	touch._input(_touch_event(Vector2(300, 200), true))
	_check(dismissed[0], "the touch layer must dismiss an open panel on the first tap")
	dismissed[0] = false
	touch.set_panel_open(false)
	touch._input(_touch_event(Vector2(300, 200), true))
	_check(not dismissed[0], "with no panel open the touch layer must not dismiss anything")
	touch.free()

	# ①b 鼠标路径同样能关
	corridor._show_panel("测试", ["一", "二"], "test")
	await process_frame
	corridor._unhandled_input(_mouse_event(true))
	await process_frame
	_check(not bool(corridor._inspection_open), "a left click must close the panel too")

	# ② B 段只警告不咬人
	RegionState.reset()
	corridor.queue_free()
	await process_frame
	var second := SCENE.instantiate() as Node2D
	root.add_child(second)
	await process_frame
	await process_frame
	var actor: Player = second._player
	var b_enemy: Enemy = null
	for enemy: Enemy in second._enemies:
		if enemy != null and is_instance_valid(enemy) and enemy.warn_only:
			b_enemy = enemy
			break
	_check(b_enemy != null, "the B-room enemy must start in warn-only mode")
	if b_enemy != null:
		var health_before: float = second._health
		actor.global_position = b_enemy.global_position + Vector2(-18.0, 0.0)
		actor.velocity = Vector2.ZERO
		await _wait_physics(150)
		_check(is_equal_approx(second._health, health_before),
			"a warn-only enemy must not bite (%.2f -> %.2f)" % [health_before, second._health])
		# 走进 C 段 → 解除只警告，随后真的能咬
		actor.global_position = Vector2(520.0, 168.0)
		await process_frame
		await process_frame
		_check(not b_enemy.warn_only, "entering room C must make the threat lethal")
		# 把双方摆到一起再等：让「会不会咬」只取决于 warn_only，不取决于它走多久（否则会飘）。
		actor.global_position = Vector2(520.0, 168.0)
		b_enemy.global_position = actor.global_position + Vector2(14.0, 0.0)
		second._hurt_immune = 0.0
		await _wait_physics(120)
		_check(second._health < health_before,
			"after entering room C the enemy must hurt the player (%.2f)" % second._health)

	second.queue_free()
	await process_frame

	# ② b 挥击自动转身：敌人贴在背后也能打中（触屏没有准心）
	RegionState.reset()
	var fight := SCENE.instantiate() as Node2D
	root.add_child(fight)
	await process_frame
	await process_frame
	var fighter: Player = fight._player
	fight.disarm_enemies()
	var target: Enemy = null
	for enemy: Enemy in fight._enemies:
		if enemy != null and is_instance_valid(enemy):
			target = enemy
			break
	if target != null:
		fighter.global_position = Vector2(300.0, 168.0)
		target.global_position = Vector2(300.0 - 21.0, 168.0)   # 贴在**背后**
		fighter.facing_x = 1.0                                   # 面朝右（错误方向）
		await process_frame
		var hp_before := target.hp
		fight._attack_frames = 0
		fight._perform_attack()
		await process_frame
		_check(target.hp < hp_before,
			"attacking with an enemy right behind must turn around and hit (hp %d -> %d)" % [hp_before, target.hp])
		fight.queue_free()
		await process_frame

	# ③ 开场过场有独立的跳过提示	RegionState.reset()
	IntroFlag.reset()
	IntroFlag.request()
	var third := SCENE.instantiate() as Node2D
	root.add_child(third)
	await process_frame
	await process_frame
	var intro = third._intro
	_check(intro != null, "the intro must start")
	if intro != null:
		var skip: Node = intro.get_node_or_null("SkipHint")
		_check(skip != null, "the intro must carry a dedicated skip hint node")
		_check(skip != null and skip.get_child_count() >= 3, "the skip hint must draw its glyphs")
	_finish()


func _has_panel_hint(corridor: Node2D) -> bool:
	var root_node: Node = corridor._inspection_panel_root
	if root_node == null:
		return false
	var expected := InputHints.get_hint("panel_close")
	var width := PixelFont.width_of(expected)
	# 面板里那行提示是按字形逐个 Sprite2D 画的：数一下 y=194 那一排的数量够不够。
	var count := 0
	for child: Node in root_node.get_children():
		var sprite := child as Sprite2D
		if sprite != null and absf(sprite.position.y - 186.0) < 6.0:
			count += 1
	return width > 0 and count >= maxi(1, expected.length() - 2)


func _wait_physics(frames: int) -> void:
	for _index in range(frames):
		await physics_frame


func _key_event(code: Key, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	return event


func _touch_event(at: Vector2, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.position = at
	event.index = 0
	event.pressed = pressed
	return event


func _mouse_event(pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = Vector2(200, 160)
	event.pressed = pressed
	return event


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("FIXES_FAIL " + message)


func _finish() -> void:
	if _failures.is_empty():
		print("FIXES_OK panel=hint+tap-close warn_only=B+lethal-in-C skip=hint-node")
		quit(0)
		return
	print("FIXES_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)
