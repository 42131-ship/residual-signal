class_name TouchLayout
extends RefCounted
## 触控自定义（OPT-04 / P0-4，2026-12-09）。
##
## 为什么不是「随便拖」：手机恐怖游戏的操作区一旦允许自由拖拽，就会出现
## 「打」压在「跑」上、或者按键掉进屏幕中央的遮罩区。这里只开放两个真正影响手感的维度：
##   1) 按键大小三档（小 0.85× / 标准 1.0× / 大 1.2×）—— 手小的人与戴壳的人需求相反；
##   2) 摇杆模式（跟随 = 按下才出现 / 固定 = 左下角常驻）—— 「抓不住浮动摇杆」是差评原话。
## 位置仍然由布局算法保证「不重叠、不进中央」；开放位置属于更高的自由度，留到有玩家反馈再做。
##
## 与 MobileSupport / AudioDirector / Difficulty 共用 user://prefs.json。

const PREFS_PATH := "user://prefs.json"
const SIZES := ["小", "标准", "大"]
const SCALES := [0.85, 1.0, 1.2]
const STICK_MODES := ["follow", "fixed"]

static var test_prefs_path := PREFS_PATH

static var _prefs: Dictionary = {}
static var _prefs_loaded := false


static func _load_prefs() -> void:
	if _prefs_loaded:
		return
	_prefs_loaded = true
	_prefs = {}
	if not FileAccess.file_exists(test_prefs_path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(test_prefs_path))
	if parsed is Dictionary:
		_prefs = parsed


static func _save_prefs() -> bool:
	var file := FileAccess.open(test_prefs_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(_prefs))
	return true


static func size_tier() -> int:
	_load_prefs()
	return clampi(int(_prefs.get("touch_size", 1)), 0, SCALES.size() - 1)


static func set_size_tier(tier: int) -> bool:
	_load_prefs()
	_prefs["touch_size"] = clampi(tier, 0, SCALES.size() - 1)
	return _save_prefs()


static func size_label() -> String:
	return SIZES[size_tier()]


static func size_scale() -> float:
	return float(SCALES[size_tier()])


## 循环切换（设置页一个键走完三档，手机上没有第二组方向键可按）。
static func cycle_size() -> int:
	var next := (size_tier() + 1) % SCALES.size()
	set_size_tier(next)
	return next


static func stick_mode() -> String:
	_load_prefs()
	var mode := str(_prefs.get("touch_stick", "follow"))
	return mode if STICK_MODES.has(mode) else "follow"


static func set_stick_mode(mode: String) -> bool:
	_load_prefs()
	_prefs["touch_stick"] = mode if STICK_MODES.has(mode) else "follow"
	return _save_prefs()


static func stick_follows_touch() -> bool:
	return stick_mode() == "follow"


static func stick_label() -> String:
	return "跟随" if stick_follows_touch() else "固定"


static func toggle_stick_mode() -> String:
	set_stick_mode("fixed" if stick_follows_touch() else "follow")
	return stick_mode()


static func reset_for_test() -> void:
	_prefs = {}
	_prefs_loaded = false
