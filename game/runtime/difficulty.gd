class_name Difficulty
extends RefCounted
## 宽松模式（OPT-07 / P0-5，2026-12-09）。
##
## 为什么需要它：手游的目标人群里有一批「想看完 30 天故事、但接受不了被两只围死」的玩家。
## 同类游戏的差评里，「太难且没有退路」是复购与评分的头号杀手。
##
## 边界（写死，不开放调参）：
##   · 只放宽三件事 —— 受击无敌帧更长、感染体攻击冷却更长、追击速度略慢；
##   · 不改变伤害数字、不改敌人数量、不改搜刮成本 —— 世界的规则不变，只是给你多一点反应时间；
##   · 默认关闭，标准难度一个字节都不动（门禁断言两套参数）。
##
## 与 MobileSupport / AudioDirector 共用 user://prefs.json，静态类不依赖 autoload。

const PREFS_PATH := "user://prefs.json"
## 标准难度：与 corridor.HURT_IFRAMES / enemy.ATTACK_COOLDOWN 原值一致。
const STANDARD := {
	"iframes": 0.7,
	"enemy_cooldown": 1.2,
	"enemy_speed_scale": 1.0,
}
## 宽松：无敌帧 0.7→1.0s、攻击冷却 1.2→1.7s、追击速度 ×0.85。
## 依据：一次抓伤 0.15 体力，0.7→1.0 让「被两只贴脸」从必死变成能挤出去；
## 冷却 1.7s 比玩家挥击 0.75s 长，玩家永远有机会先手；速度 0.85 仍快于步行 24px/s。
const ASSIST := {
	"iframes": 1.0,
	"enemy_cooldown": 1.7,
	"enemy_speed_scale": 0.85,
}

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


static func assist_enabled() -> bool:
	_load_prefs()
	return bool(_prefs.get("assist_mode", false))


static func set_assist_enabled(value: bool) -> bool:
	_load_prefs()
	_prefs["assist_mode"] = value
	return _save_prefs()


## 当前生效的一整套参数（门禁直接对这套值断言，不猜调用点）。
static func profile() -> Dictionary:
	return ASSIST.duplicate() if assist_enabled() else STANDARD.duplicate()


static func iframes() -> float:
	return float(profile()["iframes"])


static func enemy_cooldown() -> float:
	return float(profile()["enemy_cooldown"])


static func enemy_speed_scale() -> float:
	return float(profile()["enemy_speed_scale"])


static func reset_for_test() -> void:
	_prefs = {}
	_prefs_loaded = false
