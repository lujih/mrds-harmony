# 正式发布构建（Windows / PowerShell）。必须显式提供正式 release 签名配置：
#   .\scripts\release.ps1 -SigningConfig default_release
#   $env:SIGNING_CONFIG="default_release"; .\scripts\release.ps1
# debug 默认签名只用于本地调试，不能写入 dist。
param(
  [string]$SigningConfig = $env:SIGNING_CONFIG
)

$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

Write-Host '== build =='
if (-not $SigningConfig -or $SigningConfig -eq 'default') {
  throw '正式发布必须显式指定非 default 的 release 签名配置（-SigningConfig 或 SIGNING_CONFIG）；debug 签名构建不会更新 dist。'
}
Write-Host "signing config: $SigningConfig (release)"
$deveco = (Get-Command devecocli.cmd -ErrorAction SilentlyContinue).Source
if (-not $deveco) { $deveco = (Get-Command devecocli -ErrorAction SilentlyContinue).Source }
if (-not $deveco) { throw 'devecocli not found in PATH' }
$outLog = Join-Path (Get-Location) 'tmp\release-build.out.log'
$errLog = Join-Path (Get-Location) 'tmp\release-build.err.log'
New-Item -ItemType Directory -Force -Path (Split-Path $outLog) | Out-Null
Push-Location MrdsApp
try {
  $p = Start-Process -FilePath $deveco -ArgumentList 'build','--build-mode','release','--signing-config',$SigningConfig -RedirectStandardOutput $outLog -RedirectStandardError $errLog -PassThru -Wait -NoNewWindow
  if ($p.ExitCode -ne 0) {
    Get-Content $errLog -Tail 30 -ErrorAction SilentlyContinue
    throw "release build failed with exit code $($p.ExitCode)"
  }
} finally { Pop-Location }

$hap = Get-ChildItem 'MrdsApp\entry\build\default\outputs\default\*-signed.hap' -ErrorAction SilentlyContinue |
  Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $hap) {
  throw 'no signed hap found under MrdsApp\entry\build\default\outputs\default\'
}

Remove-Item Env:SIGNING_TYPE -ErrorAction SilentlyContinue

Write-Host '== dist =='
node scripts/gen_dist.mjs $hap.FullName
