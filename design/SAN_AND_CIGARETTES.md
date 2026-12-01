# SAN_AND_CIGARETTES · 镇定（san）与香烟（2026-12-01）

> 事实源：`data/loot/items.json`（`cigarettes`）、`game/shaders/dizzy.gdshader`、`game/scenes/corridor.gd`（`_update_san` / `_refresh_dizzy` / `DIZZY_*`）。
> 门禁：`game/tests/san.gd`（pipeline 第 57 步），出图 `design/previews/SAN_dizzy.png`。
> 开场里的烟：`game/ui/intro_sequence.gd` 的 `_cigarette()` + `_draw_toilet()`。

---

## 1. 一句话

**镇定是「被追着跑、快死了」时掉的那根弦。** 掉到阈值以下画面开始晕，**没有被动回复**，
只能抽一根烟（或同类镇定物）压回来——这是香烟存在的第一个玩法理由。

## 2. 数值（都在 `corridor.gd` 顶部，改动只改这里）

| 常量 | 值 | 含义 |
|---|---|---|
| `SAN_MAX` | 1.0 | 满值 |
| `SAN_DIZZY` | 0.35 | 低于它开始晕；强度 =（阈值−当前）/阈值，0 时最晕 |
| `SAN_ENEMY_RANGE` | 160px | 「同屏脚步」判定半径（活体感染体） |
| `SAN_DRAIN_PER_ENEMY` | 0.022 /秒 | 每只贴脸的感染体每秒扣这么多 |
| `SAN_LOW_HEALTH` | 0.35 | 体力低于它开始额外扣 |
| `SAN_DRAIN_LOW_HEALTH` | 0.03 /秒 | 低体力时每秒额外扣 |

- **没有被动回复**（用户明确定的）：脱离威胁就只是「不再掉」，不会自己涨；
- 满值时 HUD 不显示镇定，掉下来才写 `· 镇定 NN`（别让 HUD 常驻一堆数字）；
- 扣到 0 也继续晕——去找烟。

## 3. 晕眩（屏幕效果）

`dizzy.gdshader` 常驻在 `CanvasLayer(18)`（压在世界与手电之上、**HUD 之下**，晕眩不能把 HUD 弄花），
只改一个 `intensity` uniform：

1. 横向波纹位移（越靠上下越明显，像站不稳）；
2. 去饱和成灰蓝（血色退掉）；
3. 暗角 + 一点双影（对不上焦）。

`intensity == 0` 时三项全为 0，与不挂这层完全一致，所以可以常驻不拆节点。

## 4. 香烟

```json
{ "id": "cigarettes", "name": "香烟", "category": "utility",
  "effect": { "health": 0.1, "san": 0.4 } }
```

- 抽一根：体力 +0.10、镇定 +0.40；点烟照亮/暴露位置这条留给以后的声音系统；
- 已进 `household` 掉落池（权重 4），柜子/垃圾桶都可能翻到；
- 效果键 `san` 已同时加进两处白名单：`tools/validate.py`（R47）与 `game/runtime/loot.gd`（运行时装载）。
  **以后再加效果键，两处都要加**，否则一边过、一边 `LOOT_ITEM_EFFECT_UNKNOWN`。

## 5. 开场里那根烟（演出）

七拍里的 `toilet` 是 11 秒，烟是这一段的主角：

- 一根点着的烟在三个人手里**轮流转**（学生A → 玩家 → 学生B → 玩家，2.4 秒一棒）；
- 交接走抛物线（不是直线滑过去），到手那 0.3 秒是「深吸」：火头放大、烟柱变粗、脸前一片红；
- 烟身画成两三颗像素的斜棒 + 火头 + 两圈光晕（一个星点看不出是烟）；
- `leave` 拍两个人把烟头弹到地上，地上两点红还亮着；`walkout` 拍只剩他一个，火头跟着手走。

## 6. 还没做（下一刀）

1. **NPC / 事件的镇定交互**：被吼、看见尸体、黑暗里久待，都应该扣；
2. **戒断**：连续抽会不会上瘾（`addiction` 状态已经有壳）；
3. **其它镇定物**：酒、止痛片（要付中毒/成瘾的代价），让玩家有取舍；
4. **音效**：点烟、吸气、心跳——项目还没有音频资产（`data/audio/sounds.json` 全是 planned）。
