<#
.SYNOPSIS
    Installs the BisChecklist add-on from this checkout into the WoW: Forever client.

.DESCRIPTION
    Mirrors <repo>\BisChecklist into <WowDir>\Interface\AddOns\BisChecklist: copies new and changed files and
    removes files that are no longer in the source. Apart from creating Interface and Interface\AddOns when a fresh
    client lacks them, it writes and deletes nothing outside that folder. It never starts the game, elevates or
    downloads anything, and it refuses to run as administrator.

    The game folder is the _forever_ folder, found in this order: the -WowDir parameter, the WOW_FOREVER_DIR
    environment variable, then C:\Program Files (x86)\World of Warcraft\_forever_. It must be a full path with a
    drive letter whose last folder is _forever_.

    Exit codes: 0 installed (or nothing to do), 1 refused (bad path, missing folder, bad source, elevated),
    2 failed while reading or writing.

.PARAMETER WowDir
    The _forever_ folder of the WoW: Forever client, as a full path such as D:\Games\World of Warcraft\_forever_.

.PARAMETER AllowElevated
    Run even as administrator. For CI runners, which are always elevated; do not use it otherwise.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts\install.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts\install.ps1 -WowDir "D:\Games\World of Warcraft\_forever_" -WhatIf
#>
# Windows PowerShell 5.1: no PowerShell 7 syntax (&&, ||, ?:, ??) in this file.
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$WowDir,
    [switch]$AllowElevated
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$AddonName = 'BisChecklist'
$ExpectedInterface = '16001'
$DefaultWowDir = 'C:\Program Files (x86)\World of Warcraft\_forever_'

$script:phase = 'check'

function Stop-Install([string]$Message, [int]$Code = 1) {
    [Console]::Error.WriteLine("install.ps1: ERROR: $Message")
    exit $Code
}

function Test-ReparsePoint([string]$Path) {
    # A dangling junction is a reparse point that Test-Path calls missing, so ask for the attributes directly.
    try {
        $attrs = [System.IO.File]::GetAttributes($Path)
    } catch {
        # .NET errors arrive wrapped (MethodInvocationException), so look at the real cause.
        $e = $_.Exception
        if ($e.InnerException) { $e = $e.InnerException }
        if ($e -is [System.IO.FileNotFoundException] -or $e -is [System.IO.DirectoryNotFoundException]) { return $false }
        throw
    }
    return (($attrs -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
}

# Refuses when $Path, or any folder above it up to and including $Top (the drive root when $Top is empty), is a
# junction or symbolic link. Called while planning and again right before each write or delete.
function Assert-NoLink([string]$Path, [string]$Top, [string]$Label) {
    $p = $Path
    while ($p) {
        if (Test-ReparsePoint $p) {
            Stop-Install ("$Label goes through a junction or symbolic link, which is refused: $p`n" +
                "Pass the real path of the folder instead of a linked one.")
        }
        if ($Top -and $p -ieq $Top) { return }
        $p = [System.IO.Path]::GetDirectoryName($p)
    }
}

Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

public static class BisChecklistInstallPath {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr security,
        uint disposition, uint flags, IntPtr template);

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern uint GetFinalPathNameByHandleW(SafeFileHandle handle, StringBuilder path, uint length, uint flags);

    // The path the file system really uses for an existing file or folder: links, subst drives,
    // 8.3 names and case all resolved.
    public static string Final(string path) {
        // No access rights; share everything; OPEN_EXISTING; FILE_FLAG_BACKUP_SEMANTICS so folders open too.
        using (SafeFileHandle h = CreateFileW(path, 0, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero)) {
            if (h.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error(), "Cannot open " + path);
            StringBuilder sb = new StringBuilder(32768);
            uint n = GetFinalPathNameByHandleW(h, sb, (uint)sb.Capacity, 0);
            if (n == 0 || n >= sb.Capacity) throw new Win32Exception(Marshal.GetLastWin32Error(), "Cannot resolve " + path);
            string s = sb.ToString();
            if (s.StartsWith(@"\\?\UNC\")) return @"\\" + s.Substring(8);
            if (s.StartsWith(@"\\?\")) return s.Substring(4);
            return s;
        }
    }
}
'@

function Test-Inside([string]$Inner, [string]$Outer) {
    return ($Inner -ieq $Outer) -or $Inner.StartsWith($Outer.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase)
}

function Test-BadName([string]$Name) {
    # Win32 strips trailing dots and spaces, so "Core.lua." would act on Core.lua.
    return $Name.EndsWith('.') -or $Name.EndsWith(' ')
}

# Lists every file and folder under $Root as relative paths. Refuses to walk through a junction or symbolic link,
# or to touch a name Win32 would rewrite, so a mirror can never reach outside the folder it was given.
function Get-Tree([string]$Root, [string]$Label) {
    $files = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $dirs = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $pending = New-Object 'System.Collections.Generic.Stack[string]'
    $pending.Push($Root)
    while ($pending.Count -gt 0) {
        $dir = $pending.Pop()
        foreach ($entry in [System.IO.Directory]::GetFileSystemEntries($dir)) {
            $rel = $entry.Substring($Root.Length + 1)
            $name = [System.IO.Path]::GetFileName($entry)
            if (Test-ReparsePoint $entry) {
                Stop-Install "$Label contains a junction or symbolic link, which this script will not follow: $entry"
            }
            if (Test-BadName $name) {
                Stop-Install "$Label contains a name ending in a dot or space, which Windows would rewrite: $entry"
            }
            if ($name -ieq '.git') {
                Stop-Install "$Label contains a .git folder, so it looks like a checkout, not an installed add-on: $entry"
            }
            if ([System.IO.Directory]::Exists($entry)) {
                [void]$dirs.Add($rel)
                $pending.Push($entry)
            } else {
                [void]$files.Add($rel)
            }
        }
    }
    return New-Object PSObject -Property @{ Files = $files; Dirs = $dirs }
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

function Invoke-Git([string]$RepoRoot, [string[]]$GitArgs) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & git -C $RepoRoot @GitArgs 2>$null
        if ($LASTEXITCODE -ne 0) { return $null }
        # One string, so an empty result stays distinct from a failure ($null).
        return ((@($out) | ForEach-Object { [string]$_ }) -join "`n").Trim()
    } catch {
        return $null
    } finally {
        $ErrorActionPreference = $old
    }
}

function Get-Commit([string]$RepoRoot) {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { return 'unknown (git not found)' }
    $head = Invoke-Git $RepoRoot @('rev-parse', '--short', 'HEAD')
    if (-not $head) { return 'unknown (not a git checkout)' }
    $commit = $head
    # Everything in the folder is installed, including files git does not track or ignores.
    $dirty = Invoke-Git $RepoRoot @('status', '--porcelain', '--untracked-files=all', '--ignored', '--', $AddonName)
    if ($null -eq $dirty) { return "$commit (could not check for local changes)" }
    if ($dirty) {
        return "$commit (modified: $AddonName has uncommitted, untracked or ignored files, which are installed too)"
    }
    return $commit
}

function Get-PermissionError($ErrorRecord) {
    $e = $ErrorRecord.Exception
    while ($e) {
        if ($e -is [System.UnauthorizedAccessException] -or $e -is [System.Security.SecurityException]) { return $e }
        $e = $e.InnerException
    }
    return $null
}

function Get-InnerMessage($ErrorRecord) {
    $e = $ErrorRecord.Exception
    while ($e.InnerException) { $e = $e.InnerException }
    return $e.Message
}

try {

# --- Not as administrator -------------------------------------------------------------------------------

$principal = New-Object System.Security.Principal.WindowsPrincipal([System.Security.Principal.WindowsIdentity]::GetCurrent())
if ($principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator) -and -not $AllowElevated) {
    Stop-Install ("Refusing to run as administrator: an elevated run would follow whatever path any program " +
        "has put in WOW_FOREVER_DIR or in this script. Run it from a normal PowerShell. If the AddOns folder is " +
        "not writable, see the permission hint in the README.")
}

# --- Source ---------------------------------------------------------------------------------------------

$repoRoot = [System.IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
$source = Join-Path $repoRoot $AddonName
$toc = Join-Path $source "$AddonName.toc"
if (-not (Test-Path -LiteralPath $source -PathType Container)) {
    Stop-Install "Source folder not found: $source"
}
if (Test-ReparsePoint $source) {
    Stop-Install "Source folder is a junction or symbolic link: $source"
}
if (-not (Test-Path -LiteralPath $toc -PathType Leaf)) {
    Stop-Install "Source has no $AddonName.toc, so it is not the add-on: $source"
}
# A partial checkout would otherwise mirror its gaps into the game: every file the TOC loads must be here.
$tocLines = @(Get-Content -LiteralPath $toc)
$tocFiles = @($tocLines | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
if ($tocFiles.Count -eq 0) {
    Stop-Install "$AddonName.toc lists no files to load, so the source is incomplete: $toc"
}
$missing = @($tocFiles | Where-Object {
    ($_ -split '[\\/]') -contains '..' -or -not (Test-Path -LiteralPath (Join-Path $source $_) -PathType Leaf)
})
if ($missing.Count -gt 0) {
    Stop-Install "$AddonName.toc lists files that are missing from the source (partial checkout?): $($missing -join ', ')"
}

# --- Game folder ----------------------------------------------------------------------------------------

$hint = "Set WOW_FOREVER_DIR to the full path of your _forever_ folder, for example:`n" +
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
# Checked as text before anything touches the disk: a UNC path would send credentials to that server, and a
# relative or drive-relative path would land somewhere unplanned.
if ($rawWowDir -notmatch '^[A-Za-z]:[\\/]') {
    Stop-Install "The game folder from $wowDirFrom must be a full path starting with a drive letter, such as D:\...: $rawWowDir`n$hint"
}
if ($rawWowDir.IndexOfAny([char[]]'*?<>|"') -ge 0) {
    Stop-Install "The game folder from $wowDirFrom contains a character that is not allowed in a path: $rawWowDir"
}
$segments = @($rawWowDir.Substring(3) -split '[\\/]' | Where-Object { $_ -ne '' })
foreach ($segment in $segments) {
    if ($segment -eq '..' -or $segment -eq '.') {
        Stop-Install "The game folder from $wowDirFrom contains a '$segment' segment, which is refused: $rawWowDir"
    }
    if (Test-BadName $segment) {
        Stop-Install "The game folder from $wowDirFrom has a folder name ending in a dot or space, which is refused: $rawWowDir"
    }
}
if ($segments.Count -eq 0 -or $segments[-1] -ine '_forever_') {
    Stop-Install "The game folder from $wowDirFrom must be the _forever_ folder itself: $rawWowDir`n$hint"
}

$drive = New-Object System.IO.DriveInfo($rawWowDir.Substring(0, 1))
if ($drive.DriveType -eq [System.IO.DriveType]::Network) {
    Stop-Install "The game folder from $wowDirFrom is on a network drive, which is refused: $rawWowDir"
}
if ($drive.DriveType -eq [System.IO.DriveType]::NoRootDirectory) {
    Stop-Install "The drive of the game folder from $wowDirFrom does not exist: $rawWowDir`n$hint"
}

$wow = [System.IO.Path]::GetFullPath($rawWowDir).TrimEnd('\')
if (-not (Test-Path -LiteralPath $wow -PathType Container)) {
    Stop-Install "The _forever_ folder does not exist: $wow (from $wowDirFrom).`n$hint"
}

# --- Target ---------------------------------------------------------------------------------------------

$interfaceDir = Join-Path $wow 'Interface'
$addonsDir = Join-Path $interfaceDir 'AddOns'
$target = Join-Path $addonsDir $AddonName

# A junction anywhere from the drive root down would send the mirror, and its deletions, somewhere else.
Assert-NoLink $target '' 'The target path'
if (Test-Path -LiteralPath $target -PathType Leaf) {
    Stop-Install "Target exists but is a file, not a folder: $target"
}

# Compare the paths the file system really uses, so a subst drive or 8.3 alias cannot hide an overlap.
$wowFinal = [BisChecklistInstallPath]::Final($wow)
$targetFinal = $wowFinal.TrimEnd('\') + '\Interface\AddOns\' + $AddonName
if (Test-Path -LiteralPath $target) {
    $actual = [BisChecklistInstallPath]::Final($target)
    if ($actual -ine $targetFinal) {
        Stop-Install "Target is not exactly $targetFinal (it resolves to $actual)."
    }
}
$repoFinal = [BisChecklistInstallPath]::Final($repoRoot)
if ((Test-Inside $repoFinal $targetFinal) -or (Test-Inside $targetFinal $repoFinal)) {
    Stop-Install "This checkout ($repoFinal) and the target ($targetFinal) overlap; the mirror would delete the checkout."
}

# --- Interface check ------------------------------------------------------------------------------------

$interfaceLine = $tocLines | Where-Object { $_ -match '^\s*##\s*Interface\s*:' } | Select-Object -First 1
$interfaces = @()
if ($interfaceLine) {
    $interfaces = @(($interfaceLine -replace '^\s*##\s*Interface\s*:', '') -split ',' | ForEach-Object { $_.Trim() })
}

# --- Plan -----------------------------------------------------------------------------------------------

$whatIf = [bool]$WhatIfPreference
$verbCopied = 'copied'
$verbRemoved = 'removed'
$verbCreated = 'created'
if ($whatIf) { $verbCopied = 'would copy'; $verbRemoved = 'would remove'; $verbCreated = 'would create' }

Write-Output "BisChecklist install$(if ($whatIf) { ' (WhatIf: nothing will be changed)' })"
Write-Output "  Source: $source"
Write-Output "  Target: $target"
Write-Output "  Game folder from: $wowDirFrom"
Write-Output "  Commit: $(Get-Commit $repoRoot)"
if ($interfaces -notcontains $ExpectedInterface) {
    $found = '(none)'
    if ($interfaceLine) { $found = $interfaceLine.Trim() }
    Write-Warning "$AddonName.toc does not list interface $ExpectedInterface (found: $found). The Forever client may refuse to load it."
}

$script:phase = 'plan'
$src = Get-Tree $source 'Source'
$dst = New-Object PSObject -Property @{
    Files = (New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase))
    Dirs = (New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase))
}
if (Test-Path -LiteralPath $target -PathType Container) { $dst = Get-Tree $target 'Target' }

$toCopy = @()
foreach ($rel in @($src.Files | Sort-Object)) {
    if ($dst.Dirs.Contains($rel)) {
        $toCopy += New-Object PSObject -Property @{ Rel = $rel; Kind = 'replaced' }
    } elseif (-not $dst.Files.Contains($rel)) {
        $toCopy += New-Object PSObject -Property @{ Rel = $rel; Kind = 'added' }
    } elseif ((Get-Sha256 (Join-Path $source $rel)) -ne (Get-Sha256 (Join-Path $target $rel))) {
        $toCopy += New-Object PSObject -Property @{ Rel = $rel; Kind = 'updated' }
    }
}
$filesToRemove = @($dst.Files | Where-Object { -not $src.Files.Contains($_) } | Sort-Object)
# Deepest first, so each folder is empty when it is removed.
$dirsToRemove = @($dst.Dirs | Where-Object { -not $src.Dirs.Contains($_) } |
    Sort-Object -Property @{ Expression = { $_.Length } } -Descending)
$dirsToCreate = @($src.Dirs | Where-Object { -not $dst.Dirs.Contains($_) } |
    Sort-Object -Property @{ Expression = { $_.Length } })

# --- Apply ----------------------------------------------------------------------------------------------

$script:phase = 'apply'
$copied = 0
$removed = 0
$dirChanges = 0

foreach ($d in @($interfaceDir, $addonsDir, $target)) {
    if (-not (Test-Path -LiteralPath $d)) {
        Assert-NoLink $d '' 'The target path'
        if ($PSCmdlet.ShouldProcess($d, 'Create folder')) {
            [void][System.IO.Directory]::CreateDirectory($d)
            Write-Output "  ${verbCreated}: $d\"
            $dirChanges++
        } elseif ($whatIf) {
            Write-Output "  ${verbCreated}: $d\"
            $dirChanges++
        }
    }
}
# Removals only ever delete single files and empty folders: nothing recursive.
foreach ($rel in $filesToRemove) {
    $t = Join-Path $target $rel
    Assert-NoLink $t '' 'The target path'
    if ($PSCmdlet.ShouldProcess($t, 'Remove file')) {
        [System.IO.File]::SetAttributes($t, [System.IO.FileAttributes]::Normal)
        [System.IO.File]::Delete($t)
        Write-Output "  ${verbRemoved}: $rel"
        $removed++
    } elseif ($whatIf) {
        Write-Output "  ${verbRemoved}: $rel"
        $removed++
    }
}
foreach ($rel in $dirsToRemove) {
    $t = Join-Path $target $rel
    Assert-NoLink $t '' 'The target path'
    if ($PSCmdlet.ShouldProcess($t, 'Remove empty folder')) {
        # A read-only folder cannot be deleted until its attributes are cleared.
        [System.IO.File]::SetAttributes($t, [System.IO.FileAttributes]::Normal)
        [System.IO.Directory]::Delete($t, $false)
        Write-Output "  ${verbRemoved}: $rel\"
        $dirChanges++
    } elseif ($whatIf) {
        Write-Output "  ${verbRemoved}: $rel\"
        $dirChanges++
    }
}
foreach ($rel in $dirsToCreate) {
    $t = Join-Path $target $rel
    Assert-NoLink $t '' 'The target path'
    if ($PSCmdlet.ShouldProcess($t, 'Create folder')) {
        [void][System.IO.Directory]::CreateDirectory($t)
        $dirChanges++
    } elseif ($whatIf) {
        $dirChanges++
    }
}
foreach ($item in $toCopy) {
    $s = Join-Path $source $item.Rel
    $t = Join-Path $target $item.Rel
    Assert-NoLink $s $source 'The source path'
    Assert-NoLink $t '' 'The target path'
    if ($PSCmdlet.ShouldProcess($t, "Copy from $s")) {
        # Delete, then copy without overwrite: overwriting a hard link would write into the file it shares.
        if ([System.IO.File]::Exists($t)) {
            [System.IO.File]::SetAttributes($t, [System.IO.FileAttributes]::Normal)
            [System.IO.File]::Delete($t)
        }
        [System.IO.File]::Copy($s, $t, $false)
        Write-Output "  $verbCopied ($($item.Kind)): $($item.Rel)"
        $copied++
    } elseif ($whatIf) {
        Write-Output "  $verbCopied ($($item.Kind)): $($item.Rel)"
        $copied++
    }
}

if ($copied -eq 0 -and $removed -eq 0 -and $dirChanges -eq 0) {
    Write-Output "  Nothing changed: $($src.Files.Count) files in the add-on."
} else {
    Write-Output "  Done: $copied files $verbCopied, $removed files $verbRemoved, $($src.Files.Count) files in the add-on."
}
Write-Output 'Changed Lua files load on /reload; a new file or a TOC change needs a client restart.'
exit 0

} catch {
    $denied = Get-PermissionError $_
    $detail = Get-InnerMessage $_
    if ($script:phase -eq 'check') {
        Stop-Install "Could not check the paths: $detail" 1
    }
    $state = 'Nothing was changed.'
    if ($script:phase -eq 'apply') {
        $state = 'The add-on may be partly updated: fix the cause and run the script again.'
    }
    if ($denied) {
        Stop-Install ("Permission denied: $($denied.Message)`n$state`n" +
            "Hint: folders under Program Files are not writable by normal users. Once, from an administrator Command " +
            "Prompt, create the add-on folder and give your user write access to it:`n" +
            "  mkdir `"$target`"`n" +
            "  icacls `"$target`" /grant `"%USERNAME%:(OI)(CI)M`"`n" +
            "then run this script again from a normal PowerShell. Do not run this script as administrator.") 2
    }
    Stop-Install "Install failed: $detail`n$state" 2
}
