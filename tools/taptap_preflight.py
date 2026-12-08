#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""TapTap 发布预检（2026-12-09，手游优先）。只读，不写 TapTap，不改本地文件。

一次回答四个问题：
    1) taptap-cli 装好了吗、登录了吗
    2) 这个仓库绑定到哪个 TapTap 游戏（.taptap/project.json）
    3) 本地商店物料齐不齐、规格对不对（store/taptap/manifest.json）
    4) Android 包在不在、是不是比最新提交新

绑定之后还会只读调用 `app +readiness` 与 `app analyze-app-status`，把服务端的阻塞项原样列出。

用法：
    python tools/taptap_preflight.py
    python tools/taptap_preflight.py --no-remote     # 离线，只查本地
"""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(sys.argv[0]).resolve().parents[1]
STORE = ROOT / "store" / "taptap"
BINDING = ROOT / ".taptap" / "project.json"
APK = ROOT / "build" / "android" / "ResidualSignal-release.apk"
# 精确规格以 `taptap-cli app get-module` 的实时 image_spec 为准；这里只是本地自检的最低线。
MIN_ICON = 512
SHOT_RATIO = 16 / 9


def run_cli(args: list[str]) -> tuple[int, str]:
    exe = shutil.which("taptap-cli")
    if not exe:
        return 127, "taptap-cli not found"
    try:
        done = subprocess.run([exe] + args, capture_output=True, text=True, encoding="utf-8", timeout=90)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return 1, str(exc)
    return done.returncode, done.stdout + done.stderr


def load_json(text: str) -> dict:
    try:
        return json.loads(text)
    except ValueError:
        return {}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--no-remote", action="store_true")
    args = parser.parse_args()
    problems: list[str] = []

    # 1) CLI
    code, out = run_cli(["--version"])
    print("[CLI] " + out.strip().splitlines()[0] if out.strip() else "[CLI] 无输出")
    if code != 0:
        problems.append("taptap-cli 不可用：npm i -g @taptap/cli --registry=https://registry.npmjs.org/")

    # 2) 绑定
    binding = load_json(BINDING.read_text(encoding="utf-8")) if BINDING.is_file() else {}
    if binding:
        print("[绑定] dev=%s app=%s package=%s" % (
            binding.get("developer_id") or binding.get("dev_id") or binding.get("developerId"),
            binding.get("app_id") or binding.get("appId"),
            binding.get("package_type")))
    else:
        problems.append("仓库还没绑定 TapTap 游戏：先 taptap-cli app create（写操作，需确认），再 app +bind-project")
        print("[绑定] 未绑定")

    # 3) 物料
    manifest_path = STORE / "manifest.json"
    if not manifest_path.is_file():
        problems.append("缺少商店物料：python tools/taptap_store_build.py")
    else:
        items = load_json(manifest_path.read_text(encoding="utf-8")).get("items", [])
        for item in items:
            path = STORE / item["file"]
            if not path.is_file():
                problems.append("物料缺失：%s" % item["file"])
                continue
            w, h = item["size"]
            if item["field"] == "icon" and (w != h or w < MIN_ICON):
                problems.append("图标应为 ≥%d×%d 方图，实际 %dx%d" % (MIN_ICON, MIN_ICON, w, h))
            if item["field"].startswith("screenshot_") and abs(w / h - SHOT_RATIO) > 0.01:
                problems.append("截图应为 16:9，实际 %dx%d" % (w, h))
        print("[物料] %d 项（store/taptap/manifest.json）" % len(items))
    for name in ("banner", "cover", "cover_vertical", "library_hero", "logo", "video"):
        print("[物料] 未制作：%s" % name)

    # 4) APK
    if APK.is_file():
        head = subprocess.run(["git", "log", "-1", "--format=%ct"], cwd=ROOT, capture_output=True, text=True)
        commit_time = int(head.stdout.strip() or 0)
        fresh = APK.stat().st_mtime >= commit_time
        print("[APK] %s %.1fMB 比最新提交%s" % (APK.name, APK.stat().st_size / 1048576, "新" if fresh else "旧"))
        if not fresh:
            problems.append("APK 比最新提交旧：重新导出 release 包（见 design/MOBILE.md §2）")
    else:
        problems.append("缺少 release APK：%s" % APK)

    # 5) 服务端就绪度（只读）
    if binding and not args.no_remote:
        ids = ["--dev-id", str(binding.get("developer_id") or binding.get("dev_id") or binding.get("developerId")),
               "--app-id", str(binding.get("app_id") or binding.get("appId"))]
        for label, cmd in (("[就绪度]", ["app", "+readiness"]), ("[资料状态]", ["app", "analyze-app-status"])):
            code, out = run_cli(cmd + ids)
            if code != 0:
                problems.append("%s 查询失败（exit %d）" % (label.strip("[]"), code))
            for line in out.splitlines():
                if line.strip():
                    print("%s %s" % (label, line.strip()))

    print()
    if problems:
        print("TAPTAP_NOT_READY")
        for problem in problems:
            print("  - " + problem)
        return 1
    print("TAPTAP_READY 本地预检通过；上传、提审、发布仍需逐项确认")
    return 0


if __name__ == "__main__":
    sys.exit(main())
