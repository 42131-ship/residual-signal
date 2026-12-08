# run-state.v3 · 一局状态内核

**日期**：2026-12-08
**触发**：`design/REVIEW-2026-12-08-NEXT.md` 的 P0-1 / P0-2 / P0-3 与 P1 两条
**结论**：一局运行状态只有一个所有者（`RunState`），场景只是它的视图。

---

## 1. 问题是什么

v2 时代，`RunState` 只存天数、沉积、楼、物资、体力、结局档案；
真正影响玩法的东西全活在走廊场景实例的字段里：

| 状态 | v2 放在哪 | 换区块 `change_scene` 之后 |
|---|---|---|
| 背包 / 装备 / 武器耐久 / 弹匣 | `corridor._inventory`、`_equipped`、`_weapon_*` | 重建 → 空 |
| 镇定 / 伤口 / 感染 | `corridor._san`、`_status` | 重建 → 满值、无伤 |
| 已搜容器 / 剩余物 | `LootService._searched` | 重建 → 全部可再搜 |
| 一次性事件 | `RegionState.fired_events`（纯静态） | 进程内还在，**存档重启就忘** |
| 门开合 / 敌人死亡 | `corridor._doors`、`Enemy.dead` | 重建 → 复位 |
| 30 天完成标记 | `DayCycle.finished` | 重建 → `false`（读档后可继续刷） |

评审探针实测：换块后撬棍、装备、镇定、伤口、柜子记录全部重置；
看台事件存档重载后可以再领一次；满背包搜索会把拒收物资永久吞掉。

## 2. 设计

### 2.1 唯一真源

`game/runtime/run_state.gd` 升级为 `run-state.v3`，新增一组「一局内必须连续」的字段：

```
region_id                 当前区块（校园图 route id）
inventory                 有序、允许重复的 item id 列表
equipped / weapon_* / magazine
san                       镇定
status_stages / status_hours
searched_containers       已搜容器
container_leftovers       容器里没拿走的剩余物
claimed_event_ids         一次性事件账本（区块:事件）
door_states               door_id -> {open, locked}
enemy_dead                区块:index -> true
noise / enemies_killed / attacks / down_count / down_day
card_day / cards_fired / last_card_id / last_card_text
```

不进来的：节点引用、UI 焦点、渲染资源、敌人 AI 的寻路中间态。
这些本来就该随场景重建。

### 2.2 写入与恢复的时机

- **写入**：`corridor._persist_run()` → `_capture_run_state()` → `RunState.save()`（`SaveStore` 三槽原子写）。
  触发点：换区块、离场结算、倒下结算、引导推进、事件领取、容器搜索、开关门、敌人死亡。
- **恢复**：`corridor._ready()` 末尾 `_restore_run_state()`。此时 `_inventory / _status / _loot / _day / _doors / _enemies` 都已建好。
- **区块**：`RegionState.consume()` 的显式门请求优先；没有请求时用 `RunState.region_id` 回原块，且不重播地名过场。

### 2.3 迁移

`SaveStore.ACCEPT_SCHEMAS` 增加 `run-state.v3`。
`RunState.from_dict()` 对 v0/v1/v2 只补字段、不覆盖已有值，`migrated_from` 记录来源。
老档读入后 `inventory`、`searched_containers` 等为空 —— 等价于「这一局从没捡过东西」，不会伪造数据。

## 3. 三条 P0 的修法

### 3.1 换块丢失（P0-1）

场景重建后由 `_restore_run_state()` 把 15 组状态一次性恢复；
`_persist_run()` 在换块前先把当前块的状态收进真源。

### 3.2 事件不落盘（P0-2）

`RegionState` 的事件账本改为读写 `RunState.claimed_event_ids`，静态 `fired_events` 只作无 `RunState` 时的门禁镜像。

`_fire_region_event()` 的顺序改成：

1. 校验 `kind` 合法；
2. `RegionState.claim_event()` **原子领取**（已领过直接返回）；
3. 发奖励（道具 / 镇定 / 噪声换食物）；
4. `_persist_run()` 立刻落盘。

先领后发，重复触发不可能双发；落盘在发奖之后，断电最多丢这一次奖励，不会重复发。

### 3.3 新游戏继承上一局（P0-3）

`RunState.start_new()` 内部调 `RegionState.reset()`，清掉门请求、探索记录、事件静态镜像；
新对象本身 `claimed_event_ids` 为空。`unlocked` 结局档案仍然跨局保留。

## 4. 两条 P1

### 4.1 满背包吞物资

`LootService` 新增 `leftovers_of / set_leftovers / snapshot_state / restore_state`。

`_search_container()` 改成事务：

1. 容器有剩余物 → 先 `add_many(leftovers)`，装不下的写回，不重新生成；
2. 首次搜索 → 生成物品，`rejected` 写进 `leftovers`；
3. `_persist_run()` 保存。

第二次按 E 就能把剩下的拿回来，物资不会消失。

### 4.2 完成存档还能继续玩

`_persist_run()` 把 `DayCycle.finished` 写进 `RunState.finished`；
`_restore_run_state()` 读回 `_day.finished`；
`_depart_to()` 开头拦截：`_day.finished` 为真时只提示「三十天已经走完了」，不再结算。

## 5. 验收

新增门禁 `game/tests/run_state_v3.gd`（pipeline 第 62 步，`run-state-v3`）：

```
RUNV3_OK scene=continuous save=roundtrip events=once new_run=isolated loot=kept finished=persisted region=restored
```

覆盖七组断言：

1. 换区块重建后背包（含重复项）、镇定、伤口、容器、门、敌人死亡、计数全部连续；
2. 存档重载后同一组状态完整，`migrated_from` 为空；
3. 事件领取后重载，`claim_event` 必须返回 false；
4. 新游戏清空一局状态，保留结局档案；
5. 满背包搜索的剩余物能全部取回，且不重新生成；
6. 30 天完成标记落盘、读回、阻止继续结算；
7. 读档回到存档区块，且不重播地名过场。

**反向对照**：临时短路 `_restore_run_state()` 后重跑，9 条断言立刻变红；
恢复后复绿 —— 证明门禁真的在测恢复链，不是空转。

## 6. 已知边界（下一轮）

- **结局可达性**：孤狼已可达 —— 2026-12-08 把 `sewer_map` / `sewer_key` 真正投放（物品表 107 件，`valuable` / `junk` 池），
  并在门禁里做端到端断言「拿到图纸 + 第 26 天 + 无同伴 + control/knowledge 达标 → 命中 lone_wolf」。
  其余 3 个仍缺**产生路径**：military 要 2 名同伴与终局广播，betrayal / body_double 要终局选择与同伴损失。
  状态内核已把 `companions_alive / bond / finale` 的持久化位置留好，缺的是玩法本身。
- **mode / ModePolicy**：`RunState` 仍无 `mode` 字段，三档档案没有入口。
- **echo-door 的 transfer_log**：门状态已持久化，但「门通向哪、走过几次」还没记。
- **敌人 AI 中间态**：只持久化「死没死」，不持久化血量/位置/循声计时（换块重刷是当前设计）。
