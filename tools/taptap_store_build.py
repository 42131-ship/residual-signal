#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""TapTap 商店物料构建（2026-12-09，手游优先）。

为什么要有它：TapTap 的游戏截图**只能来自真实游戏画面**，不能用生成图。
这里只做一件事——把门禁/游玩跑出来的真实帧（原生 384×216）整数放大到 1920×1080，
连同商店图标一起放进 store/taptap/，并写一份带 sha256 的 manifest 供预检核对。

规则：
    - 源帧不存在就直接失败，绝不生成「看起来像截图」的图；
    - 只做 ×5 最近邻放大（和游戏自己的整数放大一致），不裁剪、不调色、不加水印；
    - 图标来自 tools/icon_build.py 的同一份 32×32 手排源（启动器与商店同源）。

用法：
    python tools/taptap_store_build.py                 # 默认读 build/play_20261209/
    python tools/taptap_store_build.py --frames <目录>
"""

from __future__ import annotations

import argparse
import hashlib
import json
import subprocess
import sys
from datetime import datetime
from pathlib import Path

from PIL import Image

ROOT = Path(sys.argv[0]).resolve().parents[1]
OUT = ROOT / "store" / "taptap"
NATIVE = (384, 216)
SCALE = 5

# 字段名 → (源帧文件名, 说明)。顺序即商店页展示顺序：先氛围，再核心循环。
SHOTS = [
    ("screenshot_atmosphere", "23_gas_station_lit.png", "加油站：手电光锥与主题道具（换楼后）"),
    ("screenshot_corridor", "14_zone_c.png", "学校走廊 C 区：感染体逼近与威胁提示"),
    ("screenshot_search", "03_searching_locker.png", "搜索储物柜：按住推进，产生噪声"),
    ("screenshot_door", "07_door_ab_closed.png", "隔断门：开关门决定能不能甩掉追兵"),
    ("screenshot_travel", "18_travel_map.png", "出行图：每天选一栋楼"),
    ("screenshot_settings", "26_settings_haptics.png", "设置：分析数据与振动反馈开关"),
]


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def build(frames: Path) -> int:
    missing = [src for _, src, _ in SHOTS if not (frames / src).is_file()]
    if missing:
        print("STORE_BUILD_FAILED 缺少真实游戏帧: %s" % ", ".join(missing))
        print("  先跑一遍实机游玩驱动生成截图，再执行本脚本；不会用生成图顶替。")
        return 1

    (OUT / "screenshots").mkdir(parents=True, exist_ok=True)
    (OUT / ".gdignore").write_text("", encoding="utf-8")

    subprocess.run([sys.executable, str(ROOT / "tools" / "icon_build.py")], check=True)
    icon = OUT / "icon_512.png"

    items = [{
        "field": "icon",
        "file": "icon_512.png",
        "size": list(Image.open(icon).size),
        "bytes": icon.stat().st_size,
        "sha256": sha256(icon),
        "source": "tools/icon_build.py（32×32 手排 ×16）",
        "note": "候选图；未加圆角",
    }]
    for field, src, note in SHOTS:
        image = Image.open(frames / src).convert("RGB")
        if image.size != NATIVE:
            print("STORE_BUILD_FAILED %s 不是原生 %s: %s" % (src, NATIVE, image.size))
            return 1
        target = OUT / "screenshots" / ("%s.png" % field.replace("screenshot_", ""))
        image.resize((NATIVE[0] * SCALE, NATIVE[1] * SCALE), Image.NEAREST).save(target)
        items.append({
            "field": field,
            "file": "screenshots/%s" % target.name,
            "size": list(Image.open(target).size),
            "bytes": target.stat().st_size,
            "sha256": sha256(target),
            "source": str(Path(frames).name + "/" + src),
            "note": note,
        })

    manifest = {
        "generated_at": datetime.now().strftime("%Y-%m-%d"),
        "rule": "截图只取真实游戏帧，×5 整数放大；替换或重排请改 SHOTS 后重新生成",
        "items": items,
    }
    (OUT / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    for item in items:
        print("STORE %s %s %dx%d %dKB" % (
            item["field"], item["file"], item["size"][0], item["size"][1], item["bytes"] // 1024))
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--frames", default=str(ROOT / "build" / "play_20261209"))
    args = parser.parse_args()
    return build(Path(args.frames))


if __name__ == "__main__":
    sys.exit(main())
