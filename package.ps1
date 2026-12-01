# Builds dist\QuickFlips-<version>.zip from the committed QuickFlips\ folder (HEAD), ready to unzip into
# _forever_\Interface\AddOns. Windows PowerShell 5.1 and git only. Run from anywhere: .\package.ps1
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

$toc = Get-Content -LiteralPath 'QuickFlips\QuickFlips.toc'
$line = $toc | Where-Object { $_ -match '^## Version:\s*(\S+)' } | Select-Object -First 1
if (-not $line) { throw 'No "## Version:" line in QuickFlips\QuickFlips.toc' }
$version = ($line -replace '^## Version:\s*', '').Trim()

$dirty = git status --porcelain -- QuickFlips
if ($LASTEXITCODE -ne 0) { throw 'git status failed' }
if ($dirty) {
  Write-Host 'Uncommitted changes under QuickFlips\ (commit them first, the zip is built from HEAD):'
  $dirty | ForEach-Object { Write-Host "  $_" }
  exit 1
}

New-Item -ItemType Directory -Force -Path 'dist' | Out-Null
$zip = Join-Path $PSScriptRoot "dist\QuickFlips-$version.zip"
git archive --format=zip --prefix=QuickFlips/ -o $zip HEAD:QuickFlips
if ($LASTEXITCODE -ne 0) { throw 'git archive failed' }

Write-Host "Built $zip"
Add-Type -AssemblyName System.IO.Compression.FileSystem
$z = [System.IO.Compression.ZipFile]::OpenRead($zip)
try { $z.Entries | Where-Object { $_.Name } | ForEach-Object { Write-Host ("  {0}  ({1} bytes)" -f $_.FullName, $_.Length) } }
finally { $z.Dispose() }
