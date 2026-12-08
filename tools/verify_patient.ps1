# 耐心版真机验收：每一步都先截图确认再动作，避免「点早了」。
# 关键时序（真机实测）：启动 ~5s、开场 32.8s、开场后玩家自动走到储物柜旁。
$ErrorActionPreference = 'Continue'
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root 'build\verify'

function Shot([string]$name) {
    cmd /c "`"$adb`" exec-out screencap -p > `"$out\$name.png`" 2>&1"
    Write-Host "shot $name"
}

cmd /c "`"$adb`" shell am force-stop com.starxin.residualsignal > nul 2>&1"
Start-Sleep -Milliseconds 800
cmd /c "`"$adb`" shell monkey -p com.starxin.residualsignal -c android.intent.category.LAUNCHER 1 > nul 2>&1"
Start-Sleep -Seconds 15
Shot 'A_menu'

cmd /c "`"$adb`" shell input tap 840 456 > nul 2>&1"
Start-Sleep -Seconds 9
Shot 'B_intro_skip_hint'

Start-Sleep -Seconds 32
Shot 'C_corridor'

Start-Process -NoNewWindow -FilePath $adb -ArgumentList 'shell', 'input', 'swipe', '2560', '816', '2570', '816', '3000'
Start-Sleep -Milliseconds 3400
Shot 'D_panel_hint'

cmd /c "`"$adb`" shell input tap 820 470 > nul 2>&1"
Start-Sleep -Milliseconds 900
Shot 'E_tap_closed'

for ($i = 1; $i -le 4; $i++) {
    cmd /c "`"$adb`" shell input swipe 420 1010 760 1010 1500 > nul 2>&1"
    Start-Sleep -Milliseconds 150
}
Start-Sleep -Milliseconds 400
Shot 'F_at_b_enemy'
Start-Sleep -Seconds 6
Shot 'G_after_6s'
Write-Host 'done'
