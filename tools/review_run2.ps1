# 接着上一次的现场（DAY 1 / 站在储物柜前 / 搜刮面板还开着）继续跑。
# 关键教训：搜刮面板是模态的（锁移动），必须先点「退」才能继续走。
$ErrorActionPreference = 'Continue'
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root 'build\review'
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Shot([string]$name) {
    cmd /c "`"$adb`" exec-out screencap -p > `"$out\$name.png`" 2>&1"
    Write-Host "shot $name"
}
function Tap([int]$x, [int]$y) { cmd /c "`"$adb`" shell input tap $x $y > nul 2>&1" }
function Drag([int]$x1, [int]$y1, [int]$x2, [int]$y2, [int]$ms) {
    cmd /c "`"$adb`" shell input swipe $x1 $y1 $x2 $y2 $ms > nul 2>&1"
}

# 0) 关掉搜刮面板（模态锁移动）
Tap 2070 939
Start-Sleep -Milliseconds 600
Shot '10_panel_closed'

# 1) 往右走 6 秒：跨过 THREAT_WAKE_X=200，应出「走廊深处传来拖拽声」
Drag 400 1000 780 1000 6000
Start-Sleep -Milliseconds 500
Shot '11_threat_wake'

# 2) 再往右 6 秒：贴近感染体，镇定掉、红边亮
Drag 400 1000 780 1000 6000
Start-Sleep -Milliseconds 400
Shot '12_enemy_near'

# 3) 再往右 9 秒：走到区块门（548..596）
Drag 400 1000 780 1000 9000
Start-Sleep -Milliseconds 400
Shot '13_region_gate'

# 4) 按「搜」＝往里走 → 地名过场 → 新区块
Tap 2565 816
Start-Sleep -Milliseconds 400
Shot '14_region_title'
Start-Sleep -Seconds 2
Shot '15_next_region'

Write-Host "done"
