# 接着当前现场（已在走廊、站在储物柜前）验证面板三条：有提示、点任意处关闭、关掉后能走。
$ErrorActionPreference = 'Continue'
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root 'build\verify'

function Shot([string]$name) {
    cmd /c "`"$adb`" exec-out screencap -p > `"$out\$name.png`" 2>&1"
    Write-Host "shot $name"
}

# 1) 按住「搜」搜完储物柜
Start-Process -NoNewWindow -FilePath $adb -ArgumentList 'shell', 'input', 'swipe', '2560', '816', '2570', '816', '2800'
Start-Sleep -Milliseconds 3200
Shot '40_panel_open'

# 2) 点面板以外的地方（画面中上方，不在任何按钮上）→ 应立刻关掉
cmd /c "`"$adb`" shell input tap 820 470 > nul 2>&1"
Start-Sleep -Milliseconds 700
Shot '41_tap_closed'

# 3) 关掉之后能继续走（摇杆有效）
cmd /c "`"$adb`" shell input swipe 420 1010 760 1010 1500 > nul 2>&1"
Start-Sleep -Milliseconds 300
Shot '42_walked_after_close'
Write-Host 'done'
