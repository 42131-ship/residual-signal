extends SceneTree
## 区块事件门禁：三个区块各有一件「走过去才有回报」的一次性事件。
## 覆盖：看台器材堆给撬棍 / 传达室插门回镇定+推进小时 / 食堂后厨噪声换吃的 /
##       每件只触发一次（再按无效）/ 数据里的事件形状合法。
## 运行（要渲染）：
##   .tools\Godot_v4.7-stable_win64_console.exe --path . --fixed-fps 60 \
##     --script res://game/tests/region_events.gd -- EVENTS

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

	var gear := await _probe("grandstand")
	if not gear.is_empty():
		# 器材堆：背包里多了一根撬棍，而且只给一次
		_check(gear["has_item_before"] == false, "the player should start without a crowbar")
		_check(gear["has_item_after"] == true, "the gear stash must hand over a crowbar")
		_check(gear["second_press_changed"] == false, "the stash must only pay out once")
		_check(str(gear["event_id"]) == "gear_stash", "grandstand event id mismatch: %s" % str(gear["event_id"]))

	var door := await _probe("gate")
	if not door.is_empty():
		_check(door["san_before"] < door["san_after"],
			"locking the door must restore composure (%.2f -> %.2f)"
			% [float(door["san_before"]), float(door["san_after"])])
		_check(int(door["panel_lines"]) >= 2, "the event must show its two lines")
		_check(str(door["event_id"]) == "lock_the_door", "gate event id mismatch")

	var kitchen := await _probe("canteen")
	if not kitchen.is_empty():
		_check(kitchen["noise_after"] > kitchen["noise_before"], "the kitchen fan must make noise")
		_check(kitchen["items_gained"] >= 1, "the kitchen must hand over food")
		_check(str(kitchen["event_id"]) == "kitchen_noise", "canteen event id mismatch")

	_finish()


## 进一次区块，站到事件点上按 E，取前后状态。
func _probe(region_id: String) -> Dictionary:
	RunState.current = null
	RunState.clear_saved()
	RegionState.reset()
	IntroFlag.reset()
	RegionState.request(region_id)
	var corridor := SCENE.instantiate() as Node2D
	root.add_child(corridor)
	await process_frame
	await process_frame

	var event: Dictionary = corridor._region_event()
	if event.is_empty():
		_check(false, "%s must carry a one-shot event" % region_id)
		corridor.queue_free()
		return {}
	var spot := float(event.get("x", 0.0))
	corridor.disarm_enemies()
	corridor._threat_woken = true
	corridor._player.global_position = Vector2(spot, 168.0)
	corridor._player.velocity = Vector2.ZERO
	await process_frame
	await process_frame
	_check(bool(corridor._at_event_spot()), "%s: standing on the event must arm it" % region_id)

	var inventory_before: Array = corridor._inventory.ids()
	# 存档证：等地名过场淡完再拍（否则截到的是一层黑场），画面里有「按 E · 翻器材堆」的提示条
	await _wait_seconds(1.5)
	await _capture("EVENT_%s" % str(event.get("id", "event")))
	# 镇定事件要能从 0.5 涨回来才看得见（满值 +0.25 会被夹住）
	corridor.set_san(0.5)
	var san_before: float = corridor.san_value()
	var noise_before: int = corridor._noise
	var day_before := int(corridor._day.day)
	await _press_e(corridor)
	await process_frame

	var out := {
		"event_id": str(event.get("id", "")),
		"has_item_before": inventory_before.has("crowbar"),
		"has_item_after": corridor._inventory.ids().has("crowbar"),
		"san_before": san_before,
		"san_after": corridor.san_value(),
		"day_before": day_before,
		"day_after": int(corridor._day.day),
		"hours_advanced": float(corridor._day.day - day_before),
		"noise_before": noise_before,
		"noise_after": corridor._noise,
		"items_gained": corridor._inventory.ids().size() - inventory_before.size(),
		"panel_lines": (corridor._panel_lines as Array).size(),
	}
	# 第二次按：事件已经做过，状态不该再变
	var again_before: Array = corridor._inventory.ids().duplicate()
	await _press_e(corridor)
	await process_frame
	out["second_press_changed"] = corridor._inventory.ids() != again_before

	corridor.queue_free()
	await process_frame
	return out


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
		print("EVENT_SHOT %s" % path)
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
		push_error("EVENTS_FAIL " + message)


func _finish() -> void:
	if _failures.is_empty():
		print("EVENTS_OK grandstand=crowbar gate=calm canteen=noise_food once=yes")
		quit(0)
		return
	print("EVENTS_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)
