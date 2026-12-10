extends SceneTree
## 每日目标门禁：推荐可达楼、HUD 短目标、旅行图高亮，以及日结的目标完成/未达与指标变化。
## 只推荐、不替玩家决定；目标必须经 can_travel 过滤（够燃料/有行动/有路线）。
## 运行（要渲染，抓一张旅行图）：
##   .tools/Godot_v4.7.2-stable_win64_console.exe --path . --fixed-fps 60 \
##     --script res://game/tests/daily_goal.gd -- GOAL

const SCENE: PackedScene = preload("res://game/scenes/corridor.tscn")

var _corridor: Node2D
var _prefix := "GOAL"
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("GOAL"):
			_prefix = argument
	_corridor = SCENE.instantiate() as Node2D
	root.add_child(_corridor)
	# 这张门禁不测战斗，让感染体只当画面元素。
	_corridor.disarm_enemies()
	await process_frame
	await process_frame

	# ① 新局在学校、燃料 0 → 燃料见底最优先补燃料 → 加油站（学校直达、不要燃料）。
	_corridor._current_building = "school"
	_corridor._fuel = 0
	_corridor._health = 1.0
	_corridor._set_supplies(0.8)
	var goal: Dictionary = _corridor._daily_goal()
	_check(str(goal.get("target")) == "gas_station", "fuel=0 at school must recommend gas_station, got %s" % str(goal.get("target")))
	_check(str(goal.get("reason")).contains("燃料"), "fuel goal reason should mention fuel")
	_corridor._refresh_hud_stats()
	_check(str(_corridor._goal_hud_text).contains("加油站"), "idle HUD must show the short daily goal, got %s" % _corridor._goal_hud_text)

	# ② 燃料充足、健康满、物资足 → 兜底囤燃料，仍是加油站。
	_corridor._fuel = 3
	goal = _corridor._daily_goal()
	_check(str(goal.get("target")) == "gas_station", "well-stocked at school should fall back to gas_station, got %s" % str(goal.get("target")))

	# ③ 在加油站、健康低、燃料足、物资足 → 医院找药（加油站可达医院）。
	_corridor._current_building = "gas_station"
	_corridor._fuel = 3
	_corridor._health = 0.4
	_corridor._set_supplies(0.8)
	goal = _corridor._daily_goal()
	_check(str(goal.get("target")) == "hospital", "low health at gas_station must recommend hospital, got %s" % str(goal.get("target")))
	_check(str(goal.get("reason")).contains("治伤"), "hospital reason should mention healing, got %s" % str(goal.get("reason")))

	# ④ 在加油站、物资见底、健康满、燃料足 → 回学校搜补给。
	_corridor._health = 1.0
	_corridor._set_supplies(0.2)
	goal = _corridor._daily_goal()
	_check(str(goal.get("target")) == "school", "low supplies at gas_station must recommend school, got %s" % str(goal.get("target")))

	# ⑤ 在医院、燃料 0 → 邻居全要燃料，今天哪也去不了 → target 空（不硬推一个去不了的楼）。
	_corridor._current_building = "hospital"
	_corridor._fuel = 0
	_corridor._set_supplies(0.8)
	_corridor._health = 1.0
	goal = _corridor._daily_goal()
	_check(str(goal.get("target")) == "", "hospital with fuel=0 must have no reachable goal, got %s" % str(goal.get("target")))

	# ⑥ 旅行图：回学校开图，推荐行 + 推荐标记已生成；清空目标后一个标记都不留。
	_corridor._current_building = "school"
	_corridor._fuel = 0
	_corridor._open_travel_map()
	await process_frame
	var map: Node2D = _corridor._map
	_check(map != null, "travel map must open")
	if map != null:
		_check(str(map.goal_target()) == "gas_station", "map must carry the recommended target, got %s" % str(map.goal_target()))
		_check(map.goal_marker_count() > 0, "map must draw the goal label/marker")
		await _capture("%s_map" % _prefix)
		map.set_goal({"target": "", "label": "", "reason": ""})
		_check(map.goal_marker_count() == 0, "empty goal must draw nothing")
	_corridor._close_travel_map()

	# ⑦ 目标未达：今天推荐加油站，却去了消防站；第二行必须保留目的地并写明未达和燃料基线。
	_corridor._current_building = "school"
	_corridor._fuel = 0
	_corridor._health = 1.0
	_corridor._set_supplies(0.8)
	_corridor._run.actions_left = 1
	_corridor._depart_to("fire_station")
	await process_frame
	await process_frame
	_check(_corridor._panel_lines.size() > 1 and str(_corridor._panel_lines[1]).contains("目标未达·加油站"),
		"choosing another building must mark the goal missed, got %s" % str(_corridor._panel_lines))
	_check(str(_corridor._panel_lines[1]).contains("燃料 0→0"), "missed goal must show the fuel baseline/result")

	# ⑧ 目标完成：回学校后按推荐去加油站；燃料 0→1 直接出现在可见的第二行。
	_corridor._current_building = "school"
	_corridor._fuel = 0
	_corridor._health = 1.0
	_corridor._set_supplies(0.8)
	_corridor._run.actions_left = 1
	_corridor._depart_to("gas_station")
	await process_frame
	await process_frame
	_check(_corridor._fuel == 1, "gas_station arrival must refill fuel to 1")
	_check(_corridor._panel_lines.size() > 1 and str(_corridor._panel_lines[1]).contains("目标完成 燃料 0→1"),
		"visible settlement line must report goal completion and fuel 0→1, got %s" % str(_corridor._panel_lines))
	await _capture("%s_settlement" % _prefix)

	_finish()


func _capture(label: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image != null:
		image.save_png(ProjectSettings.globalize_path("res://design/previews/%s.png" % label))
		print("GOAL_SHOT res://design/previews/%s.png" % label)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("GOAL_FAIL " + message)


func _finish() -> void:
	if _failures.is_empty():
		print("DAILY_GOAL_OK fuel=gas_station health=hospital supplies=school unreachable=empty map=goal_marker hud=short completion=shown missed=shown")
		quit(0)
		return
	print("DAILY_GOAL_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)
