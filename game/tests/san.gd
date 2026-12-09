extends SceneTree
## 镇定（san）门禁：事件扣值（被抓伤 / 刚进入威胁半径 / 体力首次跌破）→ 屏幕晕眩 → 只能抽烟补。
## 覆盖：初始满值 / 进入半径只扣一次、站着不动不再掉 / 无威胁不涨不跌 / 低体力只扣一次 /
##       被抓伤扣一次 / 阈值下晕眩强度、补满归零 / 香烟补镇定与体力并消耗 / HUD / 截图。
## 运行（要渲染）：
##   .tools\Godot_v4.7.2-stable_win64_console.exe --path . --fixed-fps 60 \
##     --script res://game/tests/san.gd -- SAN

const SCENE: PackedScene = preload("res://game/scenes/corridor.tscn")

var _corridor: Node2D
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	RunState.current = null
	RunState.clear_saved()
	IntroFlag.reset()
	_corridor = SCENE.instantiate() as Node2D
	root.add_child(_corridor)
	await process_frame
	await process_frame

	var player: Player = _corridor._player
	_check(player != null, "player missing")
	if player == null:
		return _finish()

	# ① 开局镇定是满的，画面不晕
	_check(is_equal_approx(_corridor.san_value(), 1.0),
		"a fresh run must start at full composure, got %.2f" % _corridor.san_value())
	_check(_corridor.dizzy_intensity() == 0.0, "full composure must not blur the screen")

	# ② 感染体「刚进入」威胁半径 = 一次事件扣值；之后站着不动不再按秒掉。
	# 用户 2026-12-09 反馈：走动就扣太麻烦 —— 这里锁死「只在事件时扣」。
	# 凑到 6 只同屏：主教学楼实际能刷十几只，验证「同帧发现数封顶 3」——
	# 不限顶一帧扣 6×0.03=0.18，封顶后必须恰好 3×0.03=0.09，否则密集区直接黑屏。
	while _corridor._enemies.size() < 6:
		var extra := Enemy.new()
		extra.player = player
		_corridor.add_child(extra)
		_corridor._enemies.append(extra)
	_corridor.disarm_enemies()
	for enemy: Enemy in _corridor._enemies:
		enemy.global_position = player.global_position + Vector2(40.0, 0.0)
	_corridor._san_spot_cd.clear()
	var before: float = _corridor.san_value()
	await _wait(2)
	var after_spot: float = _corridor.san_value()
	_check(after_spot < before - 0.04,
		"entering the threat radius must deduct once: %.3f -> %.3f" % [before, after_spot])
	_check(absf((before - after_spot) - 0.09) < 0.005,
		"6 simultaneous spotters must be capped at 3 (0.09): %.3f deducted" % (before - after_spot))
	await _wait(120)
	_check(is_equal_approx(_corridor.san_value(), after_spot),
		"standing inside the radius must NOT drain per second: %.3f -> %.3f"
		% [after_spot, _corridor.san_value()])

	# ③ 威胁没了：不再掉，而且**不会自己涨回来**（用户定的：必须补镇定值）
	for enemy: Enemy in _corridor._enemies:
		enemy.global_position = Vector2(600.0, 160.0)
	var stopped: float = _corridor.san_value()
	await _wait(90)
	_check(is_equal_approx(_corridor.san_value(), stopped),
		"composure must not regenerate on its own: %.3f -> %.3f" % [stopped, _corridor.san_value()])

	# ④ 低体力：首次跌破只扣一次，之后不再按秒磨
	_corridor._health = 0.2
	var low_before: float = _corridor.san_value()
	await _wait(2)
	var low_after: float = _corridor.san_value()
	_check(low_after < low_before,
		"low health must deduct once: %.3f -> %.3f" % [low_before, low_after])
	await _wait(60)
	_check(is_equal_approx(_corridor.san_value(), low_after),
		"low health must not drain per second: %.3f -> %.3f" % [low_after, _corridor.san_value()])
	_corridor._health = 1.0

	# ④-b 被抓伤：一次事件扣一次
	_corridor._hurt_immune = 0.0
	var hit_before: float = _corridor.san_value()
	_corridor._on_enemy_attacked(1)
	_check(_corridor.san_value() < hit_before - 0.03,
		"a scratch must deduct composure once: %.3f -> %.3f" % [hit_before, _corridor.san_value()])

	# ⑤ 晕眩：阈值以下按比例加，补满即归零
	_corridor.set_san(0.2)
	_check(_corridor.dizzy_intensity() > 0.3,
		"below the threshold the screen must blur, got %.2f" % _corridor.dizzy_intensity())
	_corridor.set_san(0.0)
	_check(_corridor.dizzy_intensity() > 0.95, "zero composure must blur at full strength")
	await process_frame
	await _capture("SAN_dizzy")
	_corridor.set_san(1.0)
	_check(_corridor.dizzy_intensity() == 0.0, "full composure must clear the blur")

	# ⑥ 香烟：补体力 + 补镇定，并且被消耗掉
	_corridor._health = 0.5
	_corridor.set_san(0.1)
	_corridor._inventory.add("cigarettes")
	_corridor._inventory_index = maxi(0, _corridor._inventory.ids().find("cigarettes"))
	var health_before: float = _corridor._health
	_corridor._use_selected_item()
	_check(_corridor.san_value() > 0.45,
		"a cigarette must restore composure, got %.2f" % _corridor.san_value())
	_check(_corridor._health > health_before,
		"a cigarette must also restore health: %.2f -> %.2f" % [health_before, _corridor._health])
	_check(not _corridor._inventory.has("cigarettes"), "the cigarette must be consumed")
	_check(_corridor.dizzy_intensity() == 0.0, "restoring composure must clear the blur")

	# ⑦ HUD 单行里要能看到镇定（满了才不写）
	_corridor.set_san(0.5)
	var hud: String = _corridor._hud_line()
	_check(hud.contains("镇定"), "the HUD line must show composure when it is below full: %s" % hud)
	_corridor.set_san(1.0)
	_check(not _corridor._hud_line().contains("镇定"), "full composure must not clutter the HUD")
	_finish()


func _wait(frames: int) -> void:
	for _index in range(frames):
		await physics_frame


func _capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	var rendered := root.get_texture().get_image()
	if rendered == null or rendered.is_empty():
		_check(false, "capture failed")
		return
	var path := "res://design/previews/%s.png" % label
	if rendered.save_png(ProjectSettings.globalize_path(path)) != OK:
		_check(false, "could not save " + path)
		return
	print("SAN_SHOT %s" % path)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("SAN_FAIL " + message)


func _finish() -> void:
	if _failures.is_empty():
		print("SAN_OK spot=once hit=once low_health=once no_per_second_drain=yes no_regen=yes dizzy=threshold cigarette=health+san hud=shows")
		quit(0)
		return
	print("SAN_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)
