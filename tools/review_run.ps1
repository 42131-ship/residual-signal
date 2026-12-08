# 评审真机路线：重启 → 新游戏 → 开场 → 搜柜子 → 走进威胁 → 到区块门换块。
# 每一步都截图，文件名带序号，方便按时间顺序看。
$ErrorActionPreference = 'Continue'
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root 'build\review'
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Shot([string]$name) {
    cmd /c "`"$adb`" exec-out screencap -p > `"$out\$name.png`" 2>&1"
    Write-Host "shot $name"
}

function Tap([int]$x, [int]$y) {
    cmd /c "`"$adb`" shell input tap $x $y > nul 2>&1"
}

function Drag([int]$x1, [int]$y1, [int]$x2, [int]$y2, [int]$ms) {
    cmd /c "`"$adb`" shell input swipe $x1 $y1 $x2 $y2 $ms > nul 2>&1"
}

# 0) 重启并新游戏
cmd /c "`"$adb`" shell am force-stop com.starxin.residualsignal > nul 2>&1"
Start-Sleep -Milliseconds 800
cmd /c "`"$adb`" shell monkey -p com.starxin.residualsignal -c android.intent.category.LAUNCHER 1 > nul 2>&1"
Start-Sleep -Seconds 7
Tap 840 456
Start-Sleep -Seconds 36
Shot '01_corridor_after_intro'

# 1) 搜柜子：按住「搜」2.6 秒（起手 0.9s 拍进度条，2.4s 拍面板）
Start-Process -NoNewWindow -FilePath $adb -ArgumentList 'shell', 'input', 'swipe', '2560', '816', '2570', '816', '2600'
Start-Sleep -Milliseconds 900
Shot '02_search_progress'
Start-Sleep -Milliseconds 1500
Shot '03_search_panel'

# 2) 往右走：第一次跨过 THREAT_WAKE_X=200 会出「远处拖拽声」
Drag 400 1000 780 1000 5000
Start-Sleep -Milliseconds 400
Shot '04_threat_wake'

# 3) 继续往右贴近感染体：镇定开始掉、晕眩出现、红边亮起
Drag 400 1000 780 1000 6000
Start-Sleep -Milliseconds 300
Shot '05_enemy_near'

# 4) 再往前走到区块门（548..596），提示「按 E 往里走」
Drag 400 1000 780 1000 9000
Start-Sleep -Milliseconds 300
Shot '06_region_gate'
Tap 2565 816
Start-Sleep -Milliseconds 500
Shot '07_region_title'
Start-Sleep -Seconds 2
Shot '08_next_region'

Write-Host "done: $out"
