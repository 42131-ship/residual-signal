# 短距离多段走位：Android 的长 swipe 会被手势超时吃掉，改成 1.5 秒一段、连走十几段。
$ErrorActionPreference = 'Continue'
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root 'build\review'

function Shot([string]$name) {
    cmd /c "`"$adb`" exec-out screencap -p > `"$out\$name.png`" 2>&1"
    Write-Host "shot $name"
}

# 先关掉可能还开着的面板：点面板右上角的「退」
cmd /c "`"$adb`" shell input tap 2070 939 > nul 2>&1"
Start-Sleep -Milliseconds 500

for ($i = 1; $i -le 12; $i++) {
    cmd /c "`"$adb`" shell input swipe 420 1010 760 1010 1500 > nul 2>&1"
    Start-Sleep -Milliseconds 120
}
Start-Sleep -Milliseconds 400
Shot '20_walked_right'
Write-Host 'walked'
