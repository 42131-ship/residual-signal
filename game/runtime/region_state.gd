class_name RegionState
extends RefCounted
## 「现在进的是校园图上的哪一块」——走廊按区块参数化的入口。
##
## 为什么不写进 RunState：区域是**这一次进入哪个房间**的运行时上下文，不是存档字段；
## 塞进 run-state 会连带改 schema 与迁移门禁（save-atomic 断言 v0/v1→v2）。
## 这里用进程内静态量：
##   - 正常游玩：默认 `main_building`（主楼一层）；
##   - 门禁/调试：进入走廊之前 `request("corner_building")`，走廊 `_ready` 里取走（consume）。
## 等区块之间真能走通了，这里就是「门把你送到哪一段」的落点。

const DEFAULT_REGION := "main_building"

static var _requested := ""
## 这一趟已经进过的区块（按进入顺序）。门禁/以后的「校园图探索度」都读它。
static var visited: Array[String] = []
## 这一次进区块是「从区块门走进来的」还是「直接开局」——决定要不要放地名过场。
static var arrived_via_gate := false
## 已经做过的一次性事件（`区块:事件`）。区块事件一辈子只给一次，重进场景不再刷。
static var fired_events: Array[String] = []


static func event_key(region_id: String, event_id: String) -> String:
	return "%s:%s" % [region_id, event_id]


## v3：事件账本的真源是 RunState.claimed_event_ids（随存档落盘）。
## 静态 firedevents 只作门禁/无 RunState 时的进程内镜像，存档重载后不再重复发奖。
static func event_fired(region_id: String, event_id: String) -> bool:
	var key := event_key(region_id, event_id)
	var run := RunState.current
	if run != null:
		return run.event_claimed(key)
	return fired_events.has(key)


## 原子领取：返回 false = 已经领过，调用方必须先拿到 true 再发奖励（P0-2）。
static func claim_event(region_id: String, event_id: String) -> bool:
	var key := event_key(region_id, event_id)
	var run := RunState.current
	if run != null:
		var won := run.claim_event(key)
		if won and not fired_events.has(key):
			fired_events.append(key)
		return won
	if fired_events.has(key):
		return false
	fired_events.append(key)
	return true


static func mark_event_fired(region_id: String, event_id: String) -> void:
	claim_event(region_id, event_id)
## 门禁开关：道具场景那两条门禁（corridor-inspect / corridor-preview）测的是**整栋楼的
## 15 件道具**本身，不测区块过滤。它们把这里置 true，走廊就不按区块藏道具。
## 正常游玩永远是 false——区块过滤才是玩法。
static var props_unfiltered := false


static func request(region_id: String) -> void:
	_requested = region_id


static func pending() -> String:
	return _requested


## 走廊调用：取走请求（取一次就清空，后续场景回到默认区）。
static func consume() -> String:
	var value := _requested
	_requested = ""
	arrived_via_gate = not value.is_empty()
	var region_id := value if not value.is_empty() else DEFAULT_REGION
	if not visited.has(region_id):
		visited.append(region_id)
	return region_id


## 门禁/调试：清空探索记录。
static func reset() -> void:
	_requested = ""
	visited.clear()
	arrived_via_gate = false
	props_unfiltered = false
	fired_events.clear()
