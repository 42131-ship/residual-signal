#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""应用图标生成器（2026-11-26）。

为什么要有它：Android 导出会在没有 `application/config/icon` 时报
`No project icon specified`，而商店页与启动器上默认的 Godot 图标会直接影响点击率。
这里是**唯一真源**：32×32 手排，整数倍放大，颜色只取 `art/palettes/master.gpl`。

产物（都在 art/generated_candidates/ui/）：
    icon_192.png              6×  -> Android launcher_icons/main_192x192
    icon_256.png              8×  -> 桌面窗口图标 / project.godot 的 config/icon
    icon_foreground_432.png   自适应图标前景（内容居中，四周透明安全区）
    icon_background_432.png   自适应图标背景（纯色）

用法：
    python tools/icon_build.py
    python tools/pixelpipe.py gate art/generated_candidates/ui/icon_192.png \
        --palette art/palettes/master.gpl --max-colors 16
"""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "art" / "generated_candidates" / "ui"

# 只允许用调色板里的角色色（见 master.gpl）
VOID = (3, 5, 10)            # c00_void
SHADOW = (6, 10, 18)         # c01_shadow
WALL = (17, 26, 38)          # c03_wall
FLOOR = (24, 36, 51)         # c04_floor
GREY = (99, 94, 87)          # c21_grey
WARM = (176, 112, 46)        # c14_warm
WARM_DIM = (74, 44, 18)      # c13_warm_dim

CELL = 32


def draw_icon() -> Image.Image:
    """32×32 手排：黑暗里一扇发暖光的门，门口站着一个人影。

    可读性优先：只靠「亮矩形 + 黑剪影」的反差，缩到 48px 也认得出。
    在此基础上加层次：后墙砖缝 + 暖光溢墙 + 地面反光渐变 + 暗角 + 脚下投影，
    全部仍只用 master 调色板里的角色色（不引入新色，过 pixelpipe 16 色约束）。
    """
    img = Image.new("RGB", (CELL, CELL), SHADOW)
    d = ImageDraw.Draw(img)

    # 后墙：WALL 色带做出房间进深，砖缝只留两条横线（多了缩到 48px 会糊成噪点）
    d.rectangle([0, 0, CELL - 1, 26], fill=SHADOW)
    d.rectangle([1, 1, 30, 25], fill=WALL)
    d.line([(1, 6), (30, 6)], fill=SHADOW)
    d.line([(1, 17), (30, 17)], fill=SHADOW)
    # 暗角：四角压到 VOID，把视线聚向中间的门
    for box in [(0, 0, 3, 3), (28, 0, 31, 3), (0, 22, 3, 25), (28, 22, 31, 25)]:
        d.rectangle(box, fill=VOID)

    # 地面 + 一条远处砖缝
    d.rectangle([0, 27, CELL - 1, CELL - 1], fill=FLOOR)
    d.line([(0, 30), (31, 30)], fill=SHADOW)

    # 暖光溢到墙上：门框四周一圈 WARM_DIM，像光从门缝漏进黑暗房间
    d.rectangle([6, 3, 25, 4], fill=WARM_DIM)
    d.rectangle([6, 25, 25, 25], fill=WARM_DIM)
    d.rectangle([6, 5, 6, 24], fill=WARM_DIM)
    d.rectangle([25, 5, 25, 24], fill=WARM_DIM)

    # 门洞：GREY 外框，内圈 WALL 做 recess 进深，再暖光（右侧更亮，光源在右）
    d.rectangle([8, 4, 23, 27], fill=GREY)          # 门框
    d.rectangle([9, 5, 22, 26], fill=WALL)          # 框内阴影
    d.rectangle([10, 6, 21, 25], fill=WARM_DIM)     # 门洞暗部
    d.rectangle([11, 7, 21, 25], fill=WARM)         # 门洞亮部
    d.rectangle([11, 6, 20, 6], fill=WARM)          # 顶

    # 地面反光：紧贴门槛最亮，向外两排衰减
    d.rectangle([10, 26, 21, 26], fill=WARM)
    d.rectangle([9, 27, 22, 27], fill=WARM_DIM)
    d.rectangle([8, 28, 23, 28], fill=SHADOW)

    # 人影：细长剪影，头/肩/躯干/腿各留一处收分，缩到 48px 也认得出是人
    d.rectangle([15, 9, 16, 11], fill=VOID)         # 头
    d.rectangle([14, 12, 17, 12], fill=VOID)        # 肩
    d.rectangle([14, 13, 17, 19], fill=VOID)        # 躯干
    d.rectangle([13, 14, 13, 18], fill=VOID)        # 左臂
    d.rectangle([18, 14, 18, 18], fill=VOID)        # 右臂
    d.rectangle([14, 20, 17, 20], fill=VOID)        # 胯
    d.rectangle([14, 21, 14, 25], fill=VOID)        # 左腿
    d.rectangle([17, 21, 17, 25], fill=VOID)        # 右腿
    # 脚下投影，把人「钉」在地面上
    d.rectangle([13, 26, 18, 26], fill=VOID)

    return img


def upscale(img: Image.Image, factor: int) -> Image.Image:
    return img.resize((CELL * factor, CELL * factor), Image.NEAREST)


def adaptive_foreground(icon: Image.Image) -> Image.Image:
    """432×432，内容占中间 192（≈44%，落在自适应图标 66% 安全区内），四周透明。"""
    layer = Image.new("RGBA", (432, 432), (0, 0, 0, 0))
    art = upscale(icon, 6).convert("RGBA")
    layer.paste(art, ((432 - art.width) // 2, (432 - art.height) // 2))
    return layer


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    icon = draw_icon()

    written = []
    pairs = [
        ("icon_192.png", upscale(icon, 6)),
        ("icon_256.png", upscale(icon, 8)),
        ("icon_foreground_432.png", adaptive_foreground(icon)),
        ("icon_background_432.png", Image.new("RGB", (432, 432), SHADOW)),
    ]
    for name, art in pairs:
        path = OUT / name
        art.save(path)
        written.append((name, art.size))

    # TapTap 商店图标：1:1、≥512、不要预加圆角。和启动器图标同源（32×32 手排 ×16），
    # 放在 store/taptap/（商店物料），不进游戏资产目录。
    store = ROOT / "store" / "taptap"
    store.mkdir(parents=True, exist_ok=True)
    store_icon = store / "icon_512.png"
    upscale(icon, 16).save(store_icon)
    written.append(("store/taptap/icon_512.png", (512, 512)))

    for name, size in written:
        print(f"ICON {name}  {size[0]}x{size[1]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
