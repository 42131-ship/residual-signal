#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成 P0-3 的 6 个定位音效（OPT-03）。

DEC-20261122-audio 的三条边界：
  1. 不做音乐；
  2. 不做环境循环层（底噪是单次长音 + 随机呼吸，不是 loop）；
  3. 所有音效必须可定位 —— 单声道 + pan + elevation + distance_tier。

这里只负责「出声」：全部 22050Hz / 16bit / 单声道，确定性合成（固定种子），
不带任何外部素材，因此可以随仓库分发、可复现。运行时怎么摆位见
game/runtime/audio_director.gd，契约字段在 data/audio/sounds.json。

Usage: python tools/audio_build.py           # 重建 6 个 WAV
       python tools/audio_build.py --check   # 只读：文件在、单声道、时长合理
"""

from __future__ import annotations

import math
import random
import struct
import sys
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "art" / "generated_candidates" / "audio"
RATE = 22050

# event -> (文件名, 期望时长秒)。时长写死在这里，--check 用它判断文件是不是被截断。
ASSETS = {
    "footstep": ("sfx_footstep_01.wav", 0.14),
    "snarl": ("sfx_snarl_01.wav", 0.75),
    "door": ("sfx_door_01.wav", 0.70),
    "search": ("sfx_search_01.wav", 0.55),
    "hit": ("sfx_hit_01.wav", 0.28),
    "ambient": ("sfx_ambient_01.wav", 2.00),
}

for _s in (sys.stdout, sys.stderr):
    try:
        _s.reconfigure(encoding="utf-8", errors="replace")  # type: ignore[attr-defined]
    except (AttributeError, OSError, ValueError):
        pass


def _n(seconds: float) -> int:
    return int(round(seconds * RATE))


def _noise(count: int, rng: random.Random, smooth: float = 0.2) -> list[float]:
    """一阶低通白噪声；smooth 越小越闷。"""
    out: list[float] = []
    value = 0.0
    for _ in range(count):
        value += (rng.uniform(-1.0, 1.0) - value) * smooth
        out.append(value)
    return out


def _decay(count: int, tau: float) -> list[float]:
    return [math.exp(-i / max(1.0, tau * RATE)) for i in range(count)]


def _attack(count: int, seconds: float) -> list[float]:
    edge = max(1, _n(seconds))
    return [min(1.0, (i + 1) / edge) for i in range(count)]


def _mix(*tracks: list[float]) -> list[float]:
    count = max((len(t) for t in tracks), default=0)
    out = [0.0] * count
    for track in tracks:
        for i, value in enumerate(track):
            out[i] += value
    return out


def _mul(signal: list[float], envelope: list[float]) -> list[float]:
    return [v * envelope[i] for i, v in enumerate(signal)]


def _sine(count: int, freq, amp: float = 1.0, phase: float = 0.0) -> list[float]:
    """freq 可以是常数，也可以是长度 count 的逐点频率（做滑音）。"""
    out: list[float] = []
    acc = phase
    for i in range(count):
        f = freq[i] if isinstance(freq, list) else freq
        acc += 2.0 * math.pi * f / RATE
        out.append(math.sin(acc) * amp)
    return out


def _footstep() -> list[float]:
    rng = random.Random(101)
    count = _n(ASSETS["footstep"][1])
    body = _mul(_noise(count, rng, 0.35), _decay(count, 0.028))
    thump = _mul(_sine(count, 92.0, 0.7), _decay(count, 0.033))
    return _mix(body, thump)


def _snarl() -> list[float]:
    rng = random.Random(202)
    count = _n(ASSETS["snarl"][1])
    # 喉音：55→78Hz 的滑动基频 + 9Hz 颤动，外面裹一层闷噪声。
    freqs = [55.0 + 23.0 * (i / count) + 4.0 * math.sin(i * 2 * math.pi * 9 / RATE) for i in range(count)]
    growl = _mul(_sine(count, freqs, 0.75), _decay(count, 0.42))
    breath = _mul(_noise(count, rng, 0.09), _mul(_decay(count, 0.55), _attack(count, 0.08)))
    return _mix(growl, breath)


def _door() -> list[float]:
    rng = random.Random(303)
    count = _n(ASSETS["door"][1])
    # 开门吱呀：180→430Hz 上升 + 6Hz 颤音，被 12Hz 的门轴顿挫切开。
    freqs = [180.0 + 250.0 * (i / count) for i in range(count)]
    vibrato = [1.0 + 0.06 * math.sin(i * 2 * math.pi * 6 / RATE) for i in range(count)]
    creak = [v * m for v, m in zip(_sine(count, freqs, 0.55), vibrato)]
    gate = [0.55 + 0.45 * math.sin(i * 2 * math.pi * 12 / RATE) for i in range(count)]
    creak = _mul(creak, gate)
    hiss = _mul(_noise(count, rng, 0.25), _mul(_decay(count, 0.30), _attack(count, 0.03)))
    fade = [min(1.0, (count - i) / max(1.0, 0.05 * RATE)) for i in range(count)]
    return _mul(_mix(creak, hiss), fade)


def _search() -> list[float]:
    rng = random.Random(404)
    count = _n(ASSETS["search"][1])
    out = [0.0] * count
    # 翻找：三下不规则的摩擦，间隔不等，听起来像人在柜子里扒拉。
    for start, tau, amp in ((0.02, 0.055, 0.9), (0.19, 0.045, 0.65), (0.35, 0.070, 0.8)):
        offset = _n(start)
        length = min(count - offset, _n(0.16))
        burst = _mul(_noise(length, rng, 0.30), _mul(_decay(length, tau), _attack(length, 0.012)))
        for i, value in enumerate(burst):
            out[offset + i] += value * amp
    return out


def _hit() -> list[float]:
    rng = random.Random(505)
    count = _n(ASSETS["hit"][1])
    click = _mul(_noise(count, rng, 0.85), _decay(count, 0.008))
    thump = _mul(_sine(count, [78.0 - 26.0 * (i / count) for i in range(count)], 0.85), _decay(count, 0.045))
    ring = _mul(_sine(count, 210.0, 0.18), _decay(count, 0.020))
    return _mix(click, thump, ring)


def _ambient() -> list[float]:
    rng = random.Random(606)
    count = _n(ASSETS["ambient"][1])
    # 一次性的房间底噪：45Hz + 90Hz 泛音 + 缓慢的「呼吸」，两端淡入淡出（不是 loop）。
    hum = _mix(
        _sine(count, 45.0, 0.35),
        _sine(count, 90.0, 0.12),
        _sine(count, 45.0, 0.10, phase=math.pi * 0.5),
    )
    breath = _mul(_noise(count, rng, 0.04), [0.16 + 0.10 * math.sin(i * 2 * math.pi * 0.35 / RATE) for i in range(count)])
    fade = [min(1.0, i / max(1.0, 0.25 * RATE), (count - i) / max(1.0, 0.25 * RATE)) for i in range(count)]
    return _mul(_mix(hum, breath), fade)


BUILDERS = {
    "footstep": _footstep,
    "snarl": _snarl,
    "door": _door,
    "search": _search,
    "hit": _hit,
    "ambient": _ambient,
}


def _normalize(signal: list[float], peak: float = 0.72) -> list[float]:
    top = max((abs(v) for v in signal), default=0.0)
    if top <= 0.0:
        raise SystemExit("silent render")
    scale = peak / top
    return [v * scale for v in signal]


def _write_wav(path: Path, signal: list[float]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    frames = b"".join(struct.pack("<h", max(-32767, min(32767, int(v * 32767)))) for v in signal)
    with wave.open(str(path), "wb") as handle:
        handle.setnchannels(1)       # 定位音必须单声道：双声道会被引擎当立体声，pan 失效
        handle.setsampwidth(2)
        handle.setframerate(RATE)
        handle.writeframes(frames)


def build() -> int:
    for key, (name, seconds) in ASSETS.items():
        signal = _normalize(BUILDERS[key]())
        expected = _n(seconds)
        if len(signal) != expected:
            raise SystemExit(f"{key}: 采样数 {len(signal)} != {expected}")
        _write_wav(OUT_DIR / name, signal)
        print(f"{OUT_DIR / name}  {seconds:.2f}s  mono/{RATE}Hz")
    return 0


def check() -> int:
    problems: list[str] = []
    for key, (name, seconds) in ASSETS.items():
        path = OUT_DIR / name
        if not path.exists():
            problems.append(f"{key}: 文件不存在 {path.name}")
            continue
        with wave.open(str(path), "rb") as handle:
            channels = handle.getnchannels()
            rate = handle.getframerate()
            frames = handle.getnframes()
            width = handle.getsampwidth()
        if channels != 1:
            problems.append(f"{key}: 声道 {channels}（必须单声道）")
        if rate != RATE:
            problems.append(f"{key}: 采样率 {rate} != {RATE}")
        if width != 2:
            problems.append(f"{key}: 位深 {width * 8}bit != 16bit")
        duration = frames / float(rate or 1)
        if abs(duration - seconds) > 0.05:
            problems.append(f"{key}: 时长 {duration:.2f}s != {seconds:.2f}s")
    if problems:
        for line in problems:
            print("AUDIO_ASSET_FAIL " + line)
        return 1
    print(f"AUDIO_ASSETS_OK files={len(ASSETS)} mono=yes rate={RATE} bit=16")
    return 0


def main() -> int:
    if "--check" in sys.argv[1:]:
        return check()
    result = build()
    return result if result != 0 else check()


if __name__ == "__main__":
    sys.exit(main())
