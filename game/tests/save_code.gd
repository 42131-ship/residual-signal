extends SceneTree
## 存档码门禁（OPT-06 / P0-5，headless）：编解码往返、损坏拒收、不误伤正常存档。
##   - 正常存档：encode → decode 字段完全一致（含中文/浮点/数组/嵌套）
##   - 换行 / 空格 / 手机输入法加的空格：仍能解出（玩家从聊天软件粘回来是常态）
##   - 少一截 / 改一位 / 空格码 / 别的 JSON / 前缀不对：一律拒收且给理由
##   - 输出带 CRC32，与外部工具可核对（同一份数据两次编码必须完全相同）
## 运行：.tools/Godot_v4.7-stable_win64_console.exe --headless --path . \
##   --script res://game/tests/save_code.gd -- SAVECODE

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# ① 往返：拿一局真实结构的样本（v3 字段 + 中文 + 嵌套）
	var payload := {
		"schema": "run-state.v3",
		"day": 7,
		"sediment": 3,
		"building": "gas_station",
		"supplies": 0.42,
		"health": 0.73,
		"inventory": ["bandage", "crowbar", "canned_food"],
		"loot_remaining": {"school:first_aid": ["bandage", "pills"]},
		"door_states": [{"id": "school:main_building:door_1", "open": true, "locked": false}],
		"note": "换机后带回来的存档 · 中文与标点",
	}
	var code := SaveCode.encode(payload)
	# JSON 往返后数字会变成浮点；比较基准也用「过一次 JSON」的版本，避免 int/float 假红。
	var expected: Variant = JSON.parse_string(JSON.stringify(payload))
	_check(code.begins_with("RS1-"), "存档码必须以 RS1- 开头")
	_check(code.length() > 40, "存档码长度异常：%d" % code.length())
	var decoded := SaveCode.decode(code)
	_check(bool(decoded.get("ok", false)), "正常存档码必须能解出：" + str(decoded.get("error", "")))
	if bool(decoded.get("ok", false)):
		_check(decoded["payload"] == expected, "往返后内容必须完全一致")
	_check(SaveCode.encode(payload) == code, "同一份数据两次编码必须相同（确定性）")

	# ② 人类粘贴：换行 / 空格 / 制表符
	var messy := "  " + code.substr(0, 30) + "\n" + code.substr(30, 40) + "\r\n  " + code.substr(70) + "\t "
	var clean := SaveCode.decode(messy)
	_check(bool(clean.get("ok", false)), "带换行/空格的存档码应能解出：" + str(clean.get("error", "")))
	if bool(clean.get("ok", false)):
		_check(clean["payload"] == expected, "带空白往返后内容必须一致")

	# ③ 损坏：截断 / 改一位 / 空 / 前缀错 / 非存档 JSON
	var truncated := SaveCode.decode(code.substr(0, code.length() - 12))
	_check(not bool(truncated.get("ok", true)), "截断的存档码必须拒收")
	_check(not str(truncated.get("error", "")).is_empty(), "拒收必须给理由")

	var flipped_index := code.length() - 6
	var flipped_char := "A" if code[flipped_index] != "A" else "B"
	var flipped := code.substr(0, flipped_index) + flipped_char + code.substr(flipped_index + 1)
	var bad := SaveCode.decode(flipped)
	_check(not bool(bad.get("ok", true)), "改过一位的存档码必须被 CRC32 拒收")

	_check(not bool(SaveCode.decode("").get("ok", true)), "空串必须拒收")
	_check(not bool(SaveCode.decode("   \n ").get("ok", true)), "全空白必须拒收")
	_check(not bool(SaveCode.decode("RS2-1234ABCD-" + code.substr(13)).get("ok", true)), "前缀不对必须拒收")

	# 注意：空 schema 是合法的 v0 老档（SaveStore.ACCEPT_SCHEMAS 明确收），
	# 所以「不是存档」要用一个明确错误的 schema 来测。
	var not_save := SaveCode.encode({"schema": "not-a-save", "hello": "world"})
	_check(not bool(SaveCode.decode(not_save).get("ok", true)), "schema 不对的 JSON 必须拒收")

	var garbage := SaveCode.decode("这不是存档码")
	_check(not bool(garbage.get("ok", true)), "随手输入必须拒收")

	# ④ 大存档（30 天满背包）仍能往返
	var big := payload.duplicate(true)
	var bag: Array = []
	for index in range(400):
		bag.append("item_%03d" % index)
	big["inventory"] = bag
	var leftovers := {}
	for index in range(120):
		leftovers["school:locker_%03d" % index] = ["bandage"]
	big["loot_remaining"] = leftovers
	var big_code := SaveCode.encode(big)
	var big_decoded := SaveCode.decode(big_code)
	var big_expected: Variant = JSON.parse_string(JSON.stringify(big))
	_check(bool(big_decoded.get("ok", false)), "大存档必须能往返")
	if bool(big_decoded.get("ok", false)):
		_check(big_decoded["payload"] == big_expected, "大存档往返内容必须一致")

	if _failures.is_empty():
		print("SAVE_CODE_OK roundtrip=yes messy=accepted corrupt=rejected code_len=%d big_len=%d" % [
			code.length(), big_code.length()])
		quit(0)
		return
	print("SAVE_CODE_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("SAVE_CODE_FAIL " + message)
