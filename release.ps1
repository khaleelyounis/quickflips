# release.ps1 - publish a QuickFlips release on GitHub and print the message to send to friends.
#
# Usage (Windows PowerShell 5.1, from the repo folder):
#   .\release.ps1                  release the version in QuickFlips\QuickFlips.toc
#   .\release.ps1 -Version 0.4.0   set that version first (TOC and README.txt), commit "Release 0.4.0"
#   .\release.ps1 -DryRun          every check, the tests and the zip; no commit, tag, push or release
# If scripts are blocked: powershell -ExecutionPolicy Bypass -File .\release.ps1 [-Version X.Y.Z] [-DryRun]
#
# Before anything changes it checks: branch main, a clean working tree, a "## X.Y.Z" section in
# CHANGELOG.md, every test suite green (Lua 5.1 from $env:QF_LUA, lua5.1 on PATH or
# $HOME\tools\lua51\lua5.1.exe), origin on github.com, gh installed and logged in (gh auth login), tag
# vX.Y.Z absent or already on the commit being released, a version not below the TOC's or any vX.Y.Z tag,
# origin's main already in HEAD, and no published GitHub release vX.Y.Z.
# Then: version commit if needed, zip (package.ps1), tag, push main and the tag, GitHub release with
# the zip as QuickFlips.zip and the CHANGELOG section as notes. Safe to run again after a failure.
param(
  [string]$Version,
  [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

function Stop-Release([string]$msg) {
  Write-Host ''
  Write-Host "STOPPED: $msg" -ForegroundColor Red
  Write-Host 'Fix it and run release.ps1 again: steps already done are kept and safely skipped or repeated.'
  exit 1
}

# Runs a native command with stdout and stderr captured as text. Stops on a non-zero exit unless
# -AllowFail; $LASTEXITCODE is left for the caller either way.
function Invoke-Native([string]$Exe, [string[]]$Arguments, [switch]$AllowFail) {
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { $out = @(& $Exe @Arguments 2>&1 | ForEach-Object { "$_" }) }
  finally { $ErrorActionPreference = $old }
  if ($LASTEXITCODE -ne 0 -and -not $AllowFail) {
    $out | Select-Object -Last 30 | ForEach-Object { Write-Host "  $_" }
    $shown = ($Arguments | ForEach-Object { if ($_ -match ' ') { "'$_'" } else { $_ } }) -join ' '
    Stop-Release "$Exe $shown failed (exit $LASTEXITCODE)."
  }
  return $out
}

function Warn([string]$msg) { Write-Host "WARNING: $msg" -ForegroundColor Yellow }

function Write-Utf8NoBom([string]$path, [string]$text) {
  [IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
}

function Read-Text([string]$path) { [IO.File]::ReadAllText((Join-Path $PSScriptRoot $path)) }

function Get-TocVersion {
  $m = [regex]::Match((Read-Text 'QuickFlips\QuickFlips.toc'), '(?m)^## Version:[ \t]*(\S+)')
  if (-not $m.Success) { Stop-Release 'No "## Version:" line in QuickFlips\QuickFlips.toc.' }
  return $m.Groups[1].Value
}

# Runs every suite; on the first failure shows its last lines and returns the suite's name.
function Invoke-Tests([string]$lua) {
  $suites = @('tests\run.lua') + @(Get-ChildItem -LiteralPath 'tests' -Filter 'glue_*_test.lua' |
    Sort-Object Name | ForEach-Object { "tests\$($_.Name)" })
  foreach ($s in $suites) {
    $out = Invoke-Native $lua @($s) -AllowFail
    if ($LASTEXITCODE -ne 0) {
      Write-Host "Test suite $s failed (exit $LASTEXITCODE). Last lines:"
      $out | Select-Object -Last 25 | ForEach-Object { Write-Host "  $_" }
      return $s
    }
    Write-Host ("  {0}: {1}" -f $s, ($out | Select-Object -Last 1))
  }
  return $null
}

$mode = if ($DryRun) { 'DRY RUN' } else { 'RELEASE' }
Write-Host "QuickFlips release.ps1 ($mode)"

# --- Checks (nothing changes until all pass) -------------------------------------------------------

$git = Get-Command git -ErrorAction SilentlyContinue
if (-not $git) { Stop-Release 'git is not installed or not on PATH.' }

$top = (Invoke-Native 'git' @('rev-parse', '--show-toplevel') | Select-Object -First 1)
if ([IO.Path]::GetFullPath($top) -ne [IO.Path]::GetFullPath($PSScriptRoot)) {
  Stop-Release "release.ps1 must sit at the root of the QuickFlips repo (git root is $top)."
}

$branch = (Invoke-Native 'git' @('rev-parse', '--abbrev-ref', 'HEAD') | Select-Object -First 1)
if ($branch -ne 'main') { Stop-Release "on branch '$branch'; switch to main first (git switch main)." }

$dirty = Invoke-Native 'git' @('status', '--porcelain')
if ($dirty) {
  Write-Host 'Uncommitted or untracked files:'
  $dirty | ForEach-Object { Write-Host "  $_" }
  Stop-Release 'the working tree is not clean. Commit or remove these first.'
}

$tocVersion = Get-TocVersion
if (-not $Version) { $Version = $tocVersion }
if ($Version -notmatch '^\d+\.\d+\.\d+$') { Stop-Release "version '$Version' is not X.Y.Z (for example 0.4.0)." }
$tag = "v$Version"
Write-Host "Version $Version (TOC has $tocVersion)"
if ([version]$Version -lt [version]$tocVersion) { Stop-Release "version $Version is lower than the TOC's $tocVersion; versions only go up." }
$tagNames = @(Invoke-Native 'git' @('tag', '-l', 'v*'))

# Refuses a version below the highest vX.Y.Z tag in $names (re-releasing that one is fine).
function Assert-NotBelowTags([string[]]$names) {
  $top = $names | Where-Object { $_ -match '^v\d+\.\d+\.\d+$' } | ForEach-Object { [version]$_.Substring(1) } |
    Sort-Object -Descending | Select-Object -First 1
  if ($top -and [version]$Version -lt $top) { Stop-Release "version $Version is lower than the newest tag v$top; versions only go up." }
}
Assert-NotBelowTags $tagNames

# This version's CHANGELOG section: the lines after "## X.Y.Z" up to the next "## ".
$notes = @()
$inSection = $false
foreach ($l in ((Read-Text 'CHANGELOG.md') -split "`r?`n")) {
  if ($l -match '^## ') {
    if ($inSection) { break }
    $inSection = $l -match ('^## ' + [regex]::Escape($Version) + '(\s|$)')
    continue
  }
  if ($inSection) { $notes += $l }
}
$notesText = (($notes -join "`n").Trim())
if (-not $notesText) { Stop-Release "CHANGELOG.md has no non-empty '## $Version - YYYY-MM-DD' section. Write it and commit first." }
$bullets = @($notes | Where-Object { $_ -match '^\s*[-*] ' })

$readmeFirst = ((Read-Text 'QuickFlips\README.txt') -split "`n")[0].TrimEnd("`r")
$needBump = ($Version -ne $tocVersion) -or ($readmeFirst -ne "QuickFlips $Version")

$head = (Invoke-Native 'git' @('rev-parse', 'HEAD') | Select-Object -First 1)
$tagCommit = (Invoke-Native 'git' @('rev-parse', '-q', '--verify', "refs/tags/$tag^{commit}") -AllowFail | Select-Object -First 1)
$tagExists = ($LASTEXITCODE -eq 0)
if ($tagExists -and $needBump) {
  Stop-Release "tag $tag already exists (at $tagCommit) but the release needs a new version commit. Delete the tag (git tag -d $tag) if it is wrong."
}
if ($tagExists -and $tagCommit -ne $head) {
  Stop-Release "tag $tag points at $tagCommit, not at HEAD $head. Delete it (git tag -d $tag) or release another version."
}

$lua = $null
if ($env:QF_LUA) {
  if (-not (Test-Path -LiteralPath $env:QF_LUA)) { Stop-Release "QF_LUA is set to '$env:QF_LUA' but that file does not exist." }
  $lua = $env:QF_LUA
} else {
  $cmd = Get-Command 'lua5.1' -ErrorAction SilentlyContinue
  if ($cmd) { $lua = $cmd.Source }
  elseif (Test-Path -LiteralPath "$HOME\tools\lua51\lua5.1.exe") { $lua = "$HOME\tools\lua51\lua5.1.exe" }
}
if (-not $lua) { Stop-Release 'Lua 5.1 not found. Set $env:QF_LUA to lua5.1.exe, put lua5.1 on PATH, or install it to $HOME\tools\lua51\lua5.1.exe.' }

# GitHub: owner/repo from origin, gh logged in, the tag on origin, no published release yet.
$repo = $null
$ghReady = $false
$draft = $false
$problems = @()
$fetchTag = $false
$originUrl = (Invoke-Native 'git' @('remote', 'get-url', 'origin') -AllowFail | Select-Object -First 1)
if ($LASTEXITCODE -ne 0) { $originUrl = $null; $problems += 'there is no origin remote' }
elseif ($originUrl -match 'github\.com[:/]+([^/]+)/([^/]+?)(\.git)?/*$') { $repo = "$($Matches[1])/$($Matches[2])" }
else { $problems += "origin ($originUrl) is not a github.com remote" }
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { $problems += 'the GitHub CLI (gh) is not installed: https://cli.github.com' }
else {
  Invoke-Native 'gh' @('auth', 'status') -AllowFail | Out-Null
  if ($LASTEXITCODE -ne 0) { $problems += 'gh is not logged in (run: gh auth login)' } else { $ghReady = $true }
}
if ($problems) {
  if (-not $DryRun) { Stop-Release ('cannot publish: ' + ($problems -join '; ') + '.') }
  $problems | ForEach-Object { Warn "$_ (needed for a real release)." }
}

if ($originUrl) {
  $remoteTags = Invoke-Native 'git' @('ls-remote', '--tags', 'origin') -AllowFail
  if ($LASTEXITCODE -ne 0) {
    if (-not $DryRun) { Stop-Release 'cannot read tags from origin (git ls-remote failed).' }
    Warn 'could not read tags from origin.'
  } else {
    $rt = @{}
    foreach ($r in $remoteTags) { $p = $r -split '\s+'; if ($p.Count -ge 2) { $rt[$p[1]] = $p[0] } }
    $remoteCommit = $rt["refs/tags/$tag^{}"]
    if (-not $remoteCommit) { $remoteCommit = $rt["refs/tags/$tag"] }
    if ($remoteCommit -and ($needBump -or $remoteCommit -ne $head)) {
      Stop-Release "origin already has tag $tag at $remoteCommit, not at the commit being released."
    }
    # origin has the tag at HEAD but this clone does not: fetch it rather than make a second tag object
    $fetchTag = ($remoteCommit -and -not $tagExists)
    Assert-NotBelowTags @($rt.Keys | ForEach-Object { $_ -replace '^refs/tags/', '' -replace '\^\{\}$', '' })
  }
  # origin's main must already be in HEAD, or the push would fail after the commit and tag were made
  $remoteMain = Invoke-Native 'git' @('ls-remote', '--heads', 'origin', 'main') -AllowFail
  if ($LASTEXITCODE -eq 0 -and $remoteMain) {
    Invoke-Native 'git' @('fetch', '-q', 'origin', 'main') -AllowFail | Out-Null
    if ($LASTEXITCODE -eq 0) { Invoke-Native 'git' @('merge-base', '--is-ancestor', 'FETCH_HEAD', 'HEAD') -AllowFail | Out-Null }
    if ($LASTEXITCODE -ne 0) {
      $msg = 'origin/main has commits this main does not (or could not be fetched). Run git pull --rebase, then release again.'
      if (-not $DryRun) { Stop-Release $msg }
      Warn $msg
    }
  }
}

if ($repo -and $ghReady) {
  $isDraft = Invoke-Native 'gh' @('release', 'view', $tag, '--repo', $repo, '--json', 'isDraft', '-q', '.isDraft') -AllowFail
  if ($LASTEXITCODE -eq 0) {
    if ("$isDraft".Trim() -eq 'true') { $draft = $true; Write-Host "A draft release $tag exists (an earlier run stopped); it will be finished." }
    else { Stop-Release "GitHub release $tag is already published: https://github.com/$repo/releases/tag/$tag" }
  }
}

Write-Host "Running tests with $lua"
$failed = Invoke-Tests $lua
if ($failed) { Stop-Release "tests failed in $failed. Fix them and commit first." }

# --- Version commit --------------------------------------------------------------------------------

if ($needBump) {
  if ($DryRun) {
    Warn "DryRun does not set the version: the zip below still shows $tocVersion, the release would show $Version."
  } else {
    Write-Host "Setting version $Version in QuickFlips.toc and README.txt"
    $toc = [regex]::Replace((Read-Text 'QuickFlips\QuickFlips.toc'), '(?m)^## Version:[^\n]*', "## Version: $Version")
    Write-Utf8NoBom (Join-Path $PSScriptRoot 'QuickFlips\QuickFlips.toc') $toc
    $lines = (Read-Text 'QuickFlips\README.txt') -split "`n"
    $lines[0] = "QuickFlips $Version"
    if ($lines.Count -gt 1 -and $lines[1] -match '^=+$') { $lines[1] = '=' * $lines[0].Length }
    Write-Utf8NoBom (Join-Path $PSScriptRoot 'QuickFlips\README.txt') ($lines -join "`n")
    Write-Host 'Re-running tests with the new version'
    $failed = Invoke-Tests $lua
    if ($failed) {
      Invoke-Native 'git' @('checkout', '--', 'QuickFlips/QuickFlips.toc', 'QuickFlips/README.txt') | Out-Null
      Stop-Release "tests failed in $failed with version $Version; the TOC and README.txt were put back."
    }
    Invoke-Native 'git' @('add', '--', 'QuickFlips/QuickFlips.toc', 'QuickFlips/README.txt') | Out-Null
    Invoke-Native 'git' @('commit', '-q', '-m', "Release $Version") | Out-Null
    $head = (Invoke-Native 'git' @('rev-parse', 'HEAD') | Select-Object -First 1)
    Write-Host "Committed Release $Version ($head)"
  }
}

# --- Zip -------------------------------------------------------------------------------------------

$zipVersion = Get-TocVersion
$zip = Join-Path $PSScriptRoot "dist\QuickFlips-$zipVersion.zip"
Remove-Item -LiteralPath $zip -ErrorAction SilentlyContinue # an older build of this version must not pass for this one
$pkg = Invoke-Native (Get-Process -Id $PID).Path @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'package.ps1'))
$pkg | ForEach-Object { Write-Host $_ }
if (-not (Test-Path -LiteralPath $zip)) { Stop-Release "package.ps1 did not build $zip." }

# --- Share text ------------------------------------------------------------------------------------

$repoShown = if ($repo) { $repo } else { '<owner>/<repo>' }
$releasePage = "https://github.com/$repoShown/releases/tag/$tag"
$download = "https://github.com/$repoShown/releases/latest/download/QuickFlips.zip"
$message = @("QuickFlips $Version is out.", '', "What's new:") + $bullets + @(
  '',
  "Download: $download",
  '',
  'To update:',
  '1. Close the game and delete the QuickFlips folder in _forever_\Interface\AddOns.',
  '2. Right-click the zip > Extract All, pick that AddOns folder as the place to extract (you should get AddOns\QuickFlips\QuickFlips.toc, not QuickFlips\QuickFlips).',
  '3. Start the game. Your prices and Ledger carry over (they live in WTF, not in the addon folder).',
  '',
  "Full update guide: https://github.com/$repoShown/blob/main/UPDATING.md")

function Write-Share {
  Write-Host ''
  Write-Host "Release page:  $releasePage"
  Write-Host "Download link: $download  (always the newest release)"
  Write-Host ''
  Write-Host '----- message for friends (copy below this line) -----'
  $message | ForEach-Object { Write-Host $_ }
  Write-Host '----- end of message -----'
}

if ($DryRun) {
  Write-Host ''
  Write-Host 'DRY RUN: all checks passed and the zip is built. A real run would now:'
  $n = 1
  if ($needBump) { Write-Host "  $n. set ## Version: $Version in QuickFlips.toc and line 1 of README.txt, re-run the tests, commit 'Release $Version'"; $n++ }
  if ($tagExists) { Write-Host "  $n. keep tag $tag (already at HEAD)" }
  elseif ($fetchTag) { Write-Host "  $n. fetch tag $tag from origin (already at HEAD there)" }
  else { Write-Host "  $n. create annotated tag $tag" }; $n++
  Write-Host "  $n. git push origin main"; $n++
  Write-Host "  $n. git push origin $tag"; $n++
  if ($draft) { Write-Host "  $n. finish the draft release $tag on $repoShown (upload QuickFlips.zip, notes, publish)" }
  else { Write-Host "  $n. gh release create $tag on $repoShown, title 'QuickFlips $Version', asset QuickFlips.zip (from $zip), notes from CHANGELOG.md ($($bullets.Count) bullets)" }
  $n++
  Write-Host "  $n. print the release page, the download link and this message:"
  Write-Share
  Write-Host ''
  Write-Host 'DRY RUN: nothing was committed, tagged, pushed or published.'
  exit 0
}

# --- Tag, push, publish (each step is safe to repeat) ----------------------------------------------

if ($fetchTag) {
  Invoke-Native 'git' @('fetch', '-q', 'origin', "refs/tags/${tag}:refs/tags/$tag") | Out-Null
  Write-Host "Fetched tag $tag from origin"
} elseif (-not $tagExists) {
  Invoke-Native 'git' @('tag', '-a', $tag, '-m', "QuickFlips $Version") | Out-Null
  Write-Host "Tagged $tag"
}
Write-Host 'Pushing main'
Invoke-Native 'git' @('push', 'origin', 'main') | ForEach-Object { Write-Host "  $_" }
Write-Host "Pushing $tag"
Invoke-Native 'git' @('push', 'origin', $tag) | ForEach-Object { Write-Host "  $_" }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('quickflips-release-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
  $asset = Join-Path $tmp 'QuickFlips.zip'
  Copy-Item -LiteralPath $zip -Destination $asset
  $notesFile = Join-Path $tmp 'notes.md'
  Write-Utf8NoBom $notesFile ($notesText + "`n")
  if ($draft) {
    Write-Host "Finishing draft release $tag"
    Invoke-Native 'gh' @('release', 'upload', $tag, $asset, '--clobber', '--repo', $repo) | Out-Null
    Invoke-Native 'gh' @('release', 'edit', $tag, '--repo', $repo, '--title', "QuickFlips $Version", '--notes-file', $notesFile, '--draft=false') | Out-Null
  } else {
    Write-Host "Creating GitHub release $tag"
    Invoke-Native 'gh' @('release', 'create', $tag, $asset, '--repo', $repo, '--verify-tag', '--title', "QuickFlips $Version", '--notes-file', $notesFile) | Out-Null
  }
}
finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ''
Write-Host "Released QuickFlips $Version."
Write-Share
