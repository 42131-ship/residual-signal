class_name AudioDirector
extends RefCounted

## 声音定位播放层（OPT-03 / P0-3，2026-12-09）。
##
## DEC-20261122-audio 的契约：所有音效必须可定位 —— 单声道素材 + pan（左右）
## + elevation（up/level/down）+ distance_tier（near/mid/far）。三档一套，缺一不可。
##
## 为什么不是 autoload：`--script` 门禁里 autoload 不保证存在，静态类永不缺席
## （与 MobileSupport 同一套路）。场景 `_ready()` 里调 `AudioDirector.attach(self)`
## 才会真的出声；没 attach 时只记账（headless / 门禁 / 单元测试都用这条）。
##
## 计算与播放分开：
##   · `solve()` 是纯函数 —— 左右、远近、楼层全部可断言，不碰音频硬件；
##   · `play()` 才落到 AudioStreamPlayer2D 池（2D 引擎自己算衰减，不重复打折）。

const CATALOG_PATH := "res://data/audio/sounds.json"
const PREFS_PATH := "user://prefs.json"
const POOL_SIZE := 6

## 左右：走廊原生 384 宽，96px 就够从「正前」推到「贴耳边」。
const PAN_RANGE := 96.0
## 远近三档的半径（像素）。> MID_MAX 一律算 far。
const NEAR_MAX := 64.0
const MID_MAX := 160.0
## 三档基础音量（dB）。far 仍要能听见——它是导航信息，不是背景音。
const TIER_DB := {"near": -3.0, "mid": -12.0, "far": -22.0}
## 楼层：上/下不是靠音量区分，是靠闷度（低通）。楼下的声音先撞地板。
const ELEVATION_LOWPASS := {"up": 6000.0, "level": 8000.0, "down": 3500.0}
const ELEVATION_DB := {"up": -2.0, "level": 0.0, "down": -3.0}

static var test_prefs_path := PREFS_PATH
static var test_sink: Callable          # 门禁：接住 cue 字典，不碰音频硬件

static var _prefs: Dictionary = {}
static var _prefs_loaded := false
static var _catalog: Dictionary = {}
static var _catalog_loaded := false
static var _host: Node
static var _players: Array[AudioStreamPlayer2D] = []
static var _streams: Dictionary = {}

## 最近一次请求的 cue（含被静音拦下的），门禁与调试用。
static var last_cue: Dictionary = {}
static var play_count := 0


# ── 偏好（与 MobileSupport 共用 user://prefs.json）────────────────────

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


static func muted() -> bool:
	_load_prefs()
	return bool(_prefs.get("audio_muted", false))


static func set_muted(value: bool) -> bool:
	_load_prefs()
	_prefs["audio_muted"] = value
	return _save_prefs()


static func reset_for_test() -> void:
	_prefs = {}
	_prefs_loaded = false
	_catalog = {}
	_catalog_loaded = false
	_host = null
	_players.clear()
	_streams.clear()
	last_cue = {}
	play_count = 0
	test_sink = Callable()


# ── 目录 ─────────────────────────────────────────────────────────────

static func events() -> Dictionary:
	if _catalog_loaded:
		return _catalog
	_catalog_loaded = true
	_catalog = {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	if not (parsed is Dictionary):
		return _catalog
	for entry in (parsed as Dictionary).get("events", []):
		if entry is Dictionary and not str(entry.get("event", "")).is_empty():
			_catalog[str(entry["event"])] = entry
	return _catalog


static func event(event_id: String) -> Dictionary:
	var found: Variant = events().get(event_id, {})
	return found if found is Dictionary else {}


static func ready_asset_count() -> int:
	var total := 0
	for entry: Dictionary in events().values():
		if not str(entry.get("file", "")).is_empty():
			total += 1
	return total


# ── 求解：只算参数，不出声 ────────────────────────────────────────────

static func distance_tier_for(distance: float) -> String:
	if distance <= NEAR_MAX:
		return "near"
	if distance <= MID_MAX:
		return "mid"
	return "far"


## source 传 Vector2.INF 表示「没有世界坐标」（身体反馈音），按事件自带的档位处理。
static func solve(event_id: String, source: Vector2 = Vector2.INF,
		listener: Vector2 = Vector2.ZERO) -> Dictionary:
	var entry := event(event_id)
	if entry.is_empty():
		return {}
	var elevation := str(entry.get("elevation", "level"))
	if not ELEVATION_LOWPASS.has(elevation):
		elevation = "level"
	var pan := 0.0
	var tier := str(entry.get("distance_tier", "mid"))
	var distance := -1.0
	if source != Vector2.INF:
		var delta := source - listener
		distance = delta.length()
		if bool(entry.get("pan", false)):
			pan = clampf(delta.x / PAN_RANGE, -1.0, 1.0)
		tier = distance_tier_for(distance)
	elif not bool(entry.get("pan", false)):
		pan = 0.0
	if not TIER_DB.has(tier):
		tier = "mid"
	return {
		"event": event_id,
		"asset_key": str(entry.get("asset_key", "")),
		"file": str(entry.get("file", "")),
		"category": str(entry.get("category", "")),
		"pan": pan,
		"distance": distance,
		"distance_tier": tier,
		"elevation": elevation,
		"lowpass_hz": float(ELEVATION_LOWPASS[elevation]),
		"volume_db": float(TIER_DB[tier]) + float(ELEVATION_DB[elevation]),
	}


# ── 播放 ─────────────────────────────────────────────────────────────

## 把播放池挂到场景根上。重复调用安全；headless 下只记账，不建节点。
static func attach(host: Node) -> void:
	if host == null or _host == host:
		return
	_host = host
	_players.clear()
	if DisplayServer.get_name() == "headless":
		return
	for index in range(POOL_SIZE):
		var player := AudioStreamPlayer2D.new()
		player.name = "Sfx%d" % index
		player.max_distance = MID_MAX * 2.5
		player.attenuation = 0.0        # 距离衰减由 TIER_DB 统一给，引擎只负责左右声像
		player.bus = "Master"
		host.add_child(player)
		_players.append(player)


static func _stream_for(path: String) -> AudioStream:
	if path.is_empty():
		return null
	if _streams.has(path):
		return _streams[path]
	var resource: Variant = load("res://" + path)
	_streams[path] = resource
	return resource


static func _free_player() -> AudioStreamPlayer2D:
	for player in _players:
		if not player.playing:
			return player
	return null


## 请求播放一个事件。返回是否真的发出（被静音 / 无资产 / headless 未 attach 都是 false）。
static func play(event_id: String, source: Vector2 = Vector2.INF,
		listener: Vector2 = Vector2.ZERO) -> bool:
	var cue := solve(event_id, source, listener)
	if cue.is_empty():
		return false
	last_cue = cue
	if muted():
		last_cue["suppressed"] = true
		return false
	var stream := _stream_for(str(cue.get("file", "")))
	if stream == null:
		return false
	play_count += 1
	if test_sink.is_valid():
		test_sink.call(cue)
		return true
	if DisplayServer.get_name() == "headless" or _host == null:
		return true                         # 门禁/无音频环境：记账即可
	var player := _free_player()
	if player == null:
		return false
	if source != Vector2.INF:
		player.global_position = source
		player.panning_strength = 1.0
	else:
		player.global_position = listener
		player.panning_strength = 0.0       # 身体反馈音不做声像
	player.stream = stream
	player.volume_db = float(cue["volume_db"])
	player.max_distance = maxf(MID_MAX * 2.5, float(cue.get("distance", 0.0)) + 1.0)
	player.play()
	return true
