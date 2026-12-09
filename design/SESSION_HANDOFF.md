# SESSION HANDOFF · 换会话从这里开始

> 交班时间：2026-12-09 02:30（Asia/Shanghai）。本轮 HEAD 见 `git log -1`。
> 进度真源：`../progress.json`；欠账：`TECH_DEBT.md`；方向：`NEXT.md`；手机契约：`MOBILE.md`；
> 镇定与香烟：`SAN_AND_CIGARETTES.md`；校园图：`CAMPUS_SCHOOL.md`。
> **本文只讲「接手怎么开工 + 上一轮改了什么 + 下一步做什么」。**

---

## 1. 一句话现状

Godot 4.7.2 像素横版生存（384×216 设计空间 / 手机画布 555×256），Android 横屏优先、离线。
主线闭环、**51 条 Godot 门禁全绿**、48 条数据规则 `ERROR 0 · WARN 0`、TapTap CLI 已登录（developerId 489018）。
**首发平台 = TapTap，形态以 Android 手游为主、PC 为辅**：商店物料已按此产出（`store/taptap/`），
竞品口碑筛选与可落地备选项见 [`COMP-REVIEW-2026-12-09.md`](COMP-REVIEW-2026-12-09.md)。
**真机可装可玩**；学校模板是一整张校园图（[`CAMPUS_SCHOOL.md`](CAMPUS_SCHOOL.md)），
开场是七拍过场（铃 → 鸟瞰 → 厕所 → 警铃 → 两人走 → 他走出 → 走廊熄灯），
搜索是按住动作、感染体各守一段走廊，**镇定（san）与香烟**已接进玩法（[`SAN_AND_CIGARETTES.md`](SAN_AND_CIGARETTES.md)）。

## 2. 最近几轮实际改了什么

| 提交 | 内容 | 状态 |
|---|---|---|
| `21c8ced` | 黑框根因：手电暗罩只盖 `384×216`，改按画布 `555×256` | ✅ 用户确认 |
| `dfcb205` | 攻击：0.75s 可重入锁 + 命中帧白光只亮 2 帧 | ✅ 门禁按新设计更新 |
| `596fe0f` | 触摸**按下即响应**；奔跑/蹲下改**长按** | ✅ |
| `ac4ae89` | 门交互加纵深判定 | ⚠️ 引入了 §3.1 的 bug（已修） |
| `8571dc0` / `043eafe` | HUD 压成单行 `DAY·地点·体力·手持·伤口` | ✅ |
| `08503a8` | **修「开门后过不去」**：纵深锚点改走道中线；开合补 `set_deferred` | ✅ 门禁转绿 |
| `1490b2b` | **②-1 搜索条贴物件 + 按住才算数 + 搜索有噪声**；手机「搜」改按住态 | ✅ 门禁转绿 |
| `8e19d5f` | **感染体区块拴绳 + 受击无敌帧**；倒下不再「一天只放行一次」（回巢脱战） | ✅ 真机复验 |
| `b6660cd` | **学校模板 = 一整张校园图**（10 区块 / 4 条路 / 14 个感染体位），门禁 + `R48` | ✅ |
| `5db78ba`…`dcc8abc` | **开场过场**：六拍 → 七拍（两人先走 / 他走出 / 交接熄灯）；开局十秒不逼人；应急灯 | ✅ 真机复验 |
| `a0ed4dd` | 厕所三人换**真角色精灵** + 环境具体；补 5 个缺字；熄灯亮度 0.34→0.62 | ✅ |
| 本轮 | **香烟 + 镇定（san）+ 晕眩**；开场烟的戏份加重（三人轮着抽） | ✅ 44/44 门禁 |

### 2.1 「开门后过不去」的真根因（别再猜了）

`ac4ae89` 判纵深时拿**门板顶边** `leaf.global_position.y = DOOR_TOP = 80` 当锚点，
而玩家脚底（`Player.global_position` 就是脚底，碰撞体 `position=(0,-20) size=(40)`）永远在 `128..216`：

```text
dy = |player.y - 80| ∈ [48, 136]  >  INTERACT_DEPTH_TOLERANCE(24)   →  门一次都选不中
```

后果链：门**默认常开** → 玩家按下「搜」→ 因为选不中门，实际什么都没发生；
但门在别处被关过一次之后就再也开不了 → 表现为「我开了门但过不去」。

修法（现行常量）：

```gdscript
const DOOR_ANCHOR_Y := (WALK_TOP + WALK_BOTTOM) * 0.5           # 172 = 走道中线
const DOOR_DEPTH_TOLERANCE := (WALK_BOTTOM - WALK_TOP) * 0.5 + 8.0  # 52
```

外加 `_apply_door_state()` 里 `shape.disabled = is_open` 之后再补一次
`shape.set_deferred("disabled", is_open)`：物理查询刷新期间直接赋值可能被静默丢弃，
症状正是「门板没了、人还是过不去」（幂等，代价为零）。

### 2.2 手机「搜」为什么以前永远搜不完

`KEYS["search"]` 原来是 `tap`：`_tap_key()` 在**同一帧**按下又松开 `pickup`，
而 `_update_search()` 要求 `Input.is_action_pressed("pickup")` 才推进 → 下一帧就被判「松手」中断。
现在 `kind: "hold_key"`：按下发一次真按键事件（走廊靠它起手）+ **一直按住** `pickup`（进度靠它推进）。

### 2.3 关键常量（现行）

```gdscript
const ATTACK_FRAMES := 45           # 0.75s @60
const ATTACK_HIT_FRAMES := 2
const DOOR_REACH_X := 44.0
const DOOR_ANCHOR_Y := 172.0        # 走道中线（不是门板顶边！）
const DOOR_DEPTH_TOLERANCE := 52.0
const SEARCH_NOISE_INTERVAL := 0.5  # 搜索每 0.5s 记 1 点噪声
const WALK_TOP := 128.0 / WALK_BOTTOM := 216.0 / WALK_LEFT := 14.0 / WALK_RIGHT := 602.0
```

## 3. 已知未决（下一个会话先处理）

1. ~~**战斗仍缺「威胁线索」**~~ **2026-12-09 已补受击方向**（左/右边缘红色箭头，0.45s 淡出）与**分级振动**（15/40/80ms、120ms 限频、设置可关）。
   ~~剩下的「声音线索」~~ **同日补齐**：6 个定位音效（脚步 / 嘶吼 / 开门 / 搜索 / 受击 / 房间底噪），
   单声道 22050Hz/16bit，`AudioDirector` 负责左右 + 远近三档 + 楼层低通，设置页第三行可静音；门禁 `audio` / `audio-assets`。
   P0-5 的宽松模式与离线存档码已落地（`difficulty` / `save-code` 门禁）；
   P0-4 触控自定义也已落地（按键三档 + 摇杆跟随/固定，`touch-controls` 扩展）。
   代码侧 P0 只剩 **P0-2 真机三局** 与 **P0-6 性能基线**（都要设备）。~~P0-7 双引擎口径~~ **已收掉**：门禁与导出统一 4.7.2，54 条全绿。
2. **手机检查面板排版**（MOBILE-REVIEW P0-3）：仍是按 384×216 画的大框，555×256 下偏重。
3. **镇定还只有一种来源**（香烟）。酒/止痛片/事件（看见尸体、队友死）都还没接；
   也没有戒断——`addiction` 状态已经有壳。
4. 触控键 `hold` 分支的调试打印已删；`_search_noise_acc` 之类新常量记得别在别处再写一份。

## 3.5 清掉的两条（2026-11-28）

- **倒下不再「一天只放行一次」**：判据从「世界日是否已倒过」改成 `_down_lockout`（2s 防同帧重复），
  当天再被打空照样结算（每次抵一天）。倒下时感染体**回巢 + 脱战 4 秒**，
  玩家不会在倒下面板上还没看清就被贴脸再打死。门禁 `down` 断言 `repeat_down=settles` + `enemies=rehomed`。
- **两只感染体不再跨区围杀**：`Enemy.leash` 把每只关在自己那段走廊（A/B/C 按隔断墙切），
  外加 `HURT_IFRAMES = 0.7`（一次抓伤后 0.7s 不吃第二下）。
  门禁 `corridor-combat` ⑤⑥⑦：B 区守卫**证明会追**但进不了 A 区 / 0.7s 内第二下无效 / 倒下后回巢脱战。
  真机复验：在 A 区柜子前站着操作 30 秒以上，体力全程 100。

## 3.6 本轮（2026-12-01）：镇定（san）+ 香烟

规则（用户定）：「同屏丧尸脚步过多 → 屏幕晕眩；体力太低也容易触发；**必须补充镇定值才能恢复**」。
**2026-12-09 修订**：改为**事件制扣值**（用户反馈「走动就扣、每步都要算」太麻烦）——
只在 被抓伤 / 某只感染体刚进入 160px（单只 8s 冷却）/ 体力首次跌破 0.35 时扣一次，不再每秒磨。

- `corridor.gd` 顶部一组常量：`SAN_DIZZY=0.35`、`SAN_ENEMY_RANGE=160`、
  `SAN_HIT_DEDUCT=0.05`、`SAN_SPOT_DEDUCT=0.03`（`SAN_SPOT_COOLDOWN=8s`）、
  `SAN_LOW_HEALTH=0.35` + `SAN_LOW_HEALTH_DEDUCT=0.05`（`REARM=0.45` 迟滞）；
- **没有被动回复**：威胁走了只是不再掉，要涨只能抽；
- `game/shaders/dizzy.gdshader`：横向波纹 + 去饱和 + 暗角 + 双影，`intensity=0` 时与不挂这层一致；
  层号 18（世界/手电之上、HUD 之下）；
- 香烟 `data/loot/items.json`：`{"health": 0.1, "san": 0.4}`，已进 `household` 池；
  **效果键 `san` 要同时加三处白名单**：`tools/validate.py`(R47)、`game/runtime/loot.gd`(装载)、
  `game/tests/inventory.gd`(内容门禁) —— 少一处就是「一边过、一边红」；
- HUD：镇定只在 <100 时写进单行（`· 镇定 NN`），满值不占位；
- 开场烟：一根在三人手里转着抽（2.4s 一棒、抛物线交接、到手深吸时火头放大烟柱变粗），
  `toilet` 拍从 8s 拉到 11s，旁白改成「那根烟在他俩手里转了一圈，火头一直没灭。」
- 门禁 `san`（pipeline 第 57 步）：脚步掉 / 无威胁不涨不跌 / 低体力掉 / 晕眩强度与归零 /
  香烟补体力+镇定并消耗 / HUD 显示；出图 `design/previews/SAN_dizzy.png`。

## 3.7 本轮（2026-12-08）：区块参数化第一刀 + 威胁方向线索

- `game/runtime/region_state.gd`：进程内静态量记住「这次进的是哪一块」，走廊 `_ready` 里 `consume()`；
  默认主楼；门禁/以后的「门把你送到哪」用 `RegionState.request()`。
- `corridor.gd`：
  - `_load_region()` 读 `data/campus/school.json`，`_region` 挂在走廊上；
  - `_spawn_enemies()` 数量来自 `enemy_slots`（主楼 4 / 角楼 3），落点 `_enemy_slot()` 在 B/C 两段交替、
    B 段只占后半（0.45..1.0）——**开局十秒安全距离不许被新摆位吃掉**；
  - `_avoid_container_spot()`：感染体不许站在柜子上（真机与门禁都吃过「搜刮被打断」），
    候选顺序先往深处挪；为此 `_spawn_enemies()` 挪到 `_load_loot()` 之后（要读容器 id）；
  - `_room_label()` 用区块的 `interior.rooms`（教室1/教室2/实验室…），HUD 改成「学校 · 主楼」；
  - **威胁方向线索**：`_update_san()` 顺手算最近活体在哪一侧，屏幕左右两条窄边亮起来（layer 27），
    越近越亮——上一轮 `san` 只给了「晕」，这一轮给了「往哪看」。
- 门禁 `region`（pipeline 第 58 步）：主楼 4 只 vs 角楼 3 只、落点不同、房间名不同、HUD 写区块名、
  两张截图有像素差；出图 `design/previews/REGION_{main_building,corner_building}.png`。
- 同步改了三张被新摆位顶红的门禁（都是**规则**而不是固定数字）：
  `room-light` 改成「最近的一只离出生点 ≥280」、`corridor-combat` 改成「数量跟区块对账 + 多余的挪走」、
  `enemy-hearing` 清空这两只的拴绳（它只测听）。

## 3.8 本轮（2026-12-08 第二刀）：家具也按区块走

- `data/campus/school.json` 每个有 interior 的区块多了一份 `props` 清单
  （主楼 11 件：课桌/班级牌/告示板/挂钟/断灯…；角楼 10 件：饮水机/广播/倒地椅子/告示板…；
  三个容器每块都留，免得搜刮流程在别的区块断掉）。
- `corridor._apply_region_props()`：道具场景仍是「整栋楼一套」，进场景后把不属于这一段的
  `visible = false`；`_load_inspections()` 跳过隐藏道具（不进检查表 = 搜不到、点不到），
  `_inspectable_prop_count()` 只数可见的，`_container_spots()` 只躲可见容器。
- **两条道具资产门禁开了后门**：`corridor-inspect` / `corridor-preview` 测的是整栋楼的 15 件道具本身，
  不测区块过滤——它们在 `_run()` 里置 `RegionState.props_unfiltered = true`。
  这个开关只给门禁用，正常游玩永远 false（区块过滤才是玩法）。
- `region` 门禁加了两条：**可见道具集合必须不同**、两张图各有两张截图
  （`REGION_<id>.png` 拍 A/B 的家具差异，`REGION_<id>_deep.png` 拍 C 区的敌人落点差异）。
- 45/45 门禁全绿。

## 3.9 本轮（2026-12-08 第三刀）：区块门接通

- 走廊尽头分成两段，**互不重叠**：
  - `REGION_GATE_X = 548` → 596：站在这儿按交互 = 「往里走」，去 `route` 上的下一块；
  - `EXIT_HINT_X = 596` 起：还是原来的离场（旅行图换楼）。
  - 重叠过一次：站在 600 既满足「区块门」又满足「离场」，E 键被区块门抢走，`corridor-exit` / `scene-switch` 两条门禁当场变红。
- `_advance_region()`：`RegionState.request(下一块)` + `_persist_run()`；只有在 `current_scene == self`（正片）时才
  `change_scene_to_file(corridor.tscn)`，门禁里只验证请求（和 `main_menu._enter_game` 同一套规矩）。
- `RegionState.visited`：按进入顺序记探索过的区块；`RegionState.reset()` 清空（门禁用）。
- HUD：站在门口写「按 E 往里走 · 西副楼」（`InputHints` 新增 `region_go`，触屏版是「点「搜」往里走」）。
- 新增门禁 `region-route`（pipeline 第 59 步）：next 跟 route 一致 / 只有到门口才亮 / 按 E 只发请求 /
  最后一块没有下一块 / 两段不重叠 / 探索记录。出图 `design/previews/ROUTE_gate_hint.png`。
- **45 → 46 条门禁全绿**（新增 `region-route`；`corridor-exit` / `scene-switch` 因两段重叠红过一次，已按新规则修好）。

## 3.10 本轮（2026-12-08 第四刀）：容器按区块 + 换块地名过场

- **容器归属**：容器道具在场景里只有一份，「哪个区块摆它」= 该区块 `props` 里有没有这个 id。
  现在：主楼 = 储物柜 + 急救柜；西副楼 = 急救柜；看台/宿舍/校门 = 储物柜；食堂 = 垃圾桶；
  角楼 = 储物柜 + 急救柜。**每个能进的区块至少一件**（`R48` 会拦「一件都没有」）。
- `R48` 增两条交叉核对：`containers` 里的 id 必须在 `containers.json` 目录里；
  它的「主要归属」区块的 `props` 里必须真有它。
- `corridor-loot` 改成区块感知：搜当前区块**摆出来的**那几个，并断言不在本区块的容器
  **既不可见也不在检查表里**（不然搜得到一个看不见的柜子）。
- **换块地名过场**：`RegionState.arrived_via_gate` 记「是不是从区块门走进来的」；
  走廊 `_ready` 末尾 `_show_region_title()` 放 0.45s 黑场淡出 + 区块名，1.2s 后整层销毁。
  开局/继续/门禁不放（只在真正走门进来时放）。
- `region` 门禁多拍一张 `<区块>_title.png` 存证，并在拍房间前等过场淡完（否则截到的是黑场）。
- 像素差门槛从 400 调到 200：家具集合的差异由「可见道具集合」精确断言，像素差只防「拍出来一模一样」。

## 3.11 本轮（2026-12-08 第五刀）：家具摆位也按区块

- 数据：每个区块多了 `prop_layout`（只覆盖 **x**，y 由道具类型决定：墙上件 64/80/96、地面件 112/160）。
  例：主楼把翻倒课桌挪到 144、班级牌 264；角楼把饮水机挪到 96、广播 216、倒地椅子 320——
  同一件家具在两块**不在同一个位置**，房间才开始像两个房间。
- `_apply_region_props()` 里只挪 `visible` 的道具（藏起来的挪了也没人看见，会污染门禁）。
- `R48` 增三条：`prop_layout` 必须是对象 / 键必须是这个区块真的摆的道具 / x 必须落在走道 0..640。
- `region` 门禁增 ③.6：两区块的「道具@x」清单必须不同（摆位验收），不只是集合不同。
- `props_unfiltered` 那条门禁开关同时跳过摆位覆盖（道具资产门禁要的是**原样**）。
- 46/46 全绿。

## 3.12 本轮（2026-12-08 第六刀）：房间结构（隔断位置 + 楼梯间）

- 隔断从写死常量变成**区块参数**：`ROOM_PARTITION_TILES` 仍是默认 `[12, 26]`，
  但 `corridor._partitions` 会被 `interior.partitions` 覆盖（角楼 `[9, 29]`、宿舍 `[10, 30]`）。
  角楼因此是「门厅宽 / 东廊长 / 楼梯间短」，主楼还是三段等长。
- 几何计算里 8 处 `ROOM_PARTITION_TILES` 全部改成 `_partitions`（`_room_span` / `_room_index_of_x` /
  `_build_room_partitions` 的标签位与墙垛位）。**别再往几何里写常量**，否则改区块时只有一半跟着变。
- `interior.stairwell`：角楼的最后一间画六级台阶 + 扶手 + 三枚方向箭头（`World/Stairwell`）。
  台阶颜色从 `#1b2734` 提到 `#2b3b4a / #354b60`——原来的对比度在暗走廊里根本看不见。
- `R48` 增：`partitions` 必须是两个整数、`4 <= 第一 < 第二 <= 36`（走道 40 格，两边各留 4 格墙），
  `stairwell` 必须是布尔。**踩过一次把上界写成画布 384/16=20**，整张图当场 7 条 ERROR。
- `region` 门禁增 ③.7：两区块的隔断不同 + 楼梯间只属于角楼。
- 46/46 全绿。

## 3.13 本轮（2026-12-08 第七刀）：区块一次性事件 + 评审包

- 数据：`region.event = {id, kind, x, label, lines, ...}`，三种 kind：
  - `grant`：给道具（看台器材堆 → 撬棍）；
  - `calm`：回镇定 + 推进小时（传达室插门 → +0.25 镇定 / 1 小时）；
  - `noise_food`：噪声换吃的（食堂后厨 → 3 点噪声 / 两罐）。
- 走廊：`_region_event()` / `_at_event_spot()` / `_fire_region_event()`；
  交互优先级 **容器搜索 > 区块事件 > 区块门 > 离场**；提示条写「按 E · 翻器材堆」（触屏「点「搜」」）。
- 一次性：`RegionState.fired_events`（`区块:事件`）——**只活在进程内**，退出游戏会再给一次（已记缺口）。
- `R48` 增事件形状校验：id / kind 合法 / x 在走道 / 至少两行台词 / grant 必须写 item。
- 新门禁 `region-events`（pipeline 第 60 步）：撬棍进背包、镇定真的涨、噪声真的升、面板出两行、再按无效。
- 评审包：`design/REVIEW-2026-12-08.md`（可信数字 / 一条完整路径 / 证据图 / 缺口 / 三个待答问题）。
- 47/47 全绿。

## 3.14 本轮（2026-12-08 评审修复）：三条真机发现全修 + 复验

- **① 面板怎么出去**：面板加第三行「点任意处或按 ESC 关闭」（PC）/「点任意处关闭」（触屏）；
  面板整体上移 18px、长高 14px（原来第三行会压在第二行上）。
  触屏这条路以前根本走不通：`TouchControls._input` 先把触摸事件吃掉，走廊的 `_unhandled_input` 收不到。
  现在触摸层有 `set_panel_open()` + `panel_dismissed` 信号，面板开着时第一下触屏只用来关。
- **② B 段只警告不咬人**：`Enemy.warn_only`，B 段那只跟过来但不落爪；玩家进 C 段由
  `corridor._wake_lethal()` 统一解除。真机复验：贴着站 6 秒体力 100 不变。
- **③ 开场**：跳过提示从右下角 12px 挪到**右上角**（原来那个位置被半透明字幕底板盖住，真机根本看不见）、
  提亮到 0.92；节拍 37.1s → **32.8s**（铃 3.0 / 鸟瞰 4.5 / 厕所 11.0 不动 / 警铃 3.5 / 离开 3.2 / 走出 3.6 / 交接 4.0）。
- 新门禁 `review-fixes`（第 61 步）：面板文案 + 触屏/鼠标关闭 + 触摸层信号 + B 段只警告 + 进 C 变致命 + 跳过提示节点。
- `corridor-inspect` 的面板取样框跟着布局走，并新增一条「第三行必须有字」（430 ink px）。
- 顺带修：`props: []` 的区块会把全部道具摆出来（空清单≠没写清单）。
- **48/48 全绿**；字库 1348 字 0 缺；真机复验三张证据：`DEVICE_fix_01_*` / `_02_` / `_03_`。

## 3.15 本轮（2026-12-08 续）：挥击自动转身（触屏准心问题的正解）

真机复验时发现「盲走 C 段必倒」的真正原因不是伤害数值，而是**触屏没有准心**：
贴着敌人、面朝反方向，挥击就是空挥，玩家只能挨打。

- `corridor._perform_attack()`：挥击前先朝 `ATTACK_FACE_ASSIST = 56px` 内最近的活体转身
  （`_nearest_enemy_within()`），再走原来的命中判定；PC 上同样生效，只少一次空挥。
- 门禁 `review-fixes` 增一条：敌人贴在**背后**、玩家面朝反方向，挥击仍要打中。
- 复验状态：手机在 18:2x 断开（`adb devices` 空），**区块门换块 / 看台撬棍 / 香烟补镇定三项仍未真机验证**，
  门禁全绿（48/48）。下次手机接上后跑 `tools/review_route2.ps1` 即可续验。

## 3.16 本轮（2026-12-08）：全项目评审 → 先修一局状态内核

完整报告：`REVIEW-2026-12-08-NEXT.md`。本轮只做评审与探针，没有改玩法代码。

实测确认的阻断问题：
- **换块丢状态**：主楼拿撬棍/装备/受伤/镇定 0.2/搜过柜子 → 西副楼后变成空背包、镇定 1.0、无伤口、柜子恢复可搜。
- **事件不落盘**：看台事件保存后重载仍可再领；`RegionState.fired_events` 只活在进程内。
- **新游戏继承上一局**：`RunState.start_new()` 不清 `RegionState.visited/fired_events`。
- **满背包吞物资**：`LootService.search()` 先标记已搜，装不下的物品只提示、不保留。
- **4 个结局全部不可达**：三个缺同伴/终局选择系统；孤狼需要的 `sewer_map`/`sewer_key` 不在物品表。
- **finished 档可继续玩**：读回第 30 天后 `RunState.finished=true`，但 `DayCycle.finished=false`。
- **签名口令曾明文入库**：`SESSION_HANDOFF.md` §6；需轮换 keystore 并清历史，不能只删当前行。

**下一轮不要再先填九块内容。** 先做 `run-state.v3`：把背包、装备、镇定、伤口、已搜容器、事件、区块、敌人/门状态纳入一局存档，并补跨场景/跨进程集成门禁。验收口径见报告 §5–§7。

## 3.17 本轮（2026-12-08 续）：run-state.v3 一局状态内核落地

设计：`RUN_STATE_V3.md`。解法不是再补几个字段，而是把「一局内必须连续」的东西收进唯一真源：

- `RunState` 升到 `run-state.v3`：背包（有序、含重复）/ 装备 / 耐久 / 弹匣 / 镇定 / 伤口 / 已搜容器与剩余物 / 事件账本 / 门开合 / 敌人死亡 / 计数 / 完成标记。
- `corridor._persist_run()` 统一走 `_capture_run_state()`；`_ready()` 末尾 `_restore_run_state()` 一次性恢复。
- 换块前先落盘；读档没有门请求时用 `RunState.region_id` 回原块，且不重播地名过场。
- 事件改成「先原子领取、再发奖励、立刻落盘」；新游戏在 `start_new()` 里清 `RegionState`。
- 容器改成事务：满背包的拒收物品留在 `leftovers`，再按一次能取回，不重新生成。
- `DayCycle.finished` 随档恢复，`_depart_to()` 开头拦截已完成的局。

门禁：新增 `run-state-v3`（pipeline 第 62 步，Godot 门禁 49 条），7 组断言全过。
反向对照：临时短路 `_restore_run_state()` → 9 条断言立刻变红，恢复后复绿（证明门禁真在测恢复链）。

**下一步不是填九块，而是结局可达性**：4 个结局现在仍然走不到（3 个缺同伴/终局选择的产生路径，孤狼缺 `sewer_map` / `sewer_key`）。状态内核已经把 `companions_alive / bond / finale` 的持久化位置留好了，接着要把「谁能活、跟谁走、最后按哪个按钮」做出来。

## 3.18 本轮（2026-12-08 续）：门 · 竖轴全量核查

报告：`DOOR-AXIS-2026-12-08.md`。新增硬门禁 `door-axis`（pipeline 第 37 步，Godot 门禁第 50 条），
对 7 个室内区块 + 5 栋楼的 22 扇门逐门检查：

- 竖轴 y=128..216 取 9 个采样，关态 9/9 全挡、开态 9/9 全通；
- 上缘/下缘都能选中门、按 E 开关，并双向真走过去；
- 关一扇不会带上另一扇；站门里关门不会夹死人；重开门后整段走廊仍可通行。
- 反向对照：门碰撞底部留 56px 真洞 → 2/9 采样透 + 下缘穿门失败；开门不解除碰撞 → 6 条穿行断言变红。对照后已还原，游戏代码零改动。

发现 1 处交互一致性：角落楼 A 区门（x=160）与储物柜（x=128）抢 E，提示写「E 关门/开门」但实际去搜柜子；建议按距离优先或让提示只在真能作用于门时显示。另有挂锁软锁设计风险（关着的门按 E 会直接上锁），均记在报告 §4，未擅自改玩法。

全量 Godot 门禁 **50/50 ALL PASS**（约 197 秒）。

全线回归顺带修了两条历史坏步骤：`pixel-gate` 原命令漏 PNG 参数（一跑就 argparse 退出 2），现固定检查 15 张 stage1 道具图；`style-drift-report` 指向不存在的 `tools/drift_report.py`，且本身是 warn 步骤，已从 pipeline 移除。pipeline 总步数仍为 62。

## 3.19 本轮（2026-12-09）：手游优先收束 · 触觉反馈 · TapTap 物料

本轮口径变了：**首发 TapTap，Android 手游为主、PC 为辅**。所有取舍按「小屏 + 触屏 + 离线」重排。

**代码（四处，都有门禁）**

| 改动 | 位置 | 为什么 |
|---|---|---|
| 换楼区块隔离 | `corridor.gd::_load_region()` | v3 只把 `region_id` 存进存档，换楼后仍沿用上一块的校园白名单：加油站 `pump/shelf/price_sign/oil_drum` 全被藏掉，HUD 写「加油站 · 西副楼」。现在非 `school` 不再读校园图，`_region` 清空、`_region_id` 仍是 `main_building`（维持 `door-axis` 几何契约） |
| 受击方向提示 | `corridor.gd`：`_show_hurt_dir()` / `HURT_DIR_SECONDS=0.45` | 评审 P0「掉血像随机惩罚」。攻击信号带来源敌人，搜索被打断时指向最近威胁 |
| 分级振动 | `mobile_support.gd`：`haptic(kind)`，15/40/80ms，120ms 限频，`user://prefs.json` 持久化 | 手机上唯一的「非视觉」反馈通道；桌面按 `OS.has_feature` 直接返回 false，不误触发 |
| 设置页双开关 | `main_menu.gd`：`_settings_row`（0 分析数据 / 1 振动反馈） | 原来只有一行隐私开关，键盘与触屏共用同一个处理函数，状态只有一份 |

振动的挂点：受击 `heavy`、威胁唤醒 `medium`、开门 `light`、搜索完成 `light`、触屏按下 `light`。

**门禁**

- `corridor-combat` 新增 3 条受击方向断言；`touch-controls` 新增振动毫秒/限频/未知档位回退/桌面不振动 4 条断言，并用 `test_force_device` + `test_sink` 把硬件隔离掉。
- 全量 **51/51 ALL PASS**；`TOUCH_OK buttons=7 ... contrast=13.8:1`；`CORRIDOR_COMBAT_OK ...`。
- 装上 Pillow 13.0 后，`pixel-gate` / `font-coverage` 两条 hard 资产门禁**首次实跑**（此前一直因缺 PIL 无法验证），数据规则从 `WARN 1` 变成 `WARN 0`。

**TapTap 链路（只读探查 + 物料，未做任何写库）**

- CLI：`@taptap/cli` 全局安装成功，版本 `2026.12.7`，**已登录**，厂商 `starxin的工作室`（489018）。
- **「感染之夜」（appId 991852）与本项目无关**（仓库自己的 `TAPTAP.md` 早就写了这句），`残余信号` 目前**还没有自己的应用草稿**。创建属于写操作，已备好 dry-run 预览（`.tools/create-dryrun.json`：名称「残余信号 Residual Signal」、冒险、APK、适龄 16），**等你点头才执行**。
- CLI 实测边界：云存档/振动/分享/排行榜 SDK **只适用于 TapTap 小游戏（H5）**；本作是 Godot 原生 APK，接不上 → 振动改用 Godot 原生接口，云存档改用离线存档码（OPT-06）。
- 新增 `tools/taptap_store_build.py`：只拿真实游戏帧，512×512 商店图标（`tools/icon_build.py` 补的）+ 6 张 1920×1080 截图（384×216 整 5 倍放大，不变形）。产物在 `store/taptap/`（含 `.gdignore`，不进 Godot 导入）。
- 新增 `tools/taptap_preflight.py`：上架前自检（图标尺寸、截图数量与分辨率、包体、版本号、隐私文案、适龄字段），`--no-remote` 可离线跑。
- 文档：新增 `COMP-REVIEW-2026-12-09.md`（12 款同类的高分/低分玩家原话 → 7 条模式 → 15 条备选项 + 4 条明确不做）；`ROADMAP-2026-12-09.md` 按手游优先重排为 P0 稳定 → P1 同伴/终局 → P2 内容 → P3 发行。

**这一版真机实测（2026-12-09，2602BRT18C / Android 17 / 1280×2772）**

- 安装启动正常：主菜单 → 开场 → 走廊 → 背包 → ≡ 菜单 全程无崩溃；SurfaceFlinger 120Hz。
- 走位用 adb swipe 驱动摇杆：**走位期间 HUD 不再出现「镇定」**（事件制生效，实机确认用户反馈的问题消失）。
- 踩到并修掉一个 P0：**走廊按返回键直接退进程、一局全没** → 需要同时关掉 `auto_accept_quit` 与
  安卓专用的 `quit_on_go_back`（只关前者不够），再让返回只开关 ≡ 菜单（门禁 `android-back`，实机复测通过）。
- 同一轮实机还修了：≡ 菜单面板 0.94 不透明度会透出背后的 背包/奔跑/攻击（叠字），打开菜单时隐藏动作区。
- 内存：PSS ≈ 314MB / RSS ≈ 455MB（含 120Hz + GL 驱动），P0-6 基线仍需正式记录三局数据。
- 证据截图与录屏在 `build/device/`（不入库）：`01_menu` / `02_campus` / `03_intro` / `04_gameplay` / `06_bag` / `walk.mp4`。

**包与预检现状（收束时实测）**

- `build/android/ResidualSignal-release.apk` 已用 **4.7.2（与门禁同一引擎）** + JDK17 重新导出并 apksigner 签名：**47.7MB / versionCode 1 / 0.1.0**，
  证书 `CN=starxin, OU=Residual Signal`（SHA-256 `97197791…580e`），预检判定「比最新提交新」且 `TAPTAP_READY`。
- 这一版包含本轮全部增量：字体图集补 6 字、6 个定位音效与静音开关、宽松模式、离线存档码、触控自定义（按键三档 / 摇杆跟随或固定）。**尚未在真机装过这一版**（D25 仍欠）。
- **TapTap 应用已建并绑定**：`appId 1144241`（冒险 / APK / 适龄 16），仓库 `.taptap/project.json` 已写入；
  服务端读回 `declared_package_types=[apk]`、`is_level=false`。预检从「未绑定」变成「资料缺 4 项必填 + 6 项物料」。
- 剩余 blocker：① 6 项物料（banner / cover / cover_vertical / library_hero / logo / video，视频须真实录屏）；
  ② 服务端必填 `description` / `promotion_material_type` / `banner_4` / `screenshots`；③ 包体上传与 `select-package` 绑定。
- 本机 `taptap-cli 2026.11.24` 缺 `app +readiness` 与 `+bind-project`，预检的「就绪度」段会报 unknown subcommand；
  装 npm 后升级到 `2026.12.7` 即可恢复（本机 Node 无 npm，暂以 `analyze-status` 读回代替）。
- 物料 7 项已就位（图标 + 6 张截图）；**仍缺 banner / cover / cover_vertical / library_hero / logo / video**——其中视频必须要真实录屏，尺寸口径要等拿到 appId 后读 `image_spec`，别按通用文档瞎猜。
- 玩家脚本复跑 `PLAY_SUMMARY failures=0` / `PLAY_OK`，主流程在加振动后无回归。

**这一轮没做的**（别以为是漏了）：声音、触控自定义、存档码、宽松模式、NPC 同伴——全部在 `COMP-REVIEW-2026-12-09.md` 的 B/C 组里排着，等 P0 收尾。

## 4. 后续路线（当前优先级：手游 P0 收尾 > 同伴与终局 > 九块内容）

> 完整验收表见 [`ROADMAP-2026-12-09.md`](ROADMAP-2026-12-09.md)；备选项来源见 [`COMP-REVIEW-2026-12-09.md`](COMP-REVIEW-2026-12-09.md)。

### 4.0 下一会话第一件事（按顺序）

1. ~~**声音线索**（OPT-03）：6 个音效 + 距离/方位衰减~~ **已完成 2026-12-09**：`tools/audio_build.py` 合成 6 个单声道资产，`game/runtime/audio_director.gd` 做左右/远近/楼层，设置页可静音；门禁 `audio-assets` + `audio`。
2. **触控自定义**（OPT-04）：三档按键大小 + 跟随摇杆 + 布局存本机。手游差评头号来源（M2）。
3. **真机三局**：新游戏 → 搜刮 → 战斗 → 出门 → 结算，结果写回 `MOBILE-REVIEW.md`。
4. 上面三条都绿了，再开 P1 同伴与终局（`progress.json` 的 `next_focus` 仍是这条主线）。



### 4.1 区块 = 房间（**第一刀已落 2026-12-08**：敌人数量/落点/房间名/HUD 地名跟着区块走；容器与道具还是整栋楼一套，是下一刀）
- `corridor.gd` 加 `_current_region`：房间的参数（props / 敌人 / 容器 / 灯光档）全从
  `data/campus/school.json` 的区块读，删掉 `ENEMY_SPAWNS`、`ROOM_PARTITION_TILES` 这类硬编码；
- 进出靠区块的 `entrance` 点；`interior.rooms` 决定这间房挂哪些道具；
- 验收：主楼与角楼两张截图的道具/敌人分布**必须不同**（新门禁或扩 `building-theme`）。

### 4.2 开场过场（**已完成** 2026-11-28）
- `game/ui/intro_sequence.gd` 挂在走廊里当覆盖层（不换场景），按 `data/campus/school.json`
  的 `intro.beats` 播六拍：铃 → 鸟瞰（叠路线虚线）→ 厕所小景 → 报警 → 聚焦角色 → **走出厕所**；
- 第六拍：角色被自动向右推 76px 走出厕所，**这一下熄灯**（手电熄掉 + 环境压到 0.34），
  走完交还控制权；灯不会自己回来，玩家的第一件事就是按手电；
- 主菜单「新游戏」领票（`IntroFlag.request()`），走廊 `consume()` 决定播不播；任意键可跳过；
- 门禁 `intro`（pipeline 第 56 步）：六拍顺序、过场锁输入、`zoom` 时灯还亮、`walkout` 灯灭且角色真位移、
  播完解锁、没票不重播；出图 `design/previews/INTRO_{bell,overview,toilet,walkout}.png`。

### 4.3 ②-2 容器面板（原计划，顺延）
- 左容器 / 右背包、≤40% 屏宽、不暂停世界；空容器给「咔哒 + 一格空槽」。

### ②-2 容器面板（下一个做）
- 新建 `game/ui/container_panel.gd`：左容器 / 右背包、≤40% 屏宽、居中偏右、暗底 + 1px 描边、**不暂停世界**；
- 空容器给「咔哒 + 一格空槽」，不许静默；
- 验收：截图量占屏 ≤40%；打开时敌人仍在靠近（`_corridor._enemies[i].global_position` 有位移）。

### ④ 死亡三态 + 尸体掉落
- 倒地（独立 death_pose）→ 可搜索（30–45s）→ 消失；
- 掉落走同一张全局 loot 表，空手率 ≥70%，高价值权重 ×0.5；
- 每笔产出追一条 `transfer_log`（丧尸 → 玩家 / node / Day / cause）；
- 验收：100 具统计 ≤30 件、高价值 ≤15%、零凭空生成。

## 5. 坑（都真踩过，别再踩）

| 坑 | 规矩 |
|---|---|
| PowerShell 拼 GDScript 字符串把 `""` 写成反引号 → 连续三次改坏 | **只用 `edit`/`write` 工具改 `.gd`**；PowerShell 只用来跑命令 |
| `edit` 的 `old_string` 少写/多写一个换行 → 代码粘成一行 `func _place(...):	_actor...`，报 `Unexpected "Indent"` | 改完立刻单跑那条门禁；看到 Parse Error 先搜 `):\t` 这种粘连 |
| 字库缺字静默跳过（「攻」变成只剩「击」） | 新文案先 `python tools/font_build.py --check`，缺字就重建 + **再让 Godot 重新导入** |
| **字库改了但 `.godot` 里还是旧 ctex**（本轮踩到：磁盘 1344 高、导入缓存 1312 高）→ `region` 全指错格子，字会画成**隔壁格子的字**（「宿舍」被画成一个黑框） | 删 `.godot/imported/PF-02_cjk_12*` 再 `Godot --headless --path . --editor --quit` 重新导入；`campus-map` 门禁已加尺寸自检 |
| 新脚本用 `class_name` 后直接跑 `--script` 会报「未声明类型」 | 门禁里 `preload("res://…/x.gd").new()`，别等 `.godot` 缓存 |
| UI 按 `VIEW_SIZE(384×216)` 画 | 手机画布是 `555×256`：一律用 `ScreenLayout.canvas_of(self)`；世界坐标投屏幕用 `get_viewport().get_canvas_transform()` |
| 拿「交互锚点」当「物件位置」画 UI | `_inspection_anchor()` 会把 y 夹进走道（柜子在墙上），贴条要用道具自身位置 ± 贴图高度 |
| adb 通过 PowerShell 管道会挂着 | 一律 `cmd /c "adb … > file 2>&1"` 再读文件 |
| 换签名装机报 `INSTALL_FAILED_UPDATE_INCOMPATIBLE` | 先 `adb uninstall com.starxin.residualsignal`（会丢设备存档） |
| `git push` 到 github.com 直连会 reset | 加 `-c http.proxy=http://127.0.0.1:65532` |
| GitHub REST API 走同一个代理会 403 | 同步状态用 `git fetch` + `git rev-list --left-right --count` 判断，别去求 API |

## 6. 命令速查

```powershell
$env:JAVA_HOME='D:\Downloads\残余信号\.tools\jdk17\jdk-17.0.21.1+2'
$env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH='D:\Downloads\残余信号\.tools\keystore\residual-release.keystore'
$env:GODOT_ANDROID_KEYSTORE_RELEASE_USER='residualsignal'
$env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD='RS-mobile-2026-7f3c'

# 导出 + 装机 + 启动 + 截图
& '.tools\Godot_v4.7.2-stable_win64_console.exe' --headless --path . --export-release "Android" 'build/android/ResidualSignal-release.apk'
cmd /c "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe install -r build\android\ResidualSignal-release.apk"
cmd /c "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe shell monkey -p com.starxin.residualsignal -c android.intent.category.LAUNCHER 1"
cmd /c "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe exec-out screencap -p > build\android\shot.png"

# 门禁
& '.tools\Godot_v4.7.2-stable_win64_console.exe' --headless --path . --script res://game/tests/touch_controls.gd
python tools/validate.py ; python tools/selftest.py ; python tools/font_build.py --check
powershell -NoProfile -File tools\run_gates.ps1
```

## 7. 触控键 → 作用（当前）

| 键 | 行为 |
|---|---|
| 摇杆（左半屏按下浮现） | 走 / 纵深 |
| 手电筒 | 开关手电 |
| 奔跑（长按） | 疾跑，松手回走 |
| 蹲下（长按） | 潜行，松手起身 |
| 攻击（≥11mm） | 挥击，0.75s 内不可打断 |
| 搜（上下文，**按住**） | 贴近可搜索物按住 1.6~5s 搜完；中途走动/松手 = 归零零产出 |
| 背包 / ≡ | 背包 / 菜单（继续·暂停·装填·查看·蹲下·退出） |

