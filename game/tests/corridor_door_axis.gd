extends SceneTree
## 门·纵深轴门禁：每一栋楼、每一个室内区块的**每一扇门**，在开/关两态下
## 都必须对整条纵深轴（y=128..216，玩家脚底能站的全部 y）给出**一致**的答案：
##   - 关（含上锁）：整条竖轴都被挡住，不能从左边溜到右边、也不能反过来；
##   - 开：整条竖轴都能过，上下缘都要能穿过去（不是只有中线能过）。
## 另外查三件真机报告的常客：
##   ① 站在走道上下缘能不能选中门、按 E 开关（旧锚点 bug ac4ae89 的回归位）；
##   ② 关一扇门会不会把**别的门**也带上（状态串味）；
##   ③ 站在门里关门会不会把人夹住 / 把这一段堵成死墙（软锁）。
## 运行（无需渲染）：
##   .tools/Godot_v4.7-stable_win64_console.exe --headless --path . \
##     --script res://game/tests/corridor_door_axis.gd [-- region_id]
## 通过输出一行 `DOOR_AXIS_OK ...`。

const SCENE: PackedScene = preload("res://game/scenes/corridor.tscn")

## 室内区块（data/campus/school.json 里 interior 非 null 的七个）。
const REGIONS: Array[String] = [
	"main_building", "west_wing", "grandstand", "dorm", "canteen", "corner_building", "gate",
]
## 五栋楼：门 id 带楼名（EntityRegistry.door_id），主题不同，几何同一套。
const BUILDINGS: Array[String] = [
	"school", "gas_station", "hospital", "fire_station", "military_base",
]

const WALK_TOP := 128.0
const WALK_BOTTOM := 216.0
## 竖轴采样：走道上缘、下缘 + 中间均匀取点，8px 一档，比玩家碰撞体半高密。
const Y_SAMPLES: Array[float] = [128.0, 140.0, 152.0, 164.0, 176.0, 188.0, 200.0, 212.0, 216.0]
## 玩家碰撞体：14x40，形状中心在脚底上方 20px（见 game/scenes/player.gd）。
const PLAYER_SIZE := Vector2(14.0, 40.0)

var _corridor: Node2D
var _actor: Player
var _exclude: Array[RID] = []
var _failures: Array[String] = []
var _conflicts: Array[String] = []
var _only := ""
var _door_count := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if not argument.begins_with("--"):
			_only = argument
	# 几何随区块走（隔断位置不同 → 门 x 不同），先把七个区块过一遍。
	for region: String in REGIONS:
		if not _only.is_empty() and region != _only:
			continue
		if not await _probe("school", region):
			return
	# 门 id 随楼走，再按楼过一遍（几何用同一区块，验的是 id / 主题不串味）。
	if _only.is_empty():
		for building: String in BUILDINGS:
			if building == "school":
				continue
			if not await _probe(building, "main_building"):
				return
	_finish()


## 起一局 + 进指定区块，逐门检查。
func _probe(building: String, region: String) -> bool:
	var probe_start := Time.get_ticks_msec()
	RunState.current = null
	RunState.clear_saved()
	IntroFlag.reset()
	RegionState.reset()
	var run := RunState.start_new()
	run.building = building
	run.visited = [building]
	RegionState.request(region)

	_corridor = SCENE.instantiate() as Node2D
	root.add_child(_corridor)
	await process_frame
	await process_frame
	_actor = _corridor.get_node_or_null("Player") as Player
	# 这张门禁不测战斗：感染体只当画面元素（否则抓伤会把玩家锁住）。
	_corridor.disarm_enemies()
	if _actor == null:
		_check(false, "%s/%s: player missing" % [building, region])
		return false
	_check(str(_corridor.region_id()) == region,
		"%s/%s: corridor ran region %s" % [building, region, str(_corridor.region_id())])

	_exclude.clear()
	# 只排掉玩家自己：门体挂在走廊根节点下（DoorBody_*），正是要查的对象，不能排。
	_exclude.append(_actor.get_rid())

	var doors: Array = _corridor._doors
	_check(doors.size() == 2, "%s/%s: expected 2 doors, got %d" % [building, region, doors.size()])
	if doors.size() != 2:
		_corridor.queue_free()
		await process_frame
		return true

	# 门必须落在这段走道里，且两扇门不能叠在一起（否则 E 永远只选得中一扇）。
	for index: int in doors.size():
		var door: Dictionary = doors[index]
		var center := float(door["center_x"])
		_check(center >= 14.0 + PLAYER_SIZE.x and center <= 602.0 - PLAYER_SIZE.x,
			"%s/%s door%d: center x=%.1f outside the walk band" % [building, region, index, center])
		if index > 0:
			_check(absf(center - float(doors[index - 1]["center_x"])) > 2.0 * 44.0,
				"%s/%s: doors %d and %d are too close for the E prompt"
				% [building, region, index - 1, index])

	for index: int in doors.size():
		await _check_door(building, region, index)

	# 收尾：两扇门都回到开着，整段走道（含下缘）必须还能从头走到尾。
	for index: int in doors.size():
		if not bool(doors[index]["open"]):
			await _ensure_ui_clear()
			await _place(float(doors[index]["center_x"]) - 34.0, 172.0)
			await _press_e()
	var far := float(doors[doors.size() - 1]["center_x"])
	_check(await _walk_to(far + 70.0, 220, 216.0),
		"%s/%s: corridor blocked after reopening all doors" % [building, region])

	print("DOOR_AXIS_PROBE %s/%s doors=%d ms=%d"
		% [building, region, doors.size(), Time.get_ticks_msec() - probe_start])
	_corridor.queue_free()
	await process_frame
	await process_frame
	return true


## 一扇门的全套：开态竖轴 → 上下缘交互 → 关态竖轴与两侧封堵 → 开态真走 → 隔离 → 夹人。
func _check_door(building: String, region: String, index: int) -> void:
	var door: Dictionary = _corridor._doors[index]
	var center := float(door["center_x"])
	var tag := "%s/%s door%d(%s)" % [building, region, index, str(door["id"])]
	_door_count += 1

	# ① 基线：开着的门，整条竖轴都不该有碰撞。
	var open_gap := _sweep(center)
	_check(open_gap == 0, "%s: open door blocks %d/%d y samples (open must be clear)"
		% [tag, open_gap, Y_SAMPLES.size()])

	# ② 站在走道上缘按 E 关门：先看提示，再看状态。
	await _ensure_ui_clear()
	await _place(center - 34.0, WALK_TOP)
	_check(str(_corridor._door_prompt_text).contains("关门"),
		"%s: prompt at top edge should offer closing, got '%s' (nearest=%d, inspect_open=%s)"
		% [tag, str(_corridor._door_prompt_text), int(_corridor._nearest_door), str(_corridor._inspection_open)])
	await _toggle_via_input(index, tag)
	_check(not bool(door["open"]), "%s: E at top edge did not close" % tag)
	await _toggle_via_input(index, tag)
	_check(bool(door["open"]), "%s: E at top edge did not reopen" % tag)

	# ③ 站在走道下缘按 E 关门（ac4ae89 的回归位：旧锚点 y=80 在这条线上选不中）。
	await _ensure_ui_clear()
	await _place(center - 34.0, WALK_BOTTOM)
	_check(str(_corridor._door_prompt_text).contains("关门"),
		"%s: prompt at bottom edge should offer closing, got '%s' (nearest=%d, inspect_open=%s)"
		% [tag, str(_corridor._door_prompt_text), int(_corridor._nearest_door), str(_corridor._inspection_open)])
	await _toggle_via_input(index, tag)
	_check(not bool(door["open"]), "%s: E at bottom edge did not close" % tag)

	# ④ 关态：整条竖轴都必须被挡住，而且两侧都过不去。
	var closed_gap := _sweep(center)
	_check(closed_gap == 0,
		"%s: closed door leaves %d/%d y samples passable (whole depth axis must be blocked)"
		% [tag, closed_gap, Y_SAMPLES.size()])
	_check(not await _try_cross(center, 1, WALK_TOP), "%s: walked through a closed door at the top edge" % tag)
	_check(not await _try_cross(center, -1, WALK_BOTTOM), "%s: walked through a closed door at the bottom edge" % tag)
	# 关着的时候下缘也得能选中（提示在，E 在）。
	await _ensure_ui_clear()
	await _place(center - 34.0, WALK_BOTTOM)
	_check(str(_corridor._door_prompt_text).contains("开门"),
		"%s: closed prompt at bottom edge should offer opening, got '%s'" % [tag, str(_corridor._door_prompt_text)])

	# ⑤ 开态：上下缘都要能真的穿过去（真走，不是靠查询）。
	await _toggle_via_input(index, tag)
	_check(bool(door["open"]), "%s: E did not reopen at the bottom edge" % tag)
	_check(await _walk_to(center + 46.0, 220, WALK_TOP),
		"%s: open door still blocks at the top edge (x=%.1f)" % [tag, _actor.global_position.x])
	await _place(center + 60.0, WALK_BOTTOM)
	_check(await _walk_to(center - 46.0, 220, WALK_BOTTOM),
		"%s: open door still blocks at the bottom edge (x=%.1f)" % [tag, _actor.global_position.x])

	# ⑥ 状态隔离：这一扇关掉，另一扇不能被带上。
	var other := _corridor._doors[1 - index] as Dictionary
	var other_before := bool(other["open"])
	await _ensure_ui_clear()
	await _place(center - 34.0, 172.0)
	await _toggle_via_input(index, tag)
	_check(not bool(door["open"]), "%s: failed to close for the isolation check" % tag)
	_check(bool(other["open"]) == other_before, "%s: closing this door also toggled the other one" % tag)
	_check(_sweep(float(other["center_x"])) == 0, "%s: the other door reacted to this one" % tag)
	await _ensure_ui_clear()
	await _place(center - 34.0, 172.0)
	await _toggle_via_input(index, tag)
	_check(bool(door["open"]), "%s: could not reopen after the isolation check" % tag)

	# ⑦ 站在门里关门：不能把人夹死在这一格里，也不能把整段堵成死墙。
	_check(await _close_on_self(index, center),
		"%s: closing the door while standing inside trapped the player" % tag)

	print("DOOR_AXIS %s door=%s x=%.0f closed=blocked_all open=pass_all lr=1 rl=1 isolate=1 trap=1"
		% ["%s/%s" % [building, region], str(door["id"]), center])


## 竖轴扫描：返回与期望不符的采样点数（门开→不该被挡；门关→必须被挡）。
func _sweep(center: float) -> int:
	var door := _door_by_center(center)
	if door.is_empty():
		return Y_SAMPLES.size()
	var space := _corridor.get_world_2d().direct_space_state
	var bad := 0
	for y: float in Y_SAMPLES:
		var params := PhysicsShapeQueryParameters2D.new()
		var rect := RectangleShape2D.new()
		rect.size = PLAYER_SIZE
		params.shape = rect
		# 玩家形状中心在脚底上方半高：脚底 y ↔ 形状中心 y-20。
		params.transform = Transform2D(0.0, Vector2(center, y - PLAYER_SIZE.y * 0.5))
		params.collision_mask = 1
		params.collide_with_bodies = true
		params.exclude = _exclude
		var hits := space.intersect_shape(params, 16)
		var blocked := false
		for hit: Dictionary in hits:
			var collider: Object = hit.get("collider")
			if collider is Node and str((collider as Node).name).begins_with("DoorBody_"):
				blocked = true
				break
		if blocked != (not bool(door["open"])):
			bad += 1
	return bad


func _door_by_center(center: float) -> Dictionary:
	for door: Dictionary in _corridor._doors:
		if absf(float(door["center_x"]) - center) < 0.5:
			return door
	return {}


## 从一侧往另一侧走，返回「是否走过去了」。dir=1 向右、-1 向左。
func _try_cross(center: float, dir: int, y: float) -> bool:
	await _place(center - dir * 60.0, y)
	await _walk_to(center + dir * 46.0, 150, y)
	return (dir > 0 and _actor.global_position.x > center + 20.0) \
		or (dir < 0 and _actor.global_position.x < center - 20.0)


## 用真实 E 键开关门；如果 E 被容器/事件抢走了，直接调 _toggle_door 把状态扳回来，
## 并把「提示说能开门、E 却去搜柜子」记成一条冲突（手感问题，不是几何问题）。
func _toggle_via_input(index: int, tag: String) -> void:
	var target := str(_corridor._nearest_inspection_id())
	var door: Dictionary = _corridor._doors[index]
	var before := bool(door["open"])
	await _press_e()
	if bool(door["open"]) == before:
		# 状态没变：E 被别的东西吃掉了（柜子 / 区块事件 / 区块门 / 离场点）。
		_conflicts.append("%s: E was taken by '%s' instead of the door (prompt='%s')"
			% [tag, target if not target.is_empty() else "region event/gate/exit", str(_corridor._door_prompt_text)])
		_corridor._toggle_door(index)
		await physics_frame


## 站在门板正中关门，然后必须还能自己走出来（往任意一侧）。
func _close_on_self(index: int, center: float) -> bool:
	await _ensure_ui_clear()
	await _place(center, 172.0)
	_corridor._toggle_door(index)
	await physics_frame
	await physics_frame
	var door: Dictionary = _corridor._doors[index]
	if bool(door["open"]):
		return false
	# 试着走回原来那一侧（夹住了就走不动）。
	await _walk_to(center - 50.0, 120, 172.0)
	var escaped := _actor.global_position.x < center - 24.0
	if not escaped:
		await _walk_to(center + 50.0, 120, 172.0)
		escaped = _actor.global_position.x > center + 24.0
	# 恢复：门开回来。
	_corridor._toggle_door(index)
	await physics_frame
	return escaped


func _ensure_ui_clear() -> void:
	if bool(_corridor._inspection_open):
		_corridor._close_inspection()
	if bool(_corridor._inventory_open):
		_corridor._close_inventory()
	await process_frame
	await process_frame


## 真走：按真键（move_left/right + sprint），走玩家的 _physics_process 与 move_and_slide。
## 不瞬移、不改速度、不绕开 walk_bounds——门关着就是走不过去。
func _walk_to(target_x: float, budget: int, y: float) -> bool:
	var dir := signf(target_x - _actor.global_position.x)
	if dir == 0.0:
		return true
	var action := "move_right" if dir > 0.0 else "move_left"
	Input.action_press(action)
	if InputMap.has_action("sprint"):
		Input.action_press("sprint")
	var reached := false
	for _frame: int in range(budget):
		await physics_frame
		if (dir > 0.0 and _actor.global_position.x >= target_x) \
			or (dir < 0.0 and _actor.global_position.x <= target_x):
			reached = true
			break
	Input.action_release(action)
	if InputMap.has_action("sprint"):
		Input.action_release("sprint")
	# 停稳：别把余速带进下一次采样（否则「关着的门」会被惯性顶出去）。
	_actor.velocity = Vector2.ZERO
	_actor.global_position.y = y
	return reached


func _place(x: float, y: float) -> void:
	_actor.global_position = Vector2(x, y)
	_actor.velocity = Vector2.ZERO
	await process_frame
	await process_frame


func _press_e() -> void:
	var down := InputEventKey.new()
	down.physical_keycode = KEY_E
	down.keycode = KEY_E
	down.pressed = true
	_corridor._unhandled_input(down)
	await process_frame
	var up := InputEventKey.new()
	up.physical_keycode = KEY_E
	up.keycode = KEY_E
	up.pressed = false
	_corridor._unhandled_input(up)
	await process_frame
	# disabled 是 set_deferred 写的，物理查询要等它落地。
	await physics_frame
	await physics_frame


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("DOOR_AXIS_FAIL " + message)


func _finish() -> void:
	for conflict: String in _conflicts:
		print("DOOR_AXIS_CONFLICT " + conflict)
	# 门提示与 E 的实际目标不一致也是硬失败：玩家会以为开过门，实际仍被关着的碰撞体挡住。
	if _failures.is_empty() and _conflicts.is_empty():
		print("DOOR_AXIS_OK regions=%d buildings=%d doors=%d y_samples=%d closed=blocked_all open=pass_all conflicts=0"
			% [REGIONS.size(), BUILDINGS.size(), _door_count, Y_SAMPLES.size()])
		quit(0)
		return
	print("DOOR_AXIS_FAILED count=%d" % (_failures.size() + _conflicts.size()))
	for failure: String in _failures:
		print("  - " + failure)
	for conflict: String in _conflicts:
		print("  - " + conflict)
	quit(1)
