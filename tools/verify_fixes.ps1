# 三条修复的真机验收：跳过提示 / 面板关闭提示与点任意处关闭 / B 段只警告不咬人。
$ErrorActionPreference = 'Continue'
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root 'build\verify'
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Shot([string]$name) {
    cmd /c "`"$adb`" exec-out screencap -p > `"$out\$name.png`" 2>&1"
    Write-Host "shot $name"
}
function Tap([int]$x, [int]$y) { cmd /c "`"$adb`" shell input tap $x $y > nul 2>&1" }
function Drag([int]$x1, [int]$y1, [int]$x2, [int]$y2, [int]$ms) {
    cmd /c "`"$adb`" shell input swipe $x1 $y1 $x2 $y2 $ms > nul 2>&1"
}

# 0) 重装后的干净启动
cmd /c "`"$adb`" shell am force-stop com.starxin.residualsignal > nul 2>&1"
Start-Sleep -Milliseconds 700
cmd /c "`"$adb`" shell monkey -p com.starxin.residualsignal -c android.intent.category.LAUNCHER 1 > nul 2>&1"
Start-Sleep -Seconds 7
Tap 840 456          # 新游戏
Start-Sleep -Seconds 5
Shot '30_intro_skip_hint'      # ③ 跳过提示（应在字幕下方、居中）

# 1) 等开场走完（现在是 32.8 秒）
Start-Sleep -Seconds 30
Shot '31_corridor'

# 2) 搜柜子 → 面板（① 面板底部应有「点任意处关闭」）
Start-Process -NoNewWindow -FilePath $adb -ArgumentList 'shell', 'input', 'swipe', '2560', '816', '2570', '816', '2600'
Start-Sleep -Milliseconds 2900
Shot '32_panel_with_hint'

# 3) 点画面中上方（不在任何按钮上）→ 面板应关闭、能继续走
Tap 700 420
Start-Sleep -Milliseconds 600
Shot '33_after_tap_closed'
Drag 420 1010 760 1010 1500
Start-Sleep -Milliseconds 300
Shot '34_moved_after_close'

# 4) 走进 B 段：那只感染体应该跟过来但不落爪（② 体力不变）
for ($i = 1; $i -le 4; $i++) { Drag 420 1010 760 1010 1500; Start-Sleep -Milliseconds 120 }
Start-Sleep -Milliseconds 400
Shot '35_at_b_enemy'
Start-Sleep -Seconds 5
Shot '36_after_5s_no_bite'

Write-Host 'done'
