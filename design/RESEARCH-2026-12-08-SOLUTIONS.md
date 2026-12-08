# GitHub 成熟方案调研：一局状态、存档、背包与事件（2026-12-08）

## 1. 结论先行

本轮针对 `REVIEW-2026-12-08-NEXT.md` 中的 P0/P1 问题调研了 GitHub 上的 Godot 4 项目，并实际下载、用本机 Godot `4.7.stable.official.5b4e0cb0f` 导入或运行了重点候选。

**没有找到一个插件可以直接替换现有架构并自动解决全部问题。** 当前最需要的是“一局状态所有权”，而不是再多一个存档文件读写器。

建议组合：

1. **保留项目自己的 `SaveStore` 作为唯一磁盘写入层**。它已经具备三槽、原子写和版本字段，不宜再叠加重载的 Save 插件。
2. **借鉴 SaveFlow Lite 的状态所有权和分域存档模型**：一局状态、场景状态、运行时实体分别保存；是否直接引入放在隔离分支做 spike，不作为 P0 前置。
3. **事件去重先内建 `completed_event_ids` / `claimed_event_ids` 账本**。QuestManager 可以后续承担复杂任务树，但一次性事件不需要为了它引入整套插件。
4. **背包继续使用现有数据模型，借鉴 GLoot 的容器事务和序列化测试**。只有当格子/重量/装备系统确实需要时，再评估替换为 GLoot。
5. **终局条件使用数据驱动条件表**。现成 Dialogue/Quest 项目可以提供条件与效果的拆分方式，但候选项目成熟度不足，不建议当前直接依赖。

## 2. 筛选标准

- Godot 4.x，最好能在 Godot 4.7 导入或运行。
- 许可证明确，允许商用和修改。
- 有发布版本或可核实的持续维护记录。
- 能解决评审中的具体问题：跨场景状态、事件幂等、容器剩余物、结局条件、存档版本。
- 不引入与当前 `.gdskills`、`pipeline.json`、48 条门禁冲突的第二套全局状态。

## 3. 重点候选

### 3.1 SaveFlow Lite —— 最接近当前 P0 的架构方案

- 仓库：https://github.com/IndieShade/saveflow-lite
- 版本：`v1.0.7`，调研提交 `27e2b89`（2026-07-27）
- 许可证：MIT
- 规模：14 stars / 0 forks（截至 2026-12-08）
- 要求：Godot 4.6+
- 状态：有 release、文档和 demo，但项目较年轻。

它把存档拆成三类来源：

| 来源 | 适用对象 | 对本项目的价值 |
|---|---|---|
| `SaveFlowNodeSource` | 玩家、箱子、门、NPC 等场景对象 | 保存已搜容器、门状态、对象导出字段 |
| `SaveFlowTypedDataSource` / 自定义 Source | 背包模型、任务日志、世界进度表 | 保存跨场景的一局状态 |
| `SaveFlowEntityCollectionSource` | 当前房间敌人、掉落物、临时实体 | 保存动态敌人和掉落集合 |

还提供 `SaveFlowScope` 做分域恢复顺序、槽位元数据、JSON/二进制格式、安全写入和 last-known-good 备份。

**实测：**

- Godot 4.7 首次导入出现 3 个图标资源加载错误；第二次导入干净，无脚本解析错误。
- 自定义探针保存并回读以下嵌套状态成功：当前区块、背包及耐久、镇定、伤口、已搜容器、一次性事件、`finished`。
- 输出：`SAVEFLOW_SAVE=true`、`SAVEFLOW_LOAD=true`、`SAVEFLOW_ROUNDTRIP=true`。

**风险：**

- 年轻项目，14 stars 不足以证明长期维护质量。
- 它是“存档编排框架”，不会自动决定哪些字段属于一局状态，也不会自动解决新游戏重置。
- 编辑器插件、Source/Scope 和 EntityFactory 有学习成本；当前项目已有门禁和存档层，直接全量接入可能得不偿失。

**建议：** 作为 `run-state.v3` 的设计参考；在隔离分支做一个最小 spike，只验证“TypedDataSource + 一个房间 NodeSource + 动态敌人集合”。如果代码量明显高于自建 DTO，则只借鉴模型，不引入运行时依赖。

### 3.2 GLoot —— 背包与容器内核最成熟

- 仓库：https://github.com/peter-kish/gloot
- 版本：`v3.0.2`，调研提交 `6b09b87`（2026-07-14）
- 许可证：MIT
- 规模：999 stars / 49 forks / 41 个 release（截至 2026-12-08）
- 要求：Godot 4.4+

能力包括物品堆栈、原型继承、网格/重量/数量约束、物品槽、背包间转移，以及所有核心类的 `serialize()` / `deserialize()`。

**实测：**

- Godot 4.7 导入无解析错误。
- 运行自带测试场景：**129 项测试，`All passed`**。
- 测试退出时有清理警告：46 个 ObjectDB 实例和 1 个资源仍被引用。测试断言通过，但上游测试自身的退出清理不够干净。

**对本项目的价值：**

- 容器和背包可以各自持有独立 `Inventory`，通过转移 API 完成“拿走部分物品”，从结构上避免“标记已搜但物品消失”。
- 物品属性可以携带耐久、弹匣、改装等运行时数据。
- 序列化输出为 Dictionary，可以嵌入现有 `SaveStore` 的 JSON payload。

**风险：**

- 当前项目是简单列表背包，直接替换会触及 UI、装备、掉落、门禁和存档结构。
- GLoot 是 Node 插件，跨场景持久化仍需项目自己决定 Inventory 的归属和生命周期。
- 背包 UI 较通用，与当前像素风 UI 不一致，可能只需使用核心数据层。

**建议：** 当前不直接替换。先把现有容器搜索改成事务式转移，并补“满背包不吞物资”的门禁；如果后续需要格子、重量或复杂装备，再在隔离分支评估 GLoot 核心层。

### 3.3 QuestManager —— 事件与任务状态可序列化，但不是一次性事件的最简解

- 仓库：https://github.com/Rubonnek/quest-manager
- 版本：`v1.3.2`，调研提交 `8fe88bc`（2026-06-07）
- 许可证：MIT
- 规模：202 stars / 7 forks（截至 2026-12-08）
- 要求：Godot 4.2.1+

提供任务树、接受/拒绝/完成/失败/取消状态、条件 Callable、进度、调试器和序列化。

**实测：**

- Godot 4.7 导入无解析错误。
- 自定义探针通过：完成任务后序列化，新 `QuestManager` 恢复 completed 状态；全新管理器没有旧任务。

**关键限制：**

- 完成/失败条件使用 `Callable`，不能直接写入 JSON。
- 正确流程是保存前 `clear_conditions()`，加载后重新绑定条件；否则恢复出来的是“状态”，不是“可继续运行的规则”。
- 对“看台撬棍已领”“传达室镇定已用”这类一次性事件，引入完整任务树偏重。

**建议：** 复杂任务线再考虑。一次性事件优先在 `RunStateV3` 中保存字符串 ID 集合，并用 `claim_event(event_id) -> bool` 做原子幂等判断。

### 3.4 Addon Save / SaveState / Persistence Node —— 只解决磁盘层

| 项目 | 许可证 | 现状 | 判断 |
|---|---|---|---|
| https://github.com/kimbunner/godot_save | MIT | 34 stars，支持加密、压缩、备份、自动保存、截图 | 功能完整，但与现有 `SaveStore` 重叠 |
| https://github.com/youssof20/savestate | MIT | 21 stars，原子写、`.bak`、schema migration | 可参考迁移和备份测试，不值得再叠一套 SaveManager |
| https://github.com/TheVulcoreTeam/Persistence | MIT | 55 stars，Godot 4.5，字典持久化 | 较简单，不能解决状态所有权 |

这些项目都**不会自动修复**：

- 换场景后背包、镇定、伤口丢失。
- 事件奖励重复领取。
- 新游戏继承上一局状态。
- 已完成存档还能继续玩。
- 满背包搜索吞物资。

因此不建议为了 P0 替换 `SaveStore`。可以把它们的原子写、备份轮换、schema migration 用例加入现有存档测试。

### 3.5 Godot Dialogue & Quest System —— 设计贴近，但成熟度不足

- 仓库：https://github.com/Mu-L/godot-dialogue-quest-system
- 许可证：MIT
- 要求：Godot 4.7+，README 标注测试于 4.7.2 Windows
- 规模：0 stars / 0 forks；有 `v1.0.0` tag，但 GitHub latest release 接口返回 404。

它有资源化对话图、AND/OR 条件、效果、事件总线、任务目标和序列化，结构和本项目的数据驱动方向很接近。

**不建议现在引入：** 没有 star/release 背书、仅 Windows 验证、Flags 只有 bool、物品系统只是演示。可以借鉴“Condition/Effect 分离 + GameEvents”的设计，尤其是终局选择：

```text
EndingCondition: day >= 30 AND companion_alive AND bond >= threshold
EndingEffect: set ending_id, finished = true, write ending archive
```

### 3.6 其他候选

| 项目 | 结论 |
|---|---|
| https://github.com/Rubonnek/inventory-manager | 77 stars，数据/UI 分离思路好；API 检测显示无明确 license 字段，当前不作为依赖 |
| https://github.com/abdulroufsidhu/persist_gd | 0 stars、无 release、API 无 license；README 声称 MIT 但仓库未核实到许可证，排除 |
| https://github.com/CodingQuests/godot-save-system | MIT，但 0 stars、单版本，属于教学型项目，仅作参考 |
| https://github.com/CodingQuests/godot-inventory-system | 同上，适合阅读实现，不作为生产依赖 |
| https://github.com/thedivergentai/Game-Dev-Agentic-Skills | 已安装的旧路径 `gd-agentic-skills` 现重定向到此仓库；LGPL-3.0，继续作为开发技能资料，不链接进游戏运行时 |

## 4. 推荐落点：run-state.v3

### 4.1 状态所有权

```text
SaveStore                     唯一磁盘层：三槽、原子写、备份、schema 校验
└── RunStateV3                一局状态 DTO，RefCounted/Dictionary，不持有场景节点
    ├── player               背包、装备、耐久、弹匣、体力、镇定、伤口
    ├── world                当前区块、路线、门、敌人、已搜容器及剩余物
    ├── events               claimed/completed event IDs、任务状态
    ├── run                 day、finished、ending_id、run_id
    └── meta                 仅结局档案/解锁，允许跨局保留
```

`corridor.gd` 只负责把场景状态 gather 到 DTO，或把 DTO apply 到场景；它不再是一局状态的唯一容器。

### 4.2 一次性事件

- 保存 `claimed_event_ids: Array[StringName]`。
- 触发时先调用 `claim_event(id)`，成功后才发奖励。
- 保存和加载都不依赖场景对象是否存在。
- 新游戏只清空 run 内集合，不清空 meta 结局档案。

### 4.3 容器搜索事务

正确顺序：

1. 计算实际可拿取的物品和剩余物品。
2. 完成背包转移。
3. 提交容器剩余状态。
4. 最后标记容器已搜。

任何一步失败都不能把容器永久标成已搜。GLoot 的 Inventory 转移 API 可作为未来替换核心时的参考。

### 4.4 终局条件

把 `endings/school.json` 的条件转成可测试的数据：

```json
{
  "id": "lone_wolf",
  "conditions": [
    {"field": "run.day", "op": ">=", "value": 30},
    {"field": "inventory.has", "item": "sewer_map", "op": "==", "value": true},
    {"field": "inventory.has", "item": "sewer_key", "op": "==", "value": true}
  ]
}
```

先修“道具不存在”和“三个结局缺系统”的可达性，再扩内容。终局验收必须遍历所有结局，断言至少存在一条满足条件的状态路径。

## 5. 建议实施顺序

1. **内建 `RunStateV3` DTO 和 schema 迁移**，保持 `SaveStore` 不变。
2. **接入事件账本和容器事务**，先修可重复领取与吞物资。
3. **新游戏/读档/终局状态统一经过 `RunStateV3`**，禁止场景自己重置一局字段。
4. **补三条集成验收**：九区块连续走、保存重启不重复、新游戏彻底清空。
5. **隔离分支 spike SaveFlow Lite**，只验证分域 Source/Scope 是否比自建 gather/apply 更短。
6. 若背包系统需要网格/重量/复杂装备，再 spike GLoot；否则保留现有背包，只借鉴测试和事务设计。

## 6. 本轮验证记录

| 验证项 | 结果 |
|---|---|
| SaveFlow Lite Godot 4.7 导入 | 通过（首次图标导入告警，复导干净） |
| SaveFlow Lite 嵌套一局状态保存/回读 | 通过 |
| GLoot Godot 4.7 导入 | 通过 |
| GLoot 自带测试 | 129 项 `All passed`，退出有对象/资源清理警告 |
| QuestManager Godot 4.7 导入 | 通过 |
| QuestManager 序列化与新局重置探针 | 通过 |
| 候选许可证核查 | SaveFlow Lite、GLoot、QuestManager 均为 MIT |

调研结论：**先用成熟项目的设计修补当前状态内核，不要先引入一整套插件。** 当前项目最缺的是唯一状态源、幂等事件和可验证的恢复契约，而不是更多存档格式。
