extends SceneTree
## 区块门禁（§4.1 第一刀）：走廊的敌人数量 / 位置 / 房间名跟着校园图的区块走。
## 覆盖：主楼 = 4 只、角楼 = 3 只，且两区块的敌人落点与房间名**必须不同**；
##       敌人都在走道内、各自拴在自己那段；HUD 写区块名；两张截图做像素差。
## 运行（要渲染）：
##   .tools\Godot_v4.7-stable_win64_console.exe --path . --fixed-fps 60 \
##     --script res://game/tests/region.gd -- REGION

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

	var main_profile := await _probe("main_building", "REGION_main_building")
	var corner_profile := await _probe("corner_building", "REGION_corner_building")
	if main_profile.is_empty() or corner_profile.is_empty():
		return _finish()

	# ① 敌人数量 = 校园图 enemy_slots
	_check(int(main_profile["enemies"]) == _slot_count("main_building"),
		"main_building must spawn %d enemies, got %d" % [_slot_count("main_building"), int(main_profile["enemies"])])
	_check(int(corner_profile["enemies"]) == _slot_count("corner_building"),
		"corner_building must spawn %d enemies, got %d"
		% [_slot_count("corner_building"), int(corner_profile["enemies"])])

	# ② 两块的落点必须不一样（这正是「五张换皮」要修的东西）
	var main_points: Array = main_profile["points"]
	var corner_points: Array = corner_profile["points"]
	_check(str(main_points) != str(corner_points),
		"the two regions must not place enemies at the same spots: %s" % str(main_points))

	# ③ 房间名跟着区块走
	_check(str(main_profile["labels"]) != str(corner_profile["labels"]),
		"room labels must differ per region: %s vs %s" % [str(main_profile["labels"]), str(corner_profile["labels"])])

	# ③.5 家具也必须不一样：两区块可见道具集合不能相等（这是「换皮」的机器口径）
	_check(str(main_profile["props"]) != str(corner_profile["props"]),
		"visible props must differ per region: %s vs %s"
		% [str(main_profile["props"]), str(corner_profile["props"])])
	_check((main_profile["props"] as Array).size() > 0 and (corner_profile["props"] as Array).size() > 0,
		"both regions must keep some props")
	# ③.6 同一件家具在两块的**摆位**也得不一样（prop_layout 的验收）
	_check(str(main_profile["layout"]) != str(corner_profile["layout"]),
		"prop placement must differ per region: %s vs %s"
		% [str(main_profile["layout"]), str(corner_profile["layout"])])
	# ③.7 结构也要不一样：隔断位置不同（门厅宽/走道长）+ 楼梯间只在角楼
	_check(str(main_profile["partitions"]) != str(corner_profile["partitions"]),
		"room structure must differ per region: %s vs %s"
		% [str(main_profile["partitions"]), str(corner_profile["partitions"])])
	_check(bool(corner_profile["stairwell"]) and not bool(main_profile["stairwell"]),
		"the stairwell belongs to the corner building only")

	# ④ 截图必须真的不一样（换皮检查的机器口径）。
	# 门槛 200：同一条走廊的「同一张脸」大约差 20 以内；两块换掉 4~5 件家具 + 房间名后差 ~300。
	# 道具集合的差异由 ③.5 精确断言，这里只防「两个区块拍出来一模一样」。
	var diff := _pixel_diff("res://design/previews/REGION_main_building.png",
		"res://design/previews/REGION_corner_building.png")
	_check(diff > 200, "the two regions must look different on screen, diff=%d px" % diff)
	_finish()


## 进一次走廊：设区块 → 实例化 → 取敌人/房间名/HUD → 截图 → 释放。
func _probe(region_id: String, shot: String) -> Dictionary:
	RunState.current = null
	RunState.clear_saved()
	IntroFlag.reset()
	RegionState.request(region_id)
	var corridor := SCENE.instantiate() as Node2D
	root.add_child(corridor)
	await process_frame
	await process_frame

	_check(str(corridor.region_id()) == region_id,
		"corridor must run the requested region %s, got %s" % [region_id, str(corridor.region_id())])
	_check(RegionState.pending().is_empty(), "the region request must be consumed once")

	var enemies: Array = corridor._enemies
	var points: Array[Vector2] = []
	for enemy: Enemy in enemies:
		if enemy == null or not is_instance_valid(enemy):
			continue
		points.append(enemy.global_position.round())
		# 都在走道里，而且被拴在自己那一段
		_check(enemy.global_position.y >= 128.0 - 0.5 and enemy.global_position.y <= 216.0 + 0.5,
			"%s: enemy outside the walk band (y=%.1f)" % [region_id, enemy.global_position.y])
		_check(enemy.leash.size.x > 0.0, "%s: enemy has no leash" % region_id)

	var labels: Array[String] = []
	for index in range(3):
		labels.append(str(corridor._room_label(index)))
	# 可见道具清单 + 摆位：被区块藏掉的不算（家具差异靠它证明，不靠镜头取景）
	var visible_props: Array[String] = []
	var prop_layout: Array[String] = []
	var props_root := corridor.get_node_or_null("Props")
	if props_root != null:
		for child: Node in props_root.get_children():
			var sprite := child as Sprite2D
			if sprite != null and sprite.visible:
				visible_props.append(str(sprite.name))
				prop_layout.append("%s@%d" % [str(sprite.name), int(sprite.position.x)])
	visible_props.sort()
	prop_layout.sort()
	# 结构：隔断格子 + 楼梯间
	var partitions: Array = (corridor._partitions as Array).duplicate()
	var stairwell := corridor.get_node_or_null("World/Stairwell") != null
	var hud := str(corridor._hud_line())
	var region_label := str((corridor._region as Dictionary).get("label", ""))
	_check(hud.contains(region_label),
		"%s: HUD must name the region (%s), got %s" % [region_id, region_label, hud])

	# 截图零：刚进门的地名过场（黑场 + 区块名），然后等它淡完再拍房间
	await _capture("REGION_%s_title" % region_id)
	await _wait_seconds(1.4)

	# 截图一：把镜头放到 A/B 交界（家具差异在这儿最明显：课桌/班级牌 vs 饮水机/广播）
	corridor.set_lights_out(false)
	corridor._threat_woken = true
	corridor.disarm_enemies()
	var player: Player = corridor._player
	player.global_position = Vector2(150.0, 168.0)
	player.velocity = Vector2.ZERO
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	_save_shot(shot)

	# 截图二：推到 C 区（感染体落点差异）
	player.global_position = Vector2(430.0, 168.0)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	_save_shot(shot + "_deep")

	corridor.queue_free()
	await process_frame
	return {
		"enemies": enemies.size(),
		"points": points,
		"labels": labels,
		"props": visible_props,
		"layout": prop_layout,
		"partitions": partitions,
		"stairwell": stairwell,
	}


func _wait_seconds(seconds: float) -> void:
	for _index in range(int(seconds * 60.0)):
		await process_frame


func _capture(label: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var rendered := root.get_texture().get_image()
	if rendered == null or rendered.is_empty():
		_check(false, "capture failed: " + label)
		return
	var path := "res://design/previews/%s.png" % label
	if rendered.save_png(ProjectSettings.globalize_path(path)) == OK:
		print("REGION_SHOT %s" % path)
	else:
		_check(false, "could not save " + path)


func _save_shot(label: String) -> void:
	var rendered := root.get_texture().get_image()
	if rendered == null or rendered.is_empty():
		_check(false, "capture failed: " + label)
		return
	var path := "res://design/previews/%s.png" % label
	if rendered.save_png(ProjectSettings.globalize_path(path)) == OK:
		print("REGION_SHOT %s" % path)
	else:
		_check(false, "could not save " + path)


func _slot_count(region_id: String) -> int:
	for row: Variant in _campus.get("enemy_slots", []):
		if row is Dictionary and str((row as Dictionary).get("region", "")) == region_id:
			return int((row as Dictionary).get("count", 0))
	return -1


## 两张图的像素差（同一尺寸，逐像素比亮度差 > 8 记一个）。
func _pixel_diff(path_a: String, path_b: String) -> int:
	var a := Image.load_from_file(ProjectSettings.globalize_path(path_a))
	var b := Image.load_from_file(ProjectSettings.globalize_path(path_b))
	if a == null or b == null or a.get_size() != b.get_size():
		return 0
	var diff := 0
	var width := a.get_width()
	var height := a.get_height()
	for y in range(0, height, 2):
		for x in range(0, width, 2):
			var la := a.get_pixel(x, y).get_luminance()
			var lb := b.get_pixel(x, y).get_luminance()
			if absf(la - lb) > 0.03:
				diff += 1
	return diff


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("REGION_FAIL " + message)


func _finish() -> void:
	if _failures.is_empty():
		print("REGION_OK main=4 corner=3 spots=differ labels=differ hud=named shots=differ")
		quit(0)
		return
	print("REGION_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)
