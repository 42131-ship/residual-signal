# 项目评审 · 2026-12-08 · 先修可持续推进的内核

> 评审对象：`42131-ship/residual-signal`，本机 Godot 4.7 环境，远端基线 `837db5c`。
> 方法：读目标/进度/技术债/现有评审 → 追踪真实状态流 → 运行只读探针 → 复核数据与 CI。
> 结论先行：**原型已经可玩，但还不能安全地继续扩内容。当前首要欠账不是“九块内容不够”，而是跨区块、跨存档、跨周目的一局状态没有真正持久化。**

## 1. 本次复核的基线

| 检查 | 结果 |
|---|---|
| `python tools/validate.py` | 48 条，ERROR 0 / WARN 0 / SKIP 0 |
| `python tools/selftest.py` | 25 个坏夹具全部开火，通过 |
| `python tools/font_build.py --check` | required=1348，glyphs=1348，missing=0 |
| Godot 全量门禁（本机当日实跑） | 48/48 ALL PASS，约 3 分 11 秒 |
| Windows debug 导出 | 成功，实际启动退出码 0 |
| Android debug 导出 | 成功，apksigner v2/v3 通过，包名 `com.starxin.residualsignal` |
| 真机 | 当前 `adb devices` 为空，本轮未复验 |

门禁证明“现有断言成立”，不证明“一局状态连续”。本次探针专门检查了后者。

## 2. 阻断级发现

### R1 · P0 · 换区块会清空背包、镇定、伤口与容器记录

**位置**
- `game/scenes/corridor.gd::_ready()`：每次进入都新建 `InventoryService`、`StatusService`、`LootService`。
- `game/scenes/corridor.gd::_advance_region()`：通过重进 `corridor.tscn` 完成换块。
- `game/runtime/run_state.gd`：没有 inventory / san / status / searched containers 字段。

**实测证据**（评审探针，主楼 → 西副楼）：

```text
REVIEW_BEFORE inventory=["crowbar"] san=0.20 wound=1 locker_can_search=false
REVIEW_AFTER_SWITCH inventory=[] san=1.00 wound=0 locker_can_search=true
```

**影响**
- 玩家过门后物品、装备、伤口、镇定全部丢失。
- 已搜柜子恢复，可反复刷物资，与 README 的“剧情模式永久为空”直接冲突。
- 敌人也会随场景重建，已击杀状态不保留。
- 现有 `region-route` 只验证“请求了下一块”，没有验证“同一局状态连续”，所以门禁全绿仍会漏掉此问题。

**修复方向**
- 新建一局级 `RunState`（或 `SessionState`）作为唯一真源，场景只读取/提交变更。
- 区块导航是“切换场景内上下文”，不是“重置一局”。

**验收**
- 主楼拿撬棍并装备 → 西副楼后：物品、装备、耐久/弹匣、镇定、伤口、已搜容器、已杀敌均保持一致。
- 重载同一区块不刷新资源，不重置战斗状态。

### R2 · P0 · 一次性事件与区块状态没有落盘，新游戏还会继承上一局

**位置**
- `game/runtime/region_state.gd`：`visited`、`fired_events` 均为进程内静态数组。
- `game/runtime/run_state.gd::new_run()`：不重置 `RegionState`。

**实测证据**：

```text
REVIEW_EVENT_BEFORE_SAVE fired=true
REVIEW_EVENT_AFTER_RELOAD fired=false loaded_day=0
REVIEW_NEW_RUN visited=["grandstand"] fired=["grandstand:gear_stash"]
```

**影响**
- 退出重进可重复领取撬棍、食物与镇定。
- 新游戏继承上一局的区块探索/事件记录。
- “一次性事件”当前只是“本次进程内一次性”。

**修复方向**
- `fired_events`、`visited_regions`、`current_region` 进入存档；`RegionState` 降为请求/过场用的薄上下文。
- `RunState.start_new()` 必须同时重置所有一局级静态状态。

**验收**
- 领取事件 → 保存 → 杀进程 → 继续：不能再次领取。
- 完成一局后新游戏：事件、探索、背包、区块全部清空，仅保留结局档案与设置。

### R3 · P0 · 公开发布签名口令已写入仓库

**位置**
- `design/SESSION_HANDOFF.md` §6：release keystore 路径、用户名与明文口令。
- 仓库当前为 public。

**影响**
- 任何能读取仓库的人都可能获得 APK 更新签名能力；若该 keystore 已用于发布，等同于发布密钥泄露。
- 只删除当前文件不够，Git 历史仍会保留。

**处理**
1. 立即轮换/作废该 release keystore，生成新 keystore；已上架包需按平台规则处理签名迁移。
2. 从文档移除明文口令，改为秘密存储/环境变量引用。
3. 清理 Git 历史前先备份并协调所有克隆；必要时先将仓库改为 private。
4. 增加 secret scanning，避免再次提交。

**验收**
- 全历史与当前树均不含口令/私钥；新签名可导出、可安装，旧签名不再具备发布能力。

### R4 · P0 · 4 个结局当前全部不可达

**位置**
- `data/endings/school.json`
- `game/scenes/corridor.gd::_ending_context()` / `_evaluate_ending()`
- `game/runtime/run_state.gd`

**证据**
- `military`：需要 ≥2 同伴、bond≥0.8、`hold_broadcast`；游戏中没有同伴招募/死亡/bond 写入，也没有终局选择写入。
- `betrayal`：需要 `finale="hide_in_infirmary"`；没有终局选择系统。
- `body_double`：需要 `finale="send_decoy"` 且丢过同伴；两套系统均未实现。
- `lone_wolf`：需要 `sewer_map` 或 `sewer_key`；`data/loot/items.json` 中两者都不存在。
- `endings.gd` 使用手工构造的 context 证明“判定函数正确”，没有证明“正常游玩能获得这些 context”。

**影响**
- 30 天循环可能没有任何结局解锁，1.0 的“4/6 条结局可达”目标目前不成立。
- 继续加事件卡不会自动解决，因为缺的是同伴、终局选择与物品投放链路。

**修复方向**
- 先做最小可达闭环：补齐物品投放 + 一个可玩的终局选择 + 一个同伴/羁绊来源；或临时收起不可达结局，避免假完成。
- 新增“从新游戏正常游玩到每个结局”的集成门禁，而不是只测判定函数。

**验收**
- 每个已声明结局都有一条从新游戏出发、不靠测试注入状态的可达路径。

## 3. 高优先级问题

### R5 · P1 · 已完成的 30 天存档继续后会回到可玩的第 30 天

**实测**：

```text
REVIEW_FINISHED_LOAD run_finished=true daycycle_finished=false day=30
```

`RunState.finished` 被读回，但 `corridor._ready()` 只恢复 `day/sediment`，没有恢复 `DayCycle.finished`，也没有在 finished 时进入结局/档案界面。

**验收**：finished 档继续后直接进入终局/档案，不再生成新一天。

### R6 · P1 · 背包满时搜索会永久吞掉未拿走的物资

**位置**
- `game/runtime/loot.gd::search()`：先 `_searched[id]=true`，再生成物品。
- `game/scenes/corridor.gd::_search_container()`：装不下的物品进入 `rejected`，仅提示“剩 N 件没拿”，但不保留剩余物。

**实测**：

```text
REVIEW_FULL_INVENTORY total=10 container_can_search=false
```

**验收**：背包满时要么拒绝开始搜索，要么把未拿物品留在容器中；容器不能永久清空。

### R7 · P1 · CI 不运行 Godot 门禁，且文档中的引擎版本已分裂

- `.github/workflows/rules.yml` 只跑 Python 规则、自测与 GDScript 结构检查。
- 真渲染门禁只在本机 PowerShell 跑；CI 绿不代表游戏能启动。
- 文档同时出现 4.7 / 4.7.2，`export_presets.cfg` 仍写旧机路径与旧版本说明。

**方向**：至少加一条 Linux headless smoke + 关键 runtime 门禁；引擎/模板版本统一并写入可复现环境文件。

### R8 · P1 · 音频完全未实现

- `art/` 下没有 ogg/wav/mp3。
- `game/` 中没有 `AudioStreamPlayer` 或播放调用。
- 目标仍要求 6 个音效；当前版本没有脚步声、搜索声、命中声、警报声、UI 声与环境声。

**方向**：先做最小 6 音效 + 音量/静音设置，不追求完整混音。

### R9 · P2 · Android 分析数据仍固定上报为 Windows/PC

`game/runtime/tapdb_service.gd::_common_fields()` 返回注册表里的 `os="Windows"`、`device_model="PC"`，没有读取 Android 平台。Android 用户会污染平台数据。

**验收**：同一构建在 Windows/Android 分别得到正确平台字段，且不新增 PII。

### R10 · P2 · 文档数字与真源不一致

- README：54 步 / 41 门禁 / 47 规则。
- `progress.json`：61 步 / 48 门禁 / 48 规则。
- `SESSION_HANDOFF.md` 顶部仍写 44 门禁，后文已到 48。
- `REVIEW-2026-12-08.md` 写 47 门禁、1344 字。

**方向**：README/交接文档只保留链接与少量稳定事实，动态数字由 `progress.json` 生成或明确标注“以该文件为准”。

## 4. 内容与系统缺口（按依赖排序）

| 顺序 | 缺口 | 为什么现在不能先做 |
|---|---|---|
| 1 | 一局状态持久化 | 现在加内容会放大丢物品/可刷物资问题 |
| 2 | 结局可达性 | 1.0 目标尚未成立 |
| 3 | `mode` / ModePolicy | 无尽模式会引入“不存档/死亡重置”的第二套状态规则，必须先有一局状态内核 |
| 4 | L0 Fact/Assertion 分离 | 读档冲突与叙事回溯依赖稳定事实层，应在存档 schema 稳定后做 |
| 5 | echo-door / 门状态 / transfer_log | 属于跨场景持久化的同一批字段，应与 R1/R2 一起设计 |
| 6 | 九块独特内容、≥40 卡、5 楼独立文本 | 内核稳定后扩内容才可验收、可回滚 |
| 7 | 死亡三态、尸体掉落、容器面板 | 依赖 transfer_log 与容器剩余物模型 |
| 8 | Stage 3–5 观感线 | 手感与内容结构未定，当前改 UI 容易返工 |

## 5. 推荐执行路线

### 阶段 A · 安全止血（先做）
- 轮换 release keystore，清理签名口令历史。
- 撤销已贴入聊天的 GitHub PAT 并换新。
- 明确仓库 public/private；若暂不想公开设计文档与构建流程，先改 private。

### 阶段 B · W1 一局状态内核（下一个编码任务）
把 `RunState` 升级为可承载完整一局的 schema，建议至少包括：

```text
schema / run_id / mode
day / sediment / finished
current_building / current_region / visited_regions
inventory / equipped / weapon_durability / magazine
health / san / statuses / clock_hours
searched_containers + remaining_items
fired_events
enemy_states / door_states
world_vars / seed
```

要求：
1. `run-state.v2 → v3` 迁移，旧档不丢。
2. 场景退出、换块、读档都通过同一个提交入口。
3. `RegionState` 不再拥有一局真相。
4. 新游戏清空一局状态，保留结局档案、设置与同意记录。

**阶段验收**：一条路线连续走完 9 块，背包/状态/事件/容器/敌人不重置；保存重启后结果一致；新游戏不继承。

### 阶段 C · 30 天闭环与结局
- 完成终局选择、同伴/羁绊最小链路、缺失道具投放。
- 为每个结局写“正常游玩可达”集成测试。
- 处理 finished 档与第 30 天收束。

### 阶段 D · 工程与真机
- CI 加 Godot headless 关键门禁；统一 4.7.x 引擎与模板。
- 真机复验区块门、三个事件、香烟补镇定、触屏战斗。
- 补 6 音效、Android 平台字段、版本号/发布 checklist。

### 阶段 E · 内容扩容
- 九块各自的主题目标、敌人组合、事件与容器内容。
- 18 → ≥40 事件卡，5 楼独立检查文本与容器池。
- 死亡三态、尸体掉落、容器面板、echo-door。

## 6. 明确不建议现在做

- 不建议先把 route 九块全部填满：当前换块会丢状态，内容越多，返工与不可解释 bug 越多。
- 不建议先做无尽模式：它需要独立的死亡/存档规则，会被当前 schema 问题放大。
- 不建议先重做 HUD/地面/前景：内容结构与交互尚未定型。
- 不建议用“提高门禁数量”代替集成验收：需要新增的是跨场景、跨进程、正常游玩路径测试。

## 7. 下一轮可直接领取的 5 件事

1. **设计并实现 `run-state.v3` 迁移**，先覆盖 R1/R2/R5/R6 涉及字段。
2. **把 `RegionState` 改成薄上下文**，所有一局级数组迁入 RunState。
3. **新增跨场景集成门禁**：主楼拿物/受伤/镇定下降/搜柜 → 西副楼 → 状态不丢。
4. **新增存档重启门禁**：事件不重复、新游戏清空、finished 档正确收束。
5. **修结局可达性**：先补齐 `sewer_map`/`sewer_key` 与终局选择，再决定同伴系统的最小实现。

## 8. 本轮结论

**这份项目的工程底座已经不差：引擎、导出、规则、字库、原子写都能跑。真正缺的是“一局游戏”的连续性与可达性。**

建议把“整体 57%”理解为“原型功能覆盖度”，不要理解为“距离可发布 57%”。按当前证据，发布阻断项是签名安全、状态持久化与结局可达；这三项没解决前，扩内容只会把技术债摊得更大。
