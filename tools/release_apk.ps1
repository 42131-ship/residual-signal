# 重试上传：用 curl.exe（PowerShell 的 Invoke-RestMethod 在 uploads 主机上回了
# 「Invalid name for request」，换成 curl 更稳）。不发 token。
$ErrorActionPreference = 'Stop'
$repo = '42131-ship/residual-signal'
$tag = 'v0.7.8-2026-12-08'
$assetName = 'ResidualSignal-release.apk'
$proxy = 'http://127.0.0.1:65532'

$env:GIT_TERMINAL_PROMPT = '0'
$fill = "protocol=https`nhost=github.com`n`n" | git credential fill
$token = ($fill | Where-Object { $_ -like 'password=*' }) -replace '^password=', ''
if (-not $token) { throw 'no stored github credential' }

$releaseJson = curl.exe -s --proxy $proxy -H "Authorization: token $token" -H 'User-Agent: dsh' `
  "https://api.github.com/repos/$repo/releases/tags/$tag"
$release = $releaseJson | ConvertFrom-Json
if (-not $release.id) { throw "release lookup failed: $releaseJson" }
Write-Host "release id=$($release.id)"

$apk = (Resolve-Path (Join-Path $PSScriptRoot '..\build\android\ResidualSignal-release.apk')).Path
$size = [math]::Round((Get-Item $apk).Length / 1MB, 1)

$uploadUrl = "https://uploads.github.com/repos/$repo/releases/$($release.id)/assets?name=$assetName"
$raw = curl.exe -s -X POST --proxy $proxy `
  -H "Authorization: token $token" -H 'User-Agent: dsh' `
  -H 'Content-Type: application/vnd.android.package-archive' `
  --data-binary "@$apk" $uploadUrl
$result = $raw | ConvertFrom-Json
if ($result.browser_download_url) {
  Write-Host ("UPLOADED {0} ({1} MB)" -f $result.name, $size)
  Write-Host ("ASSET {0}" -f $result.browser_download_url)
  Write-Host ("RELEASE {0}" -f $release.html_url)
} else {
  Write-Host "upload failed: $raw"
  exit 1
}
