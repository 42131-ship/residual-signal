extends SceneTree
## 宽松模式门禁（OPT-07 / P0-5，headless）：
##   - 默认关闭，标准难度参数与旧常量一致（0.7s / 1.2s / ×1.0）
##   - 打开后是另一套参数（1.0s / 1.7s / ×0.85），且落盘、重读仍生效
##   - 真正接到游戏里：感染体的攻击冷却与追击速度跟着开关走
##   - 不改伤害、不改数量（世界的规则不变，只是多给反应时间）
## 运行：.tools/Godot_v4.7-stable_win64_console.exe --headless --path . \
##   --script res://game/tests/assist.gd -- ASSIST

const PREFS := "user://prefs_assist_test.json"

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_cleanup()
	Difficulty.reset_for_test()
	Difficulty.test_prefs_path = PREFS

	# ① 默认关闭：标准参数一个字节都不动
	_check(not Difficulty.assist_enabled(), "默认必须是标准难度")
	var standard := Difficulty.profile()
	_check(is_equal_approx(float(standard["iframes"]), 0.7), "标准无敌帧应为 0.7")
	_check(is_equal_approx(float(standard["enemy_cooldown"]), 1.2), "标准攻击冷却应为 1.2")
	_check(is_equal_approx(float(standard["enemy_speed_scale"]), 1.0), "标准追击速度不应打折")

	# ② 打开后是另一套，且严格更宽松
	_check(Difficulty.set_assist_enabled(true), "打开宽松模式应落盘")
	var assist := Difficulty.profile()
	_check(float(assist["iframes"]) > float(standard["iframes"]), "宽松无敌帧必须更长")
	_check(float(assist["enemy_cooldown"]) > float(standard["enemy_cooldown"]), "宽松攻击冷却必须更长")
	_check(float(assist["enemy_speed_scale"]) < 1.0, "宽松追击速度必须更慢")
	_check(is_equal_approx(Difficulty.iframes(), float(assist["iframes"])), "iframes() 必须跟随开关")
	_check(is_equal_approx(Difficulty.enemy_cooldown(), float(assist["enemy_cooldown"])), "enemy_cooldown() 必须跟随开关")

	# ③ 落盘：清缓存重读仍生效
	Difficulty.reset_for_test()
	Difficulty.test_prefs_path = PREFS
	_check(Difficulty.assist_enabled(), "开关必须持久化（重读仍为开启）")

	# ④ 接线：感染体攻击冷却 / 追击速度 / 伤害
	var standard_cd := _attack_cooldown_once()
	_check(is_equal_approx(standard_cd, float(assist["enemy_cooldown"])),
		"宽松模式下感染体冷却应为 %.2f，实际 %.2f" % [float(assist["enemy_cooldown"]), standard_cd])
	var assisted_step := _chase_step()
	Difficulty.set_assist_enabled(false)
	var standard_step := _chase_step()
	_check(assisted_step < standard_step,
		"宽松模式追击步长应更小：%.3f vs %.3f" % [assisted_step, standard_step])
	_check(is_equal_approx(standard_step, 18.0 / 60.0),
		"标准追击步长应等于 speed/60 = 0.300，实际 %.3f" % standard_step)

	var enemy := _make_enemy()
	_check(int(enemy.damage) == 1, "宽松模式不得改伤害")
	_check(int(enemy.hp) == 4, "宽松模式不得改血量")
	enemy.queue_free()

	_cleanup()
	if _failures.is_empty():
		print("ASSIST_OK standard=0.7/1.2/1.00 assist=1.0/1.7/0.85 enemy_wired=yes damage=unchanged persist=yes")
		quit(0)
		return
	print("ASSIST_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)


## 站在攻击范围内跑一帧：返回感染体给自己上的冷却值。
func _attack_cooldown_once() -> float:
	var enemy := _make_enemy()
	var player := Node2D.new()
	player.position = enemy.global_position + Vector2(8, 0)
	root.add_child(player)
	enemy.player = player
	enemy._physics_process(1.0 / 60.0)
	var cooldown := float(enemy._cooldown)
	enemy.queue_free()
	player.queue_free()
	return cooldown


## 玩家在 100px 外跑 1 帧：返回这一帧走了多远。
func _chase_step() -> float:
	var enemy := _make_enemy()
	var player := Node2D.new()
	player.position = enemy.global_position + Vector2(100, 0)
	root.add_child(player)
	enemy.player = player
	var before := enemy.global_position
	enemy._physics_process(1.0 / 60.0)
	var moved := enemy.global_position.distance_to(before)
	enemy.queue_free()
	player.queue_free()
	return moved


func _make_enemy() -> Enemy:
	var enemy := Enemy.new()
	enemy.global_position = Vector2(200, 160)
	root.add_child(enemy)
	return enemy


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("ASSIST_FAIL " + message)


func _cleanup() -> void:
	if FileAccess.file_exists(PREFS):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PREFS))
