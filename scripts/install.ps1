<#
.SYNOPSIS
    Installs the BisChecklist add-on from this checkout into the WoW: Forever client.

.DESCRIPTION
    Mirrors <repo>\BisChecklist into <WowDir>\Interface\AddOns\BisChecklist: copies new and changed files and
    removes files that are no longer in the source. It writes and deletes nothing outside that folder, and it
    never starts the game, elevates or downloads anything.

    The game folder is the _forever_ folder, found in this order: the -WowDir parameter, the WOW_FOREVER_DIR
    environment variable, then C:\Program Files (x86)\World of Warcraft\_forever_.

    Exit codes: 0 installed (or nothing to do), 1 refused (bad path, missing folder or TOC), 2 the write failed.

.PARAMETER WowDir
    The _forever_ folder of the WoW: Forever client.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\install.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\install.ps1 -WowDir "D:\Games\World of Warcraft\_forever_" -WhatIf
#>
# Windows PowerShell 5.1: no PowerShell 7 syntax (&&, ||, ?:, ??) in this file.
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$WowDir
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$AddonName = 'BisChecklist'
$ExpectedInterface = '16001'
$DefaultWowDir = 'C:\Program Files (x86)\World of Warcraft\_forever_'

function Write-Line([string]$Text) { Write-Output $Text }

function Stop-Install([string]$Message, [int]$Code = 1) {
    [Console]::Error.WriteLine("install.ps1: ERROR: $Message")
    exit $Code
}

function Test-DotDot([string]$Path) {
    foreach ($segment in ($Path -split '[\\/]')) {
        if ($segment -eq '..') { return $true }
    }
    return $false
}

function Resolve-FullPath([string]$Path) {
    # Relative paths are taken from PowerShell's current location, not the process's.
    $p = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $p = [System.IO.Path]::GetFullPath($p)
    if ($p.Length -gt 3) { $p = $p.TrimEnd('\', '/') }
    return $p
}

function Test-ReparsePoint([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    $attrs = [System.IO.File]::GetAttributes($Path)
    return (($attrs -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
}

# Lists every file and directory under $Root as relative paths. Refuses to walk through a junction or
# symbolic link, so a mirror can never reach outside the folder it was given.
function Get-Tree([string]$Root, [string]$Label) {
    $files = @{}
    $dirs = @{}
    $pending = New-Object System.Collections.Generic.Stack[string]
    $pending.Push($Root)
    while ($pending.Count -gt 0) {
        $dir = $pending.Pop()
        foreach ($entry in [System.IO.Directory]::GetFileSystemEntries($dir)) {
            $rel = $entry.Substring($Root.Length + 1)
            if (Test-ReparsePoint $entry) {
                Stop-Install "$Label contains a junction or symbolic link, which this script will not follow: $entry"
            }
            if ([System.IO.Directory]::Exists($entry)) {
                $dirs[$rel] = $true
                $pending.Push($entry)
            } else {
                $files[$rel] = $true
            }
        }
    }
    return @{ Files = $files; Dirs = $dirs }
}

function Get-Sha256([string]$Path) {
    # Not Get-FileHash: it honours -WhatIf and then returns nothing.
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $stream = [System.IO.File]::OpenRead($Path)
    try {
        return [System.BitConverter]::ToString($sha.ComputeHash($stream))
    } finally {
        $stream.Dispose()
        $sha.Dispose()
    }
}

function Get-Commit([string]$RepoRoot) {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { return 'unknown (git not found)' }
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & git -C $RepoRoot rev-parse --short HEAD 2>$null
        if ($LASTEXITCODE -eq 0 -and $out) { return ([string]$out).Trim() }
        return 'unknown (not a git checkout)'
    } catch {
        return 'unknown (git failed)'
    } finally {
        $ErrorActionPreference = $old
    }
}

# --- Source ---------------------------------------------------------------------------------------------

$repoRoot = Resolve-FullPath (Split-Path -Parent $PSScriptRoot)
$source = Resolve-FullPath (Join-Path $repoRoot $AddonName)
$toc = Join-Path $source "$AddonName.toc"
if (-not (Test-Path -LiteralPath $source -PathType Container)) {
    Stop-Install "Source folder not found: $source"
}
if (-not (Test-Path -LiteralPath $toc -PathType Leaf)) {
    Stop-Install "Source has no $AddonName.toc, so it is not the add-on: $source"
}
if (Test-ReparsePoint $source) {
    Stop-Install "Source folder is a junction or symbolic link: $source"
}

# --- Game folder ----------------------------------------------------------------------------------------

$hint = "Set WOW_FOREVER_DIR to your _forever_ folder, for example:`n" +
        "  `$env:WOW_FOREVER_DIR = 'D:\Games\World of Warcraft\_forever_'`n" +
        "or pass it with -WowDir. Use the _forever_ folder itself, not World of Warcraft."

if ($PSBoundParameters.ContainsKey('WowDir')) {
    $rawWowDir = $WowDir
    $wowDirFrom = '-WowDir'
} elseif ($env:WOW_FOREVER_DIR) {
    $rawWowDir = $env:WOW_FOREVER_DIR
    $wowDirFrom = 'WOW_FOREVER_DIR'
} else {
    $rawWowDir = $DefaultWowDir
    $wowDirFrom = 'default'
}

if ([string]::IsNullOrWhiteSpace($rawWowDir)) {
    Stop-Install "The game folder from $wowDirFrom is empty.`n$hint"
}
if (Test-DotDot $rawWowDir) {
    Stop-Install "The game folder from $wowDirFrom contains a '..' segment, which is refused: $rawWowDir"
}

$wow = Resolve-FullPath $rawWowDir
if (-not (Test-Path -LiteralPath $wow -PathType Container)) {
    Stop-Install "The _forever_ folder does not exist: $wow (from $wowDirFrom).`n$hint"
}

# --- Target ---------------------------------------------------------------------------------------------

$interfaceDir = Join-Path $wow 'Interface'
$addonsDir = Join-Path $interfaceDir 'AddOns'
$target = Resolve-FullPath (Join-Path $addonsDir $AddonName)
$expected = $wow.TrimEnd('\') + '\Interface\AddOns\' + $AddonName

if ((Test-DotDot $target) -or ($target -ne $expected)) {
    Stop-Install "Target is not exactly $expected (got $target)."
}
$ic = [System.StringComparison]::OrdinalIgnoreCase
if ($target -eq $source -or $target.StartsWith($source + '\', $ic) -or $source.StartsWith($target + '\', $ic)) {
    Stop-Install "Source and target overlap: $source and $target."
}
# A junction or link anywhere on the way would send the mirror, and its deletions, somewhere else.
foreach ($p in @($interfaceDir, $addonsDir, $target)) {
    if (Test-ReparsePoint $p) {
        Stop-Install "Target path goes through a junction or symbolic link, which is refused: $p"
    }
}
if (Test-Path -LiteralPath $target -PathType Leaf) {
    Stop-Install "Target exists but is a file, not a folder: $target"
}

# --- Interface check ------------------------------------------------------------------------------------

$interfaceLine = Get-Content -LiteralPath $toc | Where-Object { $_ -match '^\s*##\s*Interface\s*:' } | Select-Object -First 1
$interfaces = @()
if ($interfaceLine) {
    $interfaces = @(($interfaceLine -replace '^\s*##\s*Interface\s*:', '') -split ',' | ForEach-Object { $_.Trim() })
}
$warnings = @()
if ($interfaces -notcontains $ExpectedInterface) {
    $found = '(none)'
    if ($interfaceLine) { $found = $interfaceLine.Trim() }
    $warnings += "$AddonName.toc does not list interface $ExpectedInterface (found: $found). The Forever client may refuse to load it."
}

# --- Plan -----------------------------------------------------------------------------------------------

$whatIf = [bool]$WhatIfPreference
$commit = Get-Commit $repoRoot

Write-Line "BisChecklist install$(if ($whatIf) { ' (WhatIf: nothing will be changed)' })"
Write-Line "  Source: $source"
Write-Line "  Target: $target"
Write-Line "  Game folder from: $wowDirFrom"
Write-Line "  Commit: $commit"
foreach ($w in $warnings) { Write-Warning $w }

$src = Get-Tree $source 'Source'
$dst = @{ Files = @{}; Dirs = @{} }
if (Test-Path -LiteralPath $target -PathType Container) { $dst = Get-Tree $target 'Target' }

$toCopy = @()
foreach ($rel in ($src.Files.Keys | Sort-Object)) {
    $s = Join-Path $source $rel
    $t = Join-Path $target $rel
    if ($dst.Dirs.ContainsKey($rel)) {
        $toCopy += @{ Rel = $rel; Kind = 'replaced' }
    } elseif (-not $dst.Files.ContainsKey($rel)) {
        $toCopy += @{ Rel = $rel; Kind = 'added' }
    } elseif ((Get-Sha256 $s) -ne (Get-Sha256 $t)) {
        $toCopy += @{ Rel = $rel; Kind = 'updated' }
    }
}
$filesToRemove = @($dst.Files.Keys | Where-Object { -not $src.Files.ContainsKey($_) } | Sort-Object)
# A target directory that is a file in the source must go too; deepest first so each is empty when removed.
$dirsToRemove = @($dst.Dirs.Keys | Where-Object { -not $src.Dirs.ContainsKey($_) } |
    Sort-Object -Property @{ Expression = { $_.Length } } -Descending)
$dirsToCreate = @($src.Dirs.Keys | Where-Object { -not $dst.Dirs.ContainsKey($_) } |
    Sort-Object -Property @{ Expression = { $_.Length } })

# --- Apply ----------------------------------------------------------------------------------------------

$copied = 0
$removed = 0
try {
    foreach ($d in @($interfaceDir, $addonsDir, $target)) {
        if (-not (Test-Path -LiteralPath $d)) {
            if ($PSCmdlet.ShouldProcess($d, 'Create directory')) {
                [void][System.IO.Directory]::CreateDirectory($d)
            }
        }
    }
    # Removals only ever delete single files and empty directories: nothing recursive.
    foreach ($rel in $filesToRemove) {
        $t = Join-Path $target $rel
        if ($PSCmdlet.ShouldProcess($t, 'Remove file')) {
            [System.IO.File]::SetAttributes($t, [System.IO.FileAttributes]::Normal)
            [System.IO.File]::Delete($t)
        }
        Write-Line "  $(if ($whatIf) { 'would remove' } else { 'removed' }): $rel"
        $removed++
    }
    foreach ($rel in $dirsToRemove) {
        $t = Join-Path $target $rel
        if ($PSCmdlet.ShouldProcess($t, 'Remove empty directory')) {
            [System.IO.Directory]::Delete($t, $false)
        }
        Write-Line "  $(if ($whatIf) { 'would remove' } else { 'removed' }): $rel\"
    }
    foreach ($rel in $dirsToCreate) {
        $t = Join-Path $target $rel
        if ($PSCmdlet.ShouldProcess($t, 'Create directory')) {
            [void][System.IO.Directory]::CreateDirectory($t)
        }
    }
    foreach ($item in $toCopy) {
        $s = Join-Path $source $item.Rel
        $t = Join-Path $target $item.Rel
        if ($PSCmdlet.ShouldProcess($t, "Copy from $s")) {
            if ([System.IO.File]::Exists($t)) {
                [System.IO.File]::SetAttributes($t, [System.IO.FileAttributes]::Normal)
            }
            [System.IO.File]::Copy($s, $t, $true)
        }
        Write-Line "  $(if ($whatIf) { 'would copy' } else { 'copied' }) ($($item.Kind)): $($item.Rel)"
        $copied++
    }
} catch {
    # .NET errors arrive wrapped (MethodInvocationException), so look down the chain for the real cause.
    $e = $_.Exception
    while ($e) {
        if ($e -is [System.UnauthorizedAccessException] -or $e -is [System.Security.SecurityException]) {
            Stop-Install ("Permission denied writing to $target`n  $($e.Message)`n" +
                "Hint: folders under Program Files need administrator rights to write. Either give your user " +
                "write access to $addonsDir once, or run this from an elevated PowerShell. This script will not " +
                "elevate itself.") 2
        }
        $e = $e.InnerException
    }
    Stop-Install "Install failed: $($_.Exception.Message)" 2
}

$verbCopied = 'copied'
$verbRemoved = 'removed'
if ($whatIf) { $verbCopied = 'would copy'; $verbRemoved = 'would remove' }
if ($copied -eq 0 -and $removed -eq 0) {
    Write-Line "  Already up to date: $($src.Files.Count) files, nothing copied or removed."
} else {
    Write-Line "  Done: $copied files $verbCopied, $removed files $verbRemoved, $($src.Files.Count) files in the add-on."
}
Write-Line 'Changed Lua files load on /reload; a new file or a TOC change needs a client restart.'
exit 0
