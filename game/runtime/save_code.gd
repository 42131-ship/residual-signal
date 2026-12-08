class_name SaveCode
extends RefCounted
## 离线存档码（OPT-06 / P0-5，2026-12-09）。
##
## 为什么是「码」而不是云存档：云存档要 ICP / 防沉迷 / 服务器成本，还会把离线单机
## 变成需要联网的产品。障碍只有两个 —— 换机、清数据 —— 一段可复制的文本就够了。
##
## 格式（一行，方便微信/备忘录传递）：
##   RS1-<CRC32 十六进制 8 位>-<Base64(UTF-8 JSON)>
## 校验位放在最前面：复制少一截、多了换行、被聊天软件加空格，都能在解码时直接拒掉，
## 而不是解析出一份半截存档把玩家的一局静默覆盖。
##
## 注意：这里只做编解码，**不碰磁盘**。写入仍走 SaveStore 的三槽原子写。

const PREFIX := "RS1"
## 防呆：一段正常存档码约 4–12K 字符；超过这个量级多半是粘错了别的东西。
const MAX_CODE_LENGTH := 200_000


static func encode(payload: Dictionary) -> String:
	var text := JSON.stringify(payload)
	var bytes := text.to_utf8_buffer()
	return "%s-%08X-%s" % [PREFIX, crc32(bytes), Marshalls.raw_to_base64(bytes)]


## 返回 {"ok": true, "payload": Dictionary, "size": int} 或 {"ok": false, "error": String}。
static func decode(code: String) -> Dictionary:
	var clean := code.strip_edges().replace("\n", "").replace("\r", "").replace("\t", "").replace(" ", "")
	if clean.is_empty():
		return _fail("存档码是空的")
	if clean.length() > MAX_CODE_LENGTH:
		return _fail("存档码过长（%d 字符），可能粘错了内容" % clean.length())
	if not clean.begins_with(PREFIX + "-"):
		return _fail("这不是残余信号的存档码")
	var rest := clean.substr(PREFIX.length() + 1)
	if rest.length() < 10:
		return _fail("存档码不完整")
	if rest[8] != "-":
		return _fail("存档码结构损坏（校验段）")
	var crc_text := rest.substr(0, 8).to_upper()
	var body := rest.substr(9)
	var bytes := Marshalls.base64_to_raw(body)
	if bytes.is_empty():
		return _fail("存档码内容为空")
	var actual := "%08X" % crc32(bytes)
	if crc_text != actual:
		return _fail("校验失败：可能只复制了一部分")
	var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	if not SaveStore.is_save_dict(parsed):
		return _fail("这段码里没有一局存档")
	return {"ok": true, "payload": parsed as Dictionary, "size": clean.length()}


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "error": reason}


## 标准 CRC32（IEEE 802.3，多项式 0xEDB88320）。与 zip/png 同款，便于外部核对。
static func crc32(bytes: PackedByteArray) -> int:
	var crc := 0xFFFFFFFF
	for byte in bytes:
		crc ^= int(byte)
		for _bit in range(8):
			if crc & 1:
				crc = (crc >> 1) ^ 0xEDB88320
			else:
				crc >>= 1
	return crc ^ 0xFFFFFFFF
