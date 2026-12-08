class_name RunState
extends RefCounted
## 一局游戏的状态（不是存档文件，是内存对象；to_dict/from_dict 负责与存档互转）。
##
## v3（run-state.v3）：**唯一一局状态源**。
##   旧版只放「跨场景要用的东西」：天数、沉积、楼、结局档案；
##   背包/装备/镇定/伤口/容器/事件/门与敌人全散在走廊场景实例里，
##   换区块 change_scene 之后实例被重建 → 全部丢失（评审 P0-1）。
##
## v3 把这一整组「一局内必须连续」的状态收进来，仍由 SaveStore 原子写盘：
##   - 场景重建后从 RunState 恢复，不再依赖静态量或旧对象；
##   - 老档（v0/v1/v2）读入时只补字段、不丢数据（D17 迁移约定）；
##   - 新游戏 new_run() 彻底清空一局状态，只保留 unlocked 结局档案。
##
## 不放进来的：节点引用、UI 瞬时焦点、渲染资源（那些本来就该随场景重建）。

const MAX_DAY := 30
## 存档实体在 SaveStore 里（主档 / 备份 / 临时档）。保留 SAVE_PATH 这个名字给测试清档用。
const SAVE_PATH := SaveStore.MAIN
## v3 = 一局状态内核：v0（无 schema）/ v1 / v2 老档读入时自动迁移，只补字段不丢数据（D17）。
const SCHEMA := "run-state.v3"

## 跨场景的唯一状态：静态引用，切换场景后仍然存在（不是 Node，所以不会被 free）。
static var current: RunState = null

var day := 0
var sediment := 0
var building := "school"
var actions_left := 1
var supplies := 0.8
var health := 1.0
var fuel := 0
var visited: Array[String] = ["school"]
## D12：world_state 六组变量的存档镜像（卡牌效果跨场景/重启要保留；旧档没有这个键 → 空字典）。
var world_vars: Dictionary = {}
## 同伴相关（M4 才会真的有人，但结局判定现在就要读它们）。
var companions_alive := 0
var companions_lost := 0
var bond := 0.0
## 终局选择：hold_broadcast / send_decoy / hide_in_infirmary / alone（空 = 还没选）
var finale := ""
var unlocked: Dictionary = {}   # template -> { ending_id: true }
var finished := false
## 跨天 / 终局的待展示报告：换场景前写入，新场景 _ready 消费后清空。
## 起因（Godot 4.7 真机实测）：_depart_to 里 _show_panel 打开的结算面板，会被同帧
## change_scene_to_file 在帧末释放整个实例时一起冲掉，玩家看不到「第 N 天结束」。
## 结构：{kind: "day"|"finale", title, lines[], stats{}, ending_id, ending_label, ending_summary}
var pending_report: Dictionary = {}
## 首 10 分钟引导走到第几步（0 走 / 1 搜 / 2 出门 / 3 完成）。老档没这个键 → 0。
var tutorial_step := 0
## 这份存档是从哪个旧版本迁移来的（空 = 本来就是当前版本）。只用于诊断，不参与玩法。
var migrated_from := ""

## ── v3：一局运行状态（换区块 / 读档 / 重启都要连续）──────────────────
## 当前所在区块（校园图 route 上的 id）。由走廊 _load_region 上报，读档时用它回到原块。
var region_id := ""
## 背包：有序 item id 列表（含重复），恢复时按同样顺序 add 回去。
var inventory: Array[String] = []
var equipped := ""
var weapon_damage := 0
var weapon_durability := 0
var weapon_magazine := 0
var weapon_ammo := ""
var magazine := 0
var san := 1.0
## 伤口/感染/中毒/成瘾的阶段与累计小时（StatusService 的可序列化快照）。
var status_stages: Dictionary = {}
var status_hours: Dictionary = {}
## 已搜过的容器 + 因背包满没拿走的剩余物（容器事务，P1）。
var searched_containers: Array[String] = []
var container_leftovers: Dictionary = {}   # container_id -> [item_id, ...]
## 一次性事件账本：`区块:事件`（先原子领取再发奖励，P0-2）。
var claimed_event_ids: Array[String] = []
## 门状态：door_id -> {open: bool, locked: bool}。
var door_states: Dictionary = {}
## 敌人死亡：`区块:index` -> true（换块回来不复活）。
var enemy_dead: Dictionary = {}
var noise := 0
var enemies_killed := 0
var attacks := 0
var down_count := 0
var down_day := -1
var card_day := -1
var cards_fired := 0
var last_card_id := ""
var last_card_text := ""


## 取当前局；没有就开一局新的。
static func ensure() -> RunState:
	if current == null:
		current = RunState.new()
		current.new_run()
	return current


## 新开一局：天数/物资/一局状态全部归零，但**结局档案要留着**（那是长期收集品）。
## 区块事件账本也在这里清：它是「这一局」的事，不能继承上一局（评审 P0-3）。
static func start_new() -> RunState:
	var previous := current
	var fresh := RunState.new()
	fresh.new_run()
	if previous != null:
		fresh.unlocked = previous.unlocked.duplicate(true)
	current = fresh
	RegionState.reset()
	return fresh



func new_run() -> void:
	day = 0
	sediment = 0
	building = "school"
	actions_left = 1
	supplies = 0.8
	health = 1.0
	fuel = 0
	visited = ["school"]
	world_vars = {}
	companions_alive = 0
	companions_lost = 0
	bond = 0.0
	finale = ""
	finished = false
	# 引导是「这一局」的事：新游戏重新教一遍（老玩家会很快走完，不打断）。
	tutorial_step = 0
	# 新开一局不是从旧档迁移来的。
	migrated_from = ""
	_reset_run_fields()
	# 解锁记录跨局保留：结局栏是长期档案，不该被「新游戏」清掉。


## v3：清空所有一局运行状态（new_run 内部用，也供测试/门禁显式调用）。
func _reset_run_fields() -> void:
	pending_report = {}
	region_id = ""
	inventory = []
	equipped = ""
	weapon_damage = 0
	weapon_durability = 0
	weapon_magazine = 0
	weapon_ammo = ""
	magazine = 0
	san = 1.0
	status_stages = {}
	status_hours = {}
	searched_containers = []
	container_leftovers = {}
	claimed_event_ids = []
	door_states = {}
	enemy_dead = {}
	noise = 0
	enemies_killed = 0
	attacks = 0
	down_count = 0
	down_day = -1
	card_day = -1
	cards_fired = 0
	last_card_id = ""
	last_card_text = ""


## 存档：跨场景要活下来，重启也要活下来。写盘交给 SaveStore 做原子化（主档+备份+临时档）。
func save() -> bool:
	if not SaveStore.write(to_dict()):
		push_error("RUN_SAVE_FAILED: " + SAVE_PATH)
		return false
	return true


## 读档：没有存档/坏档都返回 null，由调用方决定开新局。
## 主档坏了会自动回落备份/临时档，并把那份提升成主档（自愈），见 SaveStore.read()。
static func load_saved() -> RunState:
	var parsed: Variant = SaveStore.read()
	if not parsed is Dictionary:
		return null
	var state := RunState.new()
	if not state.from_dict(parsed):
		return null
	return state


## 三份存档全清（新游戏 / 测试开局用）。只删主档会把备份留下来污染下一次读取。
static func clear_saved() -> void:
	SaveStore.clear()


## 事件账本：**原子领取**。返回 false = 已经领过，调用方不得再发奖励（P0-2）。
func claim_event(key: String) -> bool:
	if key.is_empty() or claimed_event_ids.has(key):
		return false
	claimed_event_ids.append(key)
	return true


func event_claimed(key: String) -> bool:
	return claimed_event_ids.has(key)


func visited_label() -> String:
	return ",".join(visited)


func unlock_ending(template: String, ending_id: String) -> void:
	if not unlocked.has(template):
		unlocked[template] = {}
	unlocked[template][ending_id] = true


func unlocked_for(template: String) -> Dictionary:
	return (unlocked.get(template, {}) as Dictionary).duplicate()


func has_any_unlock() -> bool:
	for template: String in unlocked:
		if not (unlocked[template] as Dictionary).is_empty():
			return true
	return false


func to_dict() -> Dictionary:
	return {
		"schema": SCHEMA,
		"migrated_from": migrated_from,
		"day": day,
		"sediment": sediment,
		"building": building,
		"actions_left": actions_left,
		"supplies": supplies,
		"health": health,
		"fuel": fuel,
		"visited": visited,
		"world_vars": world_vars.duplicate(true),
		"companions_alive": companions_alive,
		"companions_lost": companions_lost,
		"bond": bond,
		"finale": finale,
		"finished": finished,
		"pending_report": pending_report.duplicate(true),
		"tutorial_step": tutorial_step,
		"unlocked": unlocked.duplicate(true),
		# ── v3 一局运行状态 ──
		"region_id": region_id,
		"inventory": inventory.duplicate(),
		"equipped": equipped,
		"weapon_damage": weapon_damage,
		"weapon_durability": weapon_durability,
		"weapon_magazine": weapon_magazine,
		"weapon_ammo": weapon_ammo,
		"magazine": magazine,
		"san": san,
		"status_stages": status_stages.duplicate(true),
		"status_hours": status_hours.duplicate(true),
		"searched_containers": searched_containers.duplicate(),
		"container_leftovers": container_leftovers.duplicate(true),
		"claimed_event_ids": claimed_event_ids.duplicate(),
		"door_states": door_states.duplicate(true),
		"enemy_dead": enemy_dead.duplicate(true),
		"noise": noise,
		"enemies_killed": enemies_killed,
		"attacks": attacks,
		"down_count": down_count,
		"down_day": down_day,
		"card_day": card_day,
		"cards_fired": cards_fired,
		"last_card_id": last_card_id,
		"last_card_text": last_card_text,
	}


func from_dict(data: Dictionary) -> bool:
	if not SaveStore.is_save_dict(data):
		return false
	# D17：老档原地迁移（v0 = 无 schema，v1/v2 = 上一个格式）。只补字段，不覆盖已有值。
	var schema := str(data.get("schema", ""))
	migrated_from = "" if schema == SCHEMA else (schema if schema != "" else "run-state.v0")
	if schema != SCHEMA:
		data = data.duplicate(true)
		data["schema"] = SCHEMA
	day = clampi(int(data.get("day", 0)), 0, MAX_DAY)
	sediment = clampi(int(data.get("sediment", 0)), 0, 40)
	building = str(data.get("building", "school"))
	actions_left = maxi(0, int(data.get("actions_left", 1)))
	supplies = clampf(float(data.get("supplies", 0.8)), 0.0, 1.0)
	health = clampf(float(data.get("health", 1.0)), 0.0, 1.0)
	fuel = maxi(0, int(data.get("fuel", 0)))
	visited = []
	for value: Variant in data.get("visited", []):
		visited.append(str(value))
	if visited.is_empty():
		visited.append(building)
	var raw_vars: Variant = data.get("world_vars", {})
	world_vars = (raw_vars as Dictionary).duplicate(true) if raw_vars is Dictionary else {}
	companions_alive = maxi(0, int(data.get("companions_alive", 0)))
	companions_lost = maxi(0, int(data.get("companions_lost", 0)))
	bond = clampf(float(data.get("bond", 0.0)), 0.0, 1.0)
	finale = str(data.get("finale", ""))
	finished = bool(data.get("finished", false))
	# 老档（v1 早期）没有这个键：当成「没做过引导」，不丢其它数据。
	tutorial_step = clampi(int(data.get("tutorial_step", 0)), 0, 3)
	var raw: Variant = data.get("unlocked", {})
	unlocked = (raw as Dictionary).duplicate(true) if raw is Dictionary else {}
	_restore_v3_fields(data)
	return true


## v3 老档缺键时全部回落到开局默认值（不抛错、不丢其它字段）。
func _restore_v3_fields(data: Dictionary) -> void:
	_reset_run_fields()
	# 老档没有这个键 → 空字典，不抛错、不丢其它字段（D17 迁移约定）。
	var raw_report: Variant = data.get("pending_report", {})
	pending_report = (raw_report as Dictionary).duplicate(true) if raw_report is Dictionary else {}
	region_id = str(data.get("region_id", ""))
	# 背包是有序且允许重复的（两把撬棍就是两条 id），不能按集合去重。
	inventory = _str_list(data.get("inventory", []))
	equipped = str(data.get("equipped", ""))
	weapon_damage = maxi(0, int(data.get("weapon_damage", 0)))
	weapon_durability = maxi(0, int(data.get("weapon_durability", 0)))
	weapon_magazine = maxi(0, int(data.get("weapon_magazine", 0)))
	weapon_ammo = str(data.get("weapon_ammo", ""))
	magazine = maxi(0, int(data.get("magazine", 0)))
	san = clampf(float(data.get("san", 1.0)), 0.0, 1.0)
	status_stages = _num_dict(data.get("status_stages", {}))
	status_hours = _num_dict(data.get("status_hours", {}))
	searched_containers = _str_array(data.get("searched_containers", []))
	container_leftovers = _leftovers(data.get("container_leftovers", {}))
	claimed_event_ids = _str_array(data.get("claimed_event_ids", []))
	door_states = (data.get("door_states", {}) as Dictionary).duplicate(true) if data.get("door_states", {}) is Dictionary else {}
	enemy_dead = (data.get("enemy_dead", {}) as Dictionary).duplicate(true) if data.get("enemy_dead", {}) is Dictionary else {}
	noise = maxi(0, int(data.get("noise", 0)))
	enemies_killed = maxi(0, int(data.get("enemies_killed", 0)))
	attacks = maxi(0, int(data.get("attacks", 0)))
	down_count = maxi(0, int(data.get("down_count", 0)))
	down_day = int(data.get("down_day", -1))
	card_day = int(data.get("card_day", -1))
	cards_fired = maxi(0, int(data.get("cards_fired", 0)))
	last_card_id = str(data.get("last_card_id", ""))
	last_card_text = str(data.get("last_card_text", ""))


## 保留顺序与重复（背包用）。
static func _str_list(value: Variant) -> Array[String]:
	var out: Array[String] = []
	if value is Array:
		for item: Variant in value:
			var text := str(item)
			if not text.is_empty():
				out.append(text)
	return out


## JSON 回读的类型收敛：任何脏值都只影响自己那一项，不让整份存档报废。
static func _str_array(value: Variant) -> Array[String]:
	var out: Array[String] = []
	if value is Array:
		for item: Variant in value:
			var text := str(item)
			if not text.is_empty() and not out.has(text):
				out.append(text)
	return out


static func _num_dict(value: Variant) -> Dictionary:
	var out: Dictionary = {}
	if value is Dictionary:
		for key: Variant in value:
			out[str(key)] = float(value[key])
	return out


static func _leftovers(value: Variant) -> Dictionary:
	var out: Dictionary = {}
	if value is Dictionary:
		for key: Variant in value:
			out[str(key)] = _str_array(value[key])
	return out
