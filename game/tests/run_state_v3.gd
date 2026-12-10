extends SceneTree
## run-state.v3 回归门禁（2026-12-08 评审后的状态内核）。
## 覆盖评审里的每一条 P0/P1：
##   ① 换区块重建场景后，背包/装备/镇定/伤口/容器/门/敌人死亡/计数全部连续；
##   ② 存档重载后同一组状态完整（含背包重复项、老档迁移标记）；
##   ③ 一次性事件先领取再发奖，重载后不能重复领取；
##   ④ 新游戏彻底清空一局状态，只保留结局档案；
##   ⑤ 满背包搜索把拒收物品留在容器里，再按一次能取回（不吞物资）；
##   ⑥ 30 天完成标记随存档恢复，读档后不能再继续结算；
##   ⑦ 读档回到存档所在区块，且不重播地名过场。
## 运行（要渲染）：
##   .tools\Godot_v4.7-stable_win64_console.exe --path . --fixed-fps 60 \
##     --script res://game/tests/run_state_v3.gd -- RUNV3

const SCENE: PackedScene = preload("res://game/scenes/corridor.tscn")
const CAMPUS := "res://data/campus/school.json"
const BOX := "locker_bank"

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	RegionState.reset()
	IntroFlag.reset()
	RunState.current = null
	RunState.clear_saved()

	# ── ① 在一局里造出「必须连续」的状态 ────────────────────────────
	var first := await _open()
	_check(str(first.region_id()) == "main_building", "starts in main_building, got " + str(first.region_id()))
	first._inventory.add("crowbar")
	first._inventory.add("crowbar")          # 两把：验证重复项不被去重
	first.set_san(0.4)
	first._status.apply("wound", 1)
	first._status.apply("infection", 1)
	first._enemies_killed = 2
	first._down_count = 1
	first._down_day = 3
	first._toggle_door(0)                    # 默认开着 → 关上（现在还会产生门轴噪声）
	first._noise = 7                         # 噪声夹具在门操作之后设置，避免与产品新规则耦合
	var door_key := str(first._doors[0]["id"])
	var door_closed := not bool(first._doors[0]["open"])
	_check(door_closed, "toggling a door must close it")
	_check(not door_key.is_empty(), "every door must carry a stable entity id")
	first._enemies[0].dead = true
	first._enemies[0].visible = false
	first._persist_run()

	# ── ⑤ 容器事务：满背包搜索不吞物资 ─────────────────────────────
	var catalog: Dictionary = first._loot.items_catalog()
	_check(not catalog.is_empty(), "item catalog must not be empty")
	var filler := str(catalog.keys()[0])
	first._inventory.clear()
	for _index in range(first._inventory.capacity):
		first._inventory.add(filler)
	first._search_container(BOX)
	var leftovers: Array = first._loot.leftovers_of(BOX)
	_check(not leftovers.is_empty(), "a full backpack must leave the loot in the container")
	var leftover_count := leftovers.size()
	first._inventory.clear()
	first._inventory.add("crowbar")
	var before_take: int = first._inventory.total()
	first._search_container(BOX)             # 第二次：取回剩余物
	_check(first._loot.leftovers_of(BOX).is_empty(), "taking leftovers must empty them")
	_check(first._inventory.total() == before_take + leftover_count,
		"leftovers must all reach the backpack (%d -> %d)" % [before_take, first._inventory.total()])
	_check(not first._loot.can_search(BOX), "taking leftovers must not regenerate the container")
	first._persist_run()

	var inventory_size: int = first._inventory.total()
	var crowbars: int = first._inventory.count_of("crowbar")
	first.queue_free()
	await process_frame
	await process_frame

	# ── ① 换区块 / 重建场景：状态必须连续 ───────────────────────────
	var second := await _open()
	_check(str(second.region_id()) == "main_building", "scene rebuild must keep the region")
	_check(second._inventory.total() == inventory_size,
		"inventory must survive a scene rebuild (%d -> %d)" % [inventory_size, second._inventory.total()])
	_check(second._inventory.count_of("crowbar") == crowbars,
		"duplicate items must survive a scene rebuild (%d -> %d)" % [crowbars, second._inventory.count_of("crowbar")])
	_check(is_equal_approx(second.san_value(), 0.4), "composure must survive, got %.2f" % second.san_value())
	_check(second._status.has("wound") and second._status.has("infection"), "wounds must survive a scene rebuild")
	_check(not second._loot.can_search(BOX), "a searched container must stay searched")
	_check(not bool(second._doors[0]["open"]), "door state must survive a scene rebuild")
	_check(second._enemies[0].dead, "a dead enemy must stay dead after a scene rebuild")
	_check(second._noise == 7 and second._enemies_killed == 2 and second._down_count == 1,
		"noise/kills/down counters must survive a scene rebuild")
	_check(not second._day.finished, "a fresh run must not look finished")

	# 开门状态经过一次场景重建后，玩家不再按 E、直接走就必须穿过，不能撞到恢复出来的空气墙。
	second._toggle_door(0)  # 关 → 开；开关门自身会落盘
	second.queue_free()
	await process_frame
	await process_frame
	var passage := await _open()
	passage.disarm_enemies()
	var passage_door: Dictionary = passage._doors[0]
	_check(bool(passage_door["open"]), "rebuilt scene must restore the door as open")
	_check((passage_door["shape"] as CollisionShape2D).disabled, "restored open door must disable collision")
	var passage_actor := passage.get_node_or_null("Player") as Player
	var passage_center := float(passage_door["center_x"])
	passage_actor.global_position = Vector2(passage_center - 60.0, 172.0)
	passage_actor.velocity = Vector2.ZERO
	await process_frame
	await process_frame
	Input.action_press("move_right")
	var passage_reached := false
	for _frame in range(900):
		await physics_frame
		if passage_actor.global_position.x >= passage_center + 46.0:
			passage_reached = true
			break
	Input.action_release("move_right")
	_check(passage_reached, "open restored door blocks a player who only walks right (x=%.1f target=%.1f)"
		% [passage_actor.global_position.x, passage_center + 46.0])
	passage.set_san(0.4)  # 本段只测门；恢复上面的镇定夹具，排除敌人首次发现的事件扣值
	passage._toggle_door(0)  # 恢复关闭夹具，继续验证下面的存档重载
	passage.queue_free()
	await process_frame
	await process_frame

	# ── ② 存档重载（等价于重启）──────────────────────────────────
	var loaded := RunState.load_saved()
	_check(loaded != null, "the run must be loadable from disk")
	if loaded != null:
		_check(loaded.migrated_from == "", "a v3 save must not be marked as migrated")
		_check(loaded.inventory.size() == inventory_size,
			"v3 save must carry the whole inventory (%d -> %d)" % [inventory_size, loaded.inventory.size()])
		_check(loaded.inventory.count("crowbar") == crowbars, "v3 save must keep duplicate items")
		_check(is_equal_approx(loaded.san, 0.4), "v3 save must carry composure")
		_check(int(loaded.status_stages.get("wound", 0)) >= 1, "v3 save must carry wound stages")
		_check(loaded.searched_containers.has(BOX), "v3 save must carry searched containers")
		_check(loaded.container_leftovers.is_empty(), "taken leftovers must not linger in the save")
		_check(loaded.door_states.has(door_key),
			"v3 save must carry the door state for " + door_key)
		_check(loaded.door_states.has(door_key) and not bool(loaded.door_states[door_key].get("open", true)),
			"the saved door must still be closed")
		_check(loaded.enemy_dead.has("main_building:0"), "v3 save must carry enemy death")

	# ── ③ 一次性事件：领一次，重载后也不能再领 ──────────────────────
	RegionState.reset()
	RunState.current = null
	RunState.clear_saved()
	RegionState.request("grandstand")
	var event_scene := await _open()
	var event: Dictionary = event_scene._region_event()
	_check(not event.is_empty(), "grandstand must still carry its one-shot event")
	if not event.is_empty():
		event_scene._fire_region_event()
		_check(event_scene._inventory.has("crowbar"), "the event must hand over its reward")
		_check(event_scene._region_event().is_empty(), "a claimed event must not be offered again")
		event_scene._persist_run()
		var reloaded := RunState.load_saved()
		var key := RegionState.event_key("grandstand", str(event.get("id", "")))
		_check(reloaded != null and reloaded.event_claimed(key),
			"the claimed event must be in the save ledger")
		_check(reloaded != null and not reloaded.claim_event(key),
			"claiming the same event twice must fail after a reload")
	event_scene.queue_free()
	await process_frame
	await process_frame

	# ── ④ 新游戏隔离：一局状态清零，结局档案保留 ────────────────────
	var carried := RunState.ensure()
	carried.unlock_ending("school", "lone_wolf")
	var fresh := RunState.start_new()
	_check(fresh.inventory.is_empty(), "a new run must start with an empty backpack")
	_check(fresh.claimed_event_ids.is_empty(), "a new run must forget claimed events")
	_check(fresh.searched_containers.is_empty(), "a new run must forget searched containers")
	_check(is_equal_approx(fresh.san, 1.0), "a new run must start composed")
	_check(fresh.door_states.is_empty() and fresh.enemy_dead.is_empty(),
		"a new run must forget doors and dead enemies")
	_check(fresh.finished == false, "a new run must not be finished")
	_check(RegionState.pending().is_empty(), "a new run must clear the pending region request")
	_check(not RegionState.event_fired("grandstand", "gear_stash"),
		"a new run must not inherit the previous run's event ledger")
	_check(fresh.unlocked_for("school").has("lone_wolf"), "a new run must keep the ending archive")

	# ── ⑥ 30 天完成标记：落盘、读回、阻止继续结算 ────────────────────
	RegionState.reset()
	RunState.current = null
	RunState.clear_saved()
	var last_day := await _open()
	last_day._day.day = 29
	last_day._day.sediment = 5
	var settled: Dictionary = last_day._day.settle({"extracted": true, "supplies": 0.5, "health": 0.8})
	_check(bool(settled.get("finished", false)), "day 30 must finish the run")
	last_day._persist_run()
	var reloaded_run := RunState.load_saved()
	_check(reloaded_run != null and reloaded_run.finished, "the finished flag must reach the save")
	last_day.queue_free()
	await process_frame
	await process_frame
	var finished_scene := await _open()
	_check(finished_scene._day.finished, "a finished save must restore DayCycle.finished")
	var day_before := int(finished_scene._day.day)
	finished_scene._depart_to("hospital")
	_check(int(finished_scene._day.day) == day_before, "a finished run must refuse to settle another day")
	finished_scene.queue_free()
	await process_frame
	await process_frame

	# ── ⑥b 孤狼结局：图纸真的在物品表里，条件齐了就能命中 ────────────
	RegionState.reset()
	RunState.current = null
	RunState.clear_saved()
	var wolf := await _open()
	_check(wolf._loot.item_detail("sewer_map").size() > 0, "sewer_map must exist in the item table")
	_check(wolf._loot.item_detail("sewer_key").size() > 0, "sewer_key must exist in the item table")
	wolf._day.day = 26
	wolf._run.companions_alive = 0
	wolf._run.bond = 0.0
	if wolf._state != null:
		wolf._state.set_var("control", 0.6)
		wolf._state.set_var("knowledge", 0.5)
	wolf._inventory.add("sewer_map")
	var wolf_id: String = wolf._evaluate_ending()
	_check(wolf_id == "lone_wolf", "sewer_map must open the lone-wolf ending, got " + wolf_id)
	wolf.queue_free()
	await process_frame
	await process_frame

	# ── ⑦ 读档回到存档区块，且不重播地名过场 ────────────────────────
	RegionState.reset()
	RunState.current = null
	RunState.clear_saved()
	RegionState.request("corner_building")
	var deep := await _open()
	_check(str(deep.region_id()) == "corner_building", "must enter the requested region")
	deep._persist_run()
	deep.queue_free()
	await process_frame
	await process_frame
	RegionState.reset()
	var back := await _open()
	_check(str(back.region_id()) == "corner_building",
		"loading a save must return to its region, got " + str(back.region_id()))
	_check(back.get_node_or_null("RegionTitle") == null,
		"loading a save must not replay the region title card")
	back.queue_free()
	await process_frame

	_finish()


func _open() -> Node2D:
	var corridor := SCENE.instantiate() as Node2D
	root.add_child(corridor)
	await process_frame
	await process_frame
	return corridor


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error("RUNV3_FAIL " + message)


func _finish() -> void:
	if _failures.is_empty():
		print("RUNV3_OK scene=continuous door_walk=pass save=roundtrip events=once new_run=isolated loot=kept finished=persisted lone_wolf=reachable region=restored")
		quit(0)
		return
	print("RUNV3_FAILED count=%d" % _failures.size())
	for failure: String in _failures:
		print("  - " + failure)
	quit(1)
