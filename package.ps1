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
# The commit, not the HEAD:QuickFlips tree, so the root .gitattributes (eol=lf) applies even with core.autocrlf=true.
git archive --format=zip -o $zip HEAD QuickFlips
if ($LASTEXITCODE -ne 0) { throw 'git archive failed' }

Write-Host "Built $zip"
Add-Type -AssemblyName System.IO.Compression.FileSystem
$z = [System.IO.Compression.ZipFile]::OpenRead($zip)
$crlf = @()
try {
  foreach ($e in ($z.Entries | Where-Object { $_.Name })) {
    Write-Host ("  {0}  ({1} bytes)" -f $e.FullName, $e.Length)
    if ($e.Name -match '\.(tga|blp|png|jpg|zip)$') { continue }
    $ms = New-Object System.IO.MemoryStream
    $s = $e.Open()
    try { $s.CopyTo($ms) } finally { $s.Dispose() }
    if ([Array]::IndexOf($ms.ToArray(), [byte]13) -ge 0) { $crlf += $e.FullName }
  }
}
finally { $z.Dispose() }
if ($crlf) {
  Remove-Item -LiteralPath $zip
  throw ("CR bytes in " + ($crlf -join ', ') + ' (the zip must be LF only; check .gitattributes). Zip removed.')
}
