# 真机：边打边推进，走到区块门（主楼 → 西副楼）。
# 打法：走两段 → 连点攻击（面向右侧，贴脸的敌人会被打中）→ 再走。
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
function Walk([int]$count) {
    for ($i = 1; $i -le $count; $i++) {
        cmd /c "`"$adb`" shell input swipe 420 1010 760 1010 1400 > nul 2>&1"
        Start-Sleep -Milliseconds 90
    }
}
function Swing([int]$count) {
    for ($i = 1; $i -le $count; $i++) {
        Tap 2620 1120
        Start-Sleep -Milliseconds 800
    }
}

cmd /c "`"$adb`" shell am force-stop com.starxin.residualsignal > nul 2>&1"
Start-Sleep -Milliseconds 800
cmd /c "`"$adb`" shell monkey -p com.starxin.residualsignal -c android.intent.category.LAUNCHER 1 > nul 2>&1"
Start-Sleep -Seconds 15
Tap 840 445
Start-Sleep -Seconds 2
Tap 840 445
Start-Sleep -Seconds 40
Shot 's00_start'

Walk 9
Shot 's01_b_edge'
Swing 6
Shot 's02_after_swing'

Walk 6
Swing 6
Shot 's03_mid_c'

Walk 5
Shot 's04_near_gate'
Swing 4
Walk 3
Shot 's05_gate'

Tap 2565 816
Start-Sleep -Milliseconds 700
Shot 's06_hop'
Start-Sleep -Seconds 3
Shot 's07_new_region'
Write-Host 'done'
