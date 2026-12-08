# 真机走完 route：主楼 → 西副楼 → 操场 → 看台（撬棍事件），每一步截图。
# 走位用 1.5 秒一段的 swipe（长 swipe 会被 Android 手势超时吃掉）。
$ErrorActionPreference = 'Continue'
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root 'build\route'
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Shot([string]$name) {
    cmd /c "`"$adb`" exec-out screencap -p > `"$out\$name.png`" 2>&1"
    Write-Host "shot $name"
}
function Tap([int]$x, [int]$y) { cmd /c "`"$adb`" shell input tap $x $y > nul 2>&1" }
function WalkSegments([int]$count) {
    for ($i = 1; $i -le $count; $i++) {
        cmd /c "`"$adb`" shell input swipe 420 1010 760 1010 1500 > nul 2>&1"
        Start-Sleep -Milliseconds 100
    }
}

# 0) 干净启动 + 新游戏 + 等开场（32.8 秒 + 载入）
cmd /c "`"$adb`" shell am force-stop com.starxin.residualsignal > nul 2>&1"
Start-Sleep -Milliseconds 800
cmd /c "`"$adb`" shell monkey -p com.starxin.residualsignal -c android.intent.category.LAUNCHER 1 > nul 2>&1"
Start-Sleep -Seconds 15
Tap 840 445
Start-Sleep -Seconds 2
Tap 840 445
Start-Sleep -Seconds 40
Shot 'r00_corridor'

# 1) 主楼 → 西副楼（走到 548..596 再按「搜」）
WalkSegments 15
Shot 'r01_gate_hint'
Tap 2565 816
Start-Sleep -Milliseconds 600
Shot 'r02_region_title'
Start-Sleep -Seconds 3
Shot 'r03_west_wing'

# 2) 西副楼 → 操场
WalkSegments 15
Tap 2565 816
Start-Sleep -Seconds 3
Shot 'r04_track_field'

# 3) 操场 → 看台
WalkSegments 15
Tap 2565 816
Start-Sleep -Seconds 3
Shot 'r05_grandstand'

# 4) 看台：走到器材堆（x≈300，约 8 段）按「搜」拿撬棍
WalkSegments 8
Shot 'r06_at_stash'
Tap 2565 816
Start-Sleep -Milliseconds 800
Shot 'r07_stash_panel'
Tap 2070 960
Start-Sleep -Milliseconds 500
Tap 2565 110      # 背包
Start-Sleep -Milliseconds 800
Shot 'r08_inventory'
Write-Host 'done'
