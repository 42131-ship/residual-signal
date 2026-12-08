# 重发资产：列表/删除用 Invoke-RestMethod（之前验证可用），上传用 curl.exe（uploads 主机只认它）。
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$repo = '42131-ship/residual-signal'
$tag = 'v0.7.8-2026-12-08'
$assetName = 'ResidualSignal-release.apk'
$proxy = 'http://127.0.0.1:65532'

$env:GIT_TERMINAL_PROMPT = '0'
$fill = "protocol=https`nhost=github.com`n`n" | git credential fill
$token = ($fill | Where-Object { $_ -like 'password=*' }) -replace '^password=', ''
if (-not $token) { throw 'no stored github credential' }

$headers = @{ 'Authorization' = "token $token"; 'User-Agent' = 'dsh'; 'Accept' = 'application/vnd.github+json' }
$release = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/tags/$tag" -Headers $headers -Proxy $proxy -TimeoutSec 60
Write-Host "release id=$($release.id)"

$assets = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/$($release.id)/assets" -Headers $headers -Proxy $proxy -TimeoutSec 60
Write-Host ("existing assets: " + (($assets | ForEach-Object { "$($_.name)#$($_.id)" }) -join ', '))
foreach ($asset in $assets) {
    if ($asset.name -eq $assetName) {
        Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/assets/$($asset.id)" -Method Delete -Headers $headers -Proxy $proxy -TimeoutSec 60
        Write-Host "removed old asset id=$($asset.id)"
    }
}

$apk = (Resolve-Path (Join-Path $PSScriptRoot '..\build\android\ResidualSignal-release.apk')).Path
$size = [math]::Round((Get-Item $apk).Length / 1MB, 1)
$uploadUrl = "https://uploads.github.com/repos/$repo/releases/$($release.id)/assets?name=$assetName"
$raw = curl.exe -s -X POST --proxy $proxy -H "Authorization: token $token" -H 'User-Agent: dsh' `
  -H 'Content-Type: application/vnd.android.package-archive' --data-binary "@$apk" $uploadUrl
$result = $raw | ConvertFrom-Json
if ($result.browser_download_url) {
    Write-Host ("UPLOADED {0} ({1} MB)" -f $result.name, $size)
    Write-Host ("ASSET {0}" -f $result.browser_download_url)
} else {
    Write-Host "upload failed: $raw"
    exit 1
}
