extends SceneTree
## audio 门禁（P0-3 / OPT-03，headless）：
##   - 6 个真资产在位，全部单声道 / 22050Hz / 16bit（双声道会让 pan 失效）
##   - 目录契约：无 music / ambience_loop；direction_cue 必须 pan=true 且有 elevation/distance_tier
##   - 方位：左 -1、右 +1、正前 0；身体反馈音（pan=false）永远不偏
##   - 距离：near/mid/far 三档按半径切换，音量单调递减
##   - 楼层：level > up > down 的低通截止（楼下先撞地板）
##   - 静音开关：关掉后 play 返回 false 且 cue 标记 suppressed；重开恢复
## 运行：.tools/Godot_v4.7-stable_win64_console.exe --headless --path . \
##   --script res://game/tests/audio.gd -- AUDIO

const PREFS := "user://prefs_audio_test.json"
const ASSETS := {
	"sfx_footstep_01": "art/generated_candidates/audio/sfx_footstep_01.wav",
	"sfx_snarl_01": "art/generated_candidates/audio/sfx_snarl_01.wav",
	"sfx_door_01": "art/generated_candidates/audio/sfx_door_01.wav",
	"sfx_search_01": "art/generated_candidates/audio/sfx_search_01.wav",
	"sfx_hit_01": "art/generated_candidates/audio/sfx_hit_01.wav",
	"sfx_ambient_01": "art/generated_candidates/audio/sfx_ambient_01.wav",
}

var _failures: Array[String] = []
var _sink: Array[Dictionary] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_cleanup()
	AudioDirector.reset_for_test()
	AudioDirector.test_prefs_path = PREFS
	AudioDirector.test_sink = func(cue: Dictionary) -> void: _sink.append(cue)

	# ① 资产：在位 + 单声道
	var mono := 0
	for key: String in ASSETS:
		var path: String = ASSETS[key]
		if not FileAccess.file_exists("res://" + path):
			_failures.append("资产缺失：" + path)
			continue
		var info := _wav_info("res://" + path)
		_check(int(info.get("channels", 0)) == 1, "%s 必须单声道，实际 %d" % [key, int(info.get("channels", 0))])
		_check(int(info.get("rate", 0)) == 22050, "%s 采样率应为 22050" % key)
		_check(int(info.get("bits", 0)) == 16, "%s 位深应为 16" % key)
		_check(float(info.get("seconds", 0.0)) > 0.1, "%s 时长异常" % key)
		if int(info.get("channels", 0)) == 1:
			mono += 1
	_check(mono == ASSETS.size(), "6 个资产必须全部单声道，实际 %d" % mono)

	# ② 目录契约
	var catalog := AudioDirector.events()
	_check(catalog.size() >= 20, "声音目录事件过少：%d" % catalog.size())
	_check(AudioDirector.ready_asset_count() >= ASSETS.size(),
		"ready 资产不足：%d" % AudioDirector.ready_asset_count())
	for id: String in catalog:
		var entry: Dictionary = catalog[id]
		var category := str(entry.get("category", ""))
		_check(category != "music" and category != "ambience_loop",
			"%s 的类目 %s 被 DEC-audio 禁止" % [id, category])
		if category == "direction_cue":
			_check(bool(entry.get("pan", false)), "%s direction_cue 必须 pan=true" % id)
			_check(str(entry.get("elevation", "")) in ["up", "level", "down"], "%s elevation 非法" % id)
			_check(str(entry.get("distance_tier", "")) in ["near", "mid", "far"], "%s distance_tier 非法" % id)

	# ③ 方位：左右对称，正前居中
	var origin := Vector2(100, 100)
	var left := AudioDirector.solve("noise.door_creak", origin + Vector2(-96, 0), origin)
	var right := AudioDirector.solve("noise.door_creak", origin + Vector2(96, 0), origin)
	var center := AudioDirector.solve("noise.door_creak", origin, origin)
	_check(is_equal_approx(float(left.get("pan", 0.0)), -1.0), "左侧应 pan=-1，实际 %.2f" % float(left.get("pan", 0.0)))
	_check(is_equal_approx(float(right.get("pan", 0.0)), 1.0), "右侧应 pan=+1，实际 %.2f" % float(right.get("pan", 0.0)))
	_check(is_equal_approx(float(center.get("pan", 1.0)), 0.0), "正前应 pan=0")
	var near_edge := AudioDirector.solve("noise.door_creak", origin + Vector2(-48, 0), origin)
	_check(float(near_edge.get("pan", 0.0)) < 0.0 and float(near_edge.get("pan", 0.0)) > -1.0,
		"半程应落在 (-1, 0) 之间")
	var body := AudioDirector.solve("feedback.death_hit", origin + Vector2(96, 0), origin)
	_check(is_equal_approx(float(body.get("pan", 1.0)), 0.0), "pan=false 的身体音不应有方位")

	# ④ 距离三档 + 音量单调
	_check(AudioDirector.distance_tier_for(20.0) == "near", "20px 应为 near")
	_check(AudioDirector.distance_tier_for(100.0) == "mid", "100px 应为 mid")
	_check(AudioDirector.distance_tier_for(300.0) == "far", "300px 应为 far")
	var d_near := AudioDirector.solve("noise.door_creak", origin + Vector2(20, 0), origin)
	var d_mid := AudioDirector.solve("noise.door_creak", origin + Vector2(100, 0), origin)
	var d_far := AudioDirector.solve("noise.door_creak", origin + Vector2(300, 0), origin)
	_check(str(d_near.get("distance_tier", "")) == "near", "近处档位错")
	_check(str(d_mid.get("distance_tier", "")) == "mid", "中距档位错")
	_check(str(d_far.get("distance_tier", "")) == "far", "远处档位错")
	_check(float(d_near["volume_db"]) > float(d_mid["volume_db"]), "near 必须比 mid 响")
	_check(float(d_mid["volume_db"]) > float(d_far["volume_db"]), "mid 必须比 far 响")

	# ⑤ 楼层：靠闷度区分，不靠音量
	var up := AudioDirector.solve("noise.footsteps_upstairs", origin, origin)
	var level := AudioDirector.solve("noise.door_creak", origin, origin)
	var down := AudioDirector.solve("noise.footsteps_below", origin, origin)
	_check(str(up.get("elevation", "")) == "up", "楼上事件 elevation 应为 up")
	_check(str(down.get("elevation", "")) == "down", "楼下事件 elevation 应为 down")
	_check(float(level["lowpass_hz"]) > float(up["lowpass_hz"]), "楼上应比平层更闷")
	_check(float(up["lowpass_hz"]) > float(down["lowpass_hz"]), "楼下应比楼上更闷")

	# ⑥ 静音开关
	_check(not AudioDirector.muted(), "默认不应静音")
	_sink.clear()
	_check(AudioDirector.play("noise.door_creak", origin + Vector2(40, 0), origin), "未静音时应发声")
	_check(_sink.size() == 1, "未静音时 sink 应收到 1 条，实际 %d" % _sink.size())
	_check(AudioDirector.set_muted(true), "设置静音应落盘")
	_sink.clear()
	_check(not AudioDirector.play("noise.door_creak", origin, origin), "静音后不应发声")
	_check(_sink.is_empty(), "静音后 sink 不应收到 cue")
	_check(bool(AudioDirector.last_cue.get("suppressed", false)), "静音时 cue 应标记 suppressed")
	AudioDirector.reset_for_test()
	AudioDirector.test_prefs_path = PREFS
	_check(AudioDirector.muted(), "静音开关必须持久化（重新读盘后仍静音）")
	_check(AudioDirector.set_muted(false), "恢复声音应落盘")
	_check(not AudioDirector.muted(), "恢复后不应静音")

	_cleanup()
	if _failures.is_empty():
		print("AUDIO_OK events=%d ready=%d assets=%d mono=%d pan=ok tiers=near>mid>far elevation=ok mute=ok" % [
			catalog.size(), AudioDirector.ready_asset_count(), ASSETS.size(), mono])
		quit(0)
		return
	print("AUDIO_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)


## 只读 WAV 头：channels 在 offset 22，采样率 24，位深 34（标准 PCM）。
func _wav_info(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var head := file.get_buffer(44)
	file.close()
	if head.size() < 44:
		return {}
	var channels := int(head[22]) | (int(head[23]) << 8)
	var rate := int(head[24]) | (int(head[25]) << 8) | (int(head[26]) << 16) | (int(head[27]) << 24)
	var bits := int(head[34]) | (int(head[35]) << 8)
	var bytes := int(head[40]) | (int(head[41]) << 8) | (int(head[42]) << 16) | (int(head[43]) << 24)
	var seconds := float(bytes) / float(maxi(1, rate * maxi(1, channels) * maxi(1, bits / 8)))
	return {"channels": channels, "rate": rate, "bits": bits, "seconds": seconds}


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("AUDIO_FAIL " + message)


func _cleanup() -> void:
	if FileAccess.file_exists(PREFS):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PREFS))
