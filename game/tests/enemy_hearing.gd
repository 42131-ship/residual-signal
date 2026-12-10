extends SceneTree
## D10 门禁：≥阈值噪声把听程内的感染体引向声源 2 秒。
## 覆盖：小声（1）不惊动 / 枪声（3）惊动 / 听程外不理 / 朝声源移动 / 2 秒后停下 /
##       看见玩家时「看见优先于听见」；开门噪声以门轴为声源，而不是只有音效。
## 运行（要渲染，读走廊场景）：
##   .tools/Godot_v4.7-stable_win64_console.exe --path . --fixed-fps 60 \
##     --script res://game/tests/enemy_hearing.gd -- HEAR

const SCENE: PackedScene = preload("res://game/scenes/corridor.tscn")

var _corridor: Node2D
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	RunState.current = null
	RunState.clear_saved()

	_corridor = SCENE.instantiate() as Node2D
	root.add_child(_corridor)
	await process_frame
	await process_frame
	var actor := _corridor.get_node_or_null("Player") as Player
	_check(actor != null, "player missing")
	var enemies: Array = _corridor._enemies
	_check(enemies.size() >= 2, "corridor must spawn 2 enemies, got %d" % enemies.size())
	if actor == null or enemies.size() < 2:
		return _finish()
	var near: Enemy = enemies[0]
	var far: Enemy = enemies[1]

	# 布置：玩家在左端；near 在听程内、追击范围外；far 在听程外。
	# 这条门禁只测「听」——所以把两只的拴绳清空（空 Rect2 = 不限），让摆位完全由测试决定；
	# 拴绳自己的行为由 corridor-combat ⑤ 负责（那里证明它追不出去）。
	near.leash = Rect2()
	far.leash = Rect2()
	var near_x := 390.0
	actor.global_position = Vector2(near_x - 300.0, 128)
	actor.velocity = Vector2.ZERO
	near.global_position = Vector2(near_x, 160)
	far.global_position = Vector2(560, 200)
	await physics_frame
	await physics_frame
	var near_start := near.global_position
	var far_start := far.global_position
	_check(near.global_position.distance_to(actor.global_position) > Enemy.CHASE_RANGE,
		"near enemy must start outside chase range, dist=%.1f" % near.global_position.distance_to(actor.global_position))
	_check(near.global_position.distance_to(actor.global_position) < Enemy.HEAR_RANGE,
		"near enemy must start inside hearing range")
	_check(far.global_position.distance_to(actor.global_position) > Enemy.HEAR_RANGE,
		"far enemy must start outside hearing range")
	_check(not near.is_investigating(), "enemy must be idle before any noise")

	# ① 近战噪声 1：不惊动
	_corridor._emit_noise(1)
	await physics_frame
	_check(not near.is_investigating(), "quiet noise (1) must not alert the enemy")

	# ② 枪声 3：惊动听程内的敌人，声源=玩家位置；听程外不动
	_corridor._emit_noise(3)
	await physics_frame
	_check(near.is_investigating(), "noise (3) must alert an enemy within hearing range")
	_check(not far.is_investigating(), "enemy outside hearing range must stay unaware")
	_check(near.hearing_target().distance_to(actor.global_position) < 2.0,
		"hearing target must be the noise source (player position)")

	# ③ 朝声源移动（玩家在左，所以 x 必须变小）
	for _i in range(30):
		await physics_frame
	_check(near.global_position.x < near_start.x - 2.0,
		"investigating enemy must walk toward the sound, x %.1f -> %.1f" % [near_start.x, near.global_position.x])
	_check(far.global_position.distance_to(far_start) < 1.0, "far enemy must not move")

	# ④ 2 秒后停下（此时仍在追击范围外：起点选位留了余量）
	for _i in range(95):
		await physics_frame
	_check(not near.is_investigating(), "investigation must end after ~2s")
	var stopped := near.global_position
	for _i in range(30):
		await physics_frame
	_check(near.global_position.distance_to(stopped) < 1.0, "enemy must stop after the investigation window")

	# ⑤ 看见优先于听见：玩家进入追击范围后 hearing 必须被清掉。
	# 站到感染体左侧 60px —— 但必须仍在它自己的区块里（出区就等于「看不见」，那是另一条规则）。
	_corridor._emit_noise(3)
	await physics_frame
	var sight_x := near.global_position.x - 60.0
	if near.leash.size.x > 0.0:
		sight_x = maxf(sight_x, near.leash.position.x + 2.0)
	actor.global_position = Vector2(sight_x, near.global_position.y)
	await physics_frame
	await physics_frame
	_check(not near.is_investigating(), "seeing the player must cancel hearing")

	# ⑥ 开门：玩家不在门轴上，感染体仍必须去调查门；听程外不受影响。
	var door: Dictionary = _corridor._doors[0]
	var door_source := Vector2(float(door["center_x"]), _corridor.DOOR_ANCHOR_Y)
	actor.global_position = Vector2(90.0, 128.0)
	actor.velocity = Vector2.ZERO
	near.global_position = Vector2(390.0, 160.0)
	far.global_position = Vector2(560.0, 200.0)
	near.hearing_time = 0.0
	far.hearing_time = 0.0
	door["open"] = false
	door["locked"] = false
	_corridor._apply_door_state(0)
	await physics_frame
	await physics_frame
	var noise_before: int = _corridor._noise
	var door_enemy_start := near.global_position
	_corridor._toggle_door(0)
	await physics_frame
	_check(bool(door["open"]), "the hearing fixture must actually open the door")
	_check(_corridor._noise > noise_before, "opening a door must enter the gameplay noise system")
	_check(near.is_investigating(), "opening a door must alert an enemy within door hearing range")
	_check(not far.is_investigating(), "opening a door must not alert an enemy outside door hearing range")
	_check(near.hearing_target().distance_to(door_source) < 2.0,
		"door hearing target must be the hinge, got %s expected %s" % [str(near.hearing_target()), str(door_source)])
	_check(near.hearing_target().distance_to(actor.global_position) > 2.0,
		"door hearing target must not be copied from the player")
	for _i in range(30):
		await physics_frame
	_check(near.global_position.x < door_enemy_start.x - 2.0,
		"enemy must physically move toward the opened door")

	_finish()


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("HEAR_FAIL " + message)


func _finish() -> void:
	if _failures.is_empty():
		print("ENEMY_HEARING_OK quiet=ignored loud=alert range=320 move=toward stop=after2s sight=wins door=hinge_noise")
		quit(0)
		return
	print("ENEMY_HEARING_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)
