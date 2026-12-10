extends SceneTree
## 区块门门禁：走廊尽头的「往里走」把玩家送到 route 上的下一块。
## 覆盖：next 跟 route 一致 / 站到门口才亮提示 / 按 E 只发请求不换场景（门禁）/ 最后一块没有下一块 /
##       离场点（换楼）与区块门不抢同一个位置 / 探索记录按进入顺序累积。
## 运行（要渲染）：
##   .tools\Godot_v4.7-stable_win64_console.exe --path . --fixed-fps 60 \
##     --script res://game/tests/region_route.gd -- ROUTE

const SCENE: PackedScene = preload("res://game/scenes/corridor.tscn")
const CAMPUS := "res://data/campus/school.json"

var _failures: Array[String] = []
var _campus: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CAMPUS))
	_check(parsed is Dictionary, "campus json unreadable")
	if not parsed is Dictionary:
		return _finish()
	_campus = parsed as Dictionary
	var route: Array = _campus.get("route", [])
	_check(route.size() >= 6, "route must walk at least 6 regions, got %d" % route.size())
	if route.size() < 2:
		return _finish()

	RegionState.reset()
	# ① 从 route 第 2 块出发：下一块必须是 route 第 3 块
	var from_id := str(route[1])
	var next_id := str(route[2])
	RegionState.request(from_id)
	var corridor := SCENE.instantiate() as Node2D
	root.add_child(corridor)
	await process_frame
	await process_frame

	_check(str(corridor.region_id()) == from_id,
		"corridor must enter %s, got %s" % [from_id, str(corridor.region_id())])
	_check(str(corridor.region_next_id()) == next_id,
		"%s must lead to %s, got %s" % [from_id, next_id, str(corridor.region_next_id())])
	# 从区块门走进来的：必须有地名过场（黑场 + 区块名），而且 1.2 秒后自己消失
	var title := corridor.get_node_or_null("RegionTitle")
	_check(title != null, "arriving through the gate must play the region title card")
	if title != null:
		var shade := title.get_node_or_null("Shade") as ColorRect
		_check(shade != null, "the title card needs its dark shade")
		_check(shade != null and shade.color.a > 0.5, "the shade must start opaque")
	await _wait_seconds(1.4)
	_check(corridor.get_node_or_null("RegionTitle") == null, "the title card must clean itself up")

	# ② 还没走到门口：不亮提示、按 E 不发请求
	var player: Player = corridor._player
	player.global_position = Vector2(150.0, 168.0)
	player.velocity = Vector2.ZERO
	await process_frame
	await process_frame
	_check(not bool(corridor.at_region_gate()), "the gate hint must stay off in the middle of the room")
	await _press_e(corridor)
	_check(RegionState.pending().is_empty(), "pressing E mid-room must not queue a region change")

	# ③ 走到门口：提示亮起，按 E 把下一块排进请求（门禁里不真换场景）
	player.global_position = Vector2(corridor.REGION_GATE_X + 8.0, 168.0)
	player.velocity = Vector2.ZERO
	await process_frame
	await process_frame
	_check(bool(corridor.at_region_gate()), "standing at the gate must raise the hint")
	await _capture(corridor, "ROUTE_gate_hint")
	await _press_e(corridor)
	_check(str(RegionState.pending()) == next_id,
		"pressing E at the gate must request %s, got %s" % [next_id, str(RegionState.pending())])
	# 记下这一段的探索记录：下一段要 reset，之后再比对会被清空
	var visited_first: Array = RegionState.visited.duplicate()

	# ④ 离场点比区块门更靠里，而且两段**不重叠**（重叠会让 E 键不知道该干嘛）
	_check(corridor.EXIT_HINT_X > corridor.REGION_GATE_X,
		"the leave point must sit deeper than the region gate (%.0f vs %.0f)"
		% [corridor.EXIT_HINT_X, corridor.REGION_GATE_X])
	player.global_position = Vector2(corridor.EXIT_HINT_X + 2.0, 168.0)
	await process_frame
	await process_frame
	_check(not bool(corridor.at_region_gate()),
		"at the leave point the region gate must be off (the zones must not overlap)")
	corridor.queue_free()
	await process_frame

	# ⑤ 最后一块：没有下一块，区块门不亮
	RegionState.reset()
	var last_id := str(route[route.size() - 1])
	RegionState.request(last_id)
	var tail := SCENE.instantiate() as Node2D
	root.add_child(tail)
	await process_frame
	await process_frame
	_check(str(tail.region_next_id()).is_empty(),
		"the last region must have no next, got %s" % str(tail.region_next_id()))
	var tail_player: Player = tail._player
	tail_player.global_position = Vector2(tail.REGION_GATE_X + 8.0, 168.0)
	tail_player.velocity = Vector2.ZERO
	await process_frame
	await process_frame
	_check(not bool(tail.at_region_gate()), "the last region must not offer a next door")
	await _press_e(tail)
	_check(RegionState.pending().is_empty(), "the last region must not queue a region change")

	# ⑥ 探索记录：第一段进了 from_id；reset 之后从头记 last_id；再次进入不重复追加
	_check(visited_first.has(from_id),
		"visited must record the first entry: %s" % str(visited_first))
	_check(RegionState.visited.has(last_id),
		"visited must record the second entry: %s" % str(RegionState.visited))
	_check(RegionState.visited.size() == 1,
		"after reset the visited list starts fresh, got %s" % str(RegionState.visited))

	# ⑦ 正片真实转场：_advance_region 必须走 change_scene_to_file；新实例恢复开门后只按右方向穿过。
	tail.queue_free()
	await process_frame
	RegionState.reset()
	IntroFlag.reset()
	RunState.current = null
	RunState.clear_saved()
	var gate := SCENE.instantiate() as Node2D
	root.add_child(gate)
	current_scene = gate
	await process_frame
	await process_frame
	gate.disarm_enemies()
	var expected_region := str(gate.region_next_id())
	gate._advance_region()
	var transitioned := false
	for _frame in range(120):
		await process_frame
		if current_scene != gate and current_scene != null:
			transitioned = true
			break
	_check(transitioned, "region gate must really change the current scene")
	if transitioned:
		var arrived := current_scene as Node2D
		await process_frame
		await process_frame
		_check(str(arrived.region_id()) == expected_region,
			"real transition must enter %s, got %s" % [expected_region, str(arrived.region_id())])
		arrived.disarm_enemies()
		var door: Dictionary = arrived._doors[0]
		_check(bool(door["open"]), "real transition must restore the open door")
		_check((door["shape"] as CollisionShape2D).disabled, "real transition open door must have collision disabled")
		var actor := arrived.get_node_or_null("Player") as Player
		var center := float(door["center_x"])
		actor.global_position = Vector2(center - 60.0, 172.0)
		actor.velocity = Vector2.ZERO
		await process_frame
		await process_frame
		Input.action_press("move_right")
		var reached := false
		for _frame in range(400):
			await physics_frame
			if actor.global_position.x >= center + 46.0:
				reached = true
				break
		Input.action_release("move_right")
		_check(reached, "after a real region transition the open door blocks right-only walking (x=%.1f)"
			% actor.global_position.x)
	_finish()


func _wait_seconds(seconds: float) -> void:
	for _index in range(int(seconds * 60.0)):
		await process_frame


func _capture(corridor: Node2D, label: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var rendered := root.get_texture().get_image()
	if rendered == null or rendered.is_empty():
		_check(false, "capture failed: " + label)
		return
	var path := "res://design/previews/%s.png" % label
	if rendered.save_png(ProjectSettings.globalize_path(path)) == OK:
		print("ROUTE_SHOT %s" % path)
	else:
		_check(false, "could not save " + path)


func _press_e(corridor: Node2D) -> void:
	var down := InputEventKey.new()
	down.physical_keycode = KEY_E
	down.keycode = KEY_E
	down.pressed = true
	corridor._unhandled_input(down)
	await process_frame
	var up := InputEventKey.new()
	up.physical_keycode = KEY_E
	up.keycode = KEY_E
	up.pressed = false
	corridor._unhandled_input(up)
	await process_frame


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("ROUTE_FAIL " + message)


func _finish() -> void:
	if _failures.is_empty():
		print("ROUTE_OK next=route order gate=only-at-door last=none leave=deeper visited=ordered transition=direct_walk")
		quit(0)
		return
	print("ROUTE_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)
