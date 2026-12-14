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
    2 failed while preparing, reading or writing. A refusal is normally made before anything changes, but a link
    that appears partway through a run is refused when it is found (exit 1), and the add-on may then be partly
    updated; the message says so.

.PARAMETER WowDir
    The _forever_ folder of the WoW: Forever client, as a full path such as D:\Games\World of Warcraft\_forever_.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts\install.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts\install.ps1 -WowDir "D:\Games\World of Warcraft\_forever_" -WhatIf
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
    $chain = New-Object System.Collections.Generic.List[string]
    $p = $Path
    while ($p) {
        $chain.Insert(0, $p)
        if ($Top -and $p -ieq $Top) { break }
        $p = [System.IO.Path]::GetDirectoryName($p)
    }
    # From the top down: reading the attributes of a path resolves every link above it, so a link to a network
    # share must be found before anything below it is touched.
    foreach ($c in $chain) {
        if (Test-ReparsePoint $c) {
            $msg = "$Label goes through a junction or symbolic link, which is refused: $c`n" +
                "Pass the real path of the folder instead of a linked one."
            # Found while applying, the link appeared after the run had started changing files.
            if ($script:phase -eq 'apply') {
                $msg += "`nThe add-on may be partly updated: remove the link and run the script again."
            }
            Stop-Install $msg
        }
    }
}

# Clears only the read-only bit, and only when it is set: a hard-linked file shares its attributes with a file
# outside the add-on folder.
function Clear-ReadOnly([string]$Path) {
    $attrs = [int][System.IO.File]::GetAttributes($Path)
    $readOnly = [int][System.IO.FileAttributes]::ReadOnly
    if (($attrs -band $readOnly) -eq 0) { return }
    # Directory is not a settable attribute, so drop it along with ReadOnly.
    $keep = $attrs -band (-bnot ($readOnly -bor [int][System.IO.FileAttributes]::Directory))
    if ($keep -eq 0) { $keep = [int][System.IO.FileAttributes]::Normal }
    # ToObject, not a cast: bits the enum does not name (OneDrive's pinned, 0x80000) would make a cast fail.
    [System.IO.File]::SetAttributes($Path, [System.Enum]::ToObject([System.IO.FileAttributes], $keep))
}

$PathHelperSource = @'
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

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern uint GetLongPathNameW(string shortPath, StringBuilder longPath, uint length);

    // An existing path with 8.3 short names expanded, and nothing else resolved.
    public static string Long(string path) {
        StringBuilder sb = new StringBuilder(32768);
        uint n = GetLongPathNameW(path, sb, (uint)sb.Capacity);
        if (n == 0 || n >= sb.Capacity) throw new Win32Exception(Marshal.GetLastWin32Error(), "Cannot expand " + path);
        return sb.ToString();
    }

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
    # These override -C, so the Commit line could describe another repository (say, from a git hook). Cleared for
    # this call only, then restored.
    $gitVars = @('GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'GIT_OBJECT_DIRECTORY', 'GIT_COMMON_DIR')
    $savedVars = @{}
    foreach ($name in $gitVars) {
        $savedVars[$name] = [System.Environment]::GetEnvironmentVariable($name)
        [System.Environment]::SetEnvironmentVariable($name, $null)
    }
    try {
        # Read-only: take no optional locks, and never run a configured fsmonitor hook.
        $out = & git --no-optional-locks -c core.fsmonitor=false -C $RepoRoot @GitArgs 2>$null
        if ($LASTEXITCODE -ne 0) { return $null }
        # One string, so an empty result stays distinct from a failure ($null).
        return ((@($out) | ForEach-Object { [string]$_ }) -join "`n").Trim()
    } catch {
        return $null
    } finally {
        $ErrorActionPreference = $old
        foreach ($name in $gitVars) { [System.Environment]::SetEnvironmentVariable($name, $savedVars[$name]) }
    }
}

function Get-Commit([string]$RepoRoot) {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { return 'unknown (git not found)' }
    # A copy of the add-on sitting inside some other repository must not report that repository's commit. The
    # prefix is empty only at the top of a checkout; comparing paths instead breaks on non-ASCII names, which
    # PowerShell 5.1 misreads in git's UTF-8 output.
    $prefix = Invoke-Git $RepoRoot @('rev-parse', '--show-prefix')
    if ($null -eq $prefix) { return 'unknown (not a git checkout)' }
    if ($prefix) {
        return 'unknown (this folder is not the top of a git checkout, but inside another repository)'
    }
    $commit = Invoke-Git $RepoRoot @('rev-parse', '--short', 'HEAD')
    if (-not $commit) { return 'unknown (no commit yet)' }
    # Everything in the folder is installed, including files git does not track or ignores.
    $dirty = Invoke-Git $RepoRoot @('status', '--porcelain', '--untracked-files=all', '--ignored', '--', $AddonName)
    if ($null -eq $dirty) { return "$commit (could not check for local changes)" }
    if ($dirty) {
        return "$commit (modified: $AddonName has uncommitted, untracked or ignored files, which are installed too)"
    }
    # git status does not see edits to files marked assume-unchanged (lower-case tag) or skip-worktree (S).
    $tags = Invoke-Git $RepoRoot @('ls-files', '-v', '--', $AddonName)
    if ($null -eq $tags) { return "$commit (could not check for local changes)" }
    $hidden = @($tags -split "`n" | Where-Object { $_ -cmatch '^([a-z]|S) ' })
    if ($hidden.Count -gt 0) {
        return "$commit (maybe modified: $($hidden.Count) files in $AddonName are marked assume-unchanged or skip-worktree, so git cannot show their local edits)"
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

# First, before anything is compiled or touched: an elevated run would follow whatever path any program has put
# in WOW_FOREVER_DIR or in this script. There is deliberately no switch to override this.
$principal = New-Object System.Security.Principal.WindowsPrincipal([System.Security.Principal.WindowsIdentity]::GetCurrent())
if ($principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Stop-Install ("Refusing to run as administrator. Run it from a normal PowerShell. If the AddOns folder is " +
        "not writable, see the permission hint in the README. With UAC turned off, or as the built-in " +
        "Administrator account, every shell is elevated: install by hand instead (see the README).")
}

$script:phase = 'prepare'
Add-Type -TypeDefinition $PathHelperSource
$script:phase = 'check'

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
if ($rawWowDir.Contains('"')) {
    Stop-Install ("The game folder from $wowDirFrom contains a double quote: $rawWowDir`n" +
        "In a Command Prompt, or in Windows PowerShell 5.1 with a path that has spaces, a backslash just before the closing quote (`"...\_forever_\`") escapes the quote and " +
        "swallows the arguments after it, such as -WhatIf. Remove the trailing backslash and run it again.")
}
if ($rawWowDir.IndexOfAny([char[]]'*?<>|') -ge 0) {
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

# Built from the checked text, not with GetFullPath: that expands 8.3 short names by reading the disk, through any
# link on the way, before the link check below.
$wow = $rawWowDir.Substring(0, 2).ToUpperInvariant() + '\' + ($segments -join '\')
$interfaceDir = Join-Path $wow 'Interface'
$addonsDir = Join-Path $interfaceDir 'AddOns'
$target = Join-Path $addonsDir $AddonName

# A junction anywhere from the drive root down would send the mirror, and its deletions, somewhere else. Checked
# before the first Test-Path, which would otherwise follow a link to a network share.
Assert-NoLink $target '' 'The target path'
if (-not (Test-Path -LiteralPath $wow -PathType Container)) {
    Stop-Install "The _forever_ folder does not exist: $wow (from $wowDirFrom).`n$hint"
}
foreach ($p in @($interfaceDir, $addonsDir, $target)) {
    if (Test-Path -LiteralPath $p -PathType Leaf) {
        Stop-Install "$p exists but is a file, not a folder."
    }
}

# Compare the paths the file system really uses, so a subst drive or 8.3 alias cannot hide an overlap. Apart from
# 8.3 short names, the game folder must already be its own real path: a subst drive hides links behind it.
$wowFinal = [BisChecklistInstallPath]::Final($wow)
$wowLong = [BisChecklistInstallPath]::Long($wow).TrimEnd('\')
if ($wowFinal.TrimEnd('\') -ine $wowLong) {
    Stop-Install ("The game folder $wow resolves to $wowFinal (a subst drive or a link?).`n" +
        "Pass the real path of the folder instead.")
}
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

# A "No" to one -Confirm prompt must not break the steps after it: once a prompt has been declined, steps whose
# folder was kept or not created are skipped and reported. Without a decline the same state is an error, so it
# still fails instead of being skipped.
$declined = $false
function Write-Skip([string]$What, [string]$Why) { Write-Output "  skipped: $What ($Why)" }

# Every write and delete re-checks for links inside its ShouldProcess block, after any -Confirm wait, so a folder
# swapped for a junction while a prompt is open is still refused.
foreach ($d in @($interfaceDir, $addonsDir, $target)) {
    if (-not (Test-Path -LiteralPath $d)) {
        if ($declined -and -not [System.IO.Directory]::Exists([System.IO.Path]::GetDirectoryName($d))) {
            Write-Skip "$d\" 'its parent folder was not created'
            continue
        }
        if ($PSCmdlet.ShouldProcess($d, 'Create folder')) {
            Assert-NoLink $d '' 'The target path'
            [void][System.IO.Directory]::CreateDirectory($d)
            Write-Output "  ${verbCreated}: $d\"
            $dirChanges++
        } elseif ($whatIf) {
            Write-Output "  ${verbCreated}: $d\"
            $dirChanges++
        } else {
            $declined = $true
        }
    }
}
# Removals only ever delete single files and empty folders: nothing recursive.
foreach ($rel in $filesToRemove) {
    $t = Join-Path $target $rel
    if ($PSCmdlet.ShouldProcess($t, 'Remove file')) {
        Assert-NoLink $t '' 'The target path'
        Clear-ReadOnly $t
        [System.IO.File]::Delete($t)
        Write-Output "  ${verbRemoved}: $rel"
        $removed++
    } elseif ($whatIf) {
        Write-Output "  ${verbRemoved}: $rel"
        $removed++
    } else {
        $declined = $true
    }
}
foreach ($rel in $dirsToRemove) {
    $t = Join-Path $target $rel
    if ($declined -and [System.IO.Directory]::GetFileSystemEntries($t).Length -gt 0) {
        Write-Skip "$rel\" 'not empty, because something in it was kept'
        continue
    }
    if ($PSCmdlet.ShouldProcess($t, 'Remove empty folder')) {
        Assert-NoLink $t '' 'The target path'
        # A read-only folder cannot be deleted until that bit is cleared.
        Clear-ReadOnly $t
        [System.IO.Directory]::Delete($t, $false)
        Write-Output "  ${verbRemoved}: $rel\"
        $dirChanges++
    } elseif ($whatIf) {
        Write-Output "  ${verbRemoved}: $rel\"
        $dirChanges++
    } else {
        $declined = $true
    }
}
foreach ($rel in $dirsToCreate) {
    $t = Join-Path $target $rel
    if ($declined) {
        if (-not [System.IO.Directory]::Exists([System.IO.Path]::GetDirectoryName($t))) {
            Write-Skip "$rel\" 'its parent folder was not created'
            continue
        }
        if ([System.IO.File]::Exists($t)) {
            Write-Skip "$rel\" 'a file that was kept is in the way'
            continue
        }
    }
    if ($PSCmdlet.ShouldProcess($t, 'Create folder')) {
        Assert-NoLink $t '' 'The target path'
        [void][System.IO.Directory]::CreateDirectory($t)
        $dirChanges++
    } elseif ($whatIf) {
        $dirChanges++
    } else {
        $declined = $true
    }
}
foreach ($item in $toCopy) {
    $s = Join-Path $source $item.Rel
    $t = Join-Path $target $item.Rel
    $folder = [System.IO.Path]::GetDirectoryName($t)
    if ($declined) {
        if (-not [System.IO.Directory]::Exists($folder)) {
            Write-Skip $item.Rel 'its folder was not created'
            continue
        }
        if ([System.IO.Directory]::Exists($t)) {
            Write-Skip $item.Rel 'a folder that was kept is in the way'
            continue
        }
    }
    if ($PSCmdlet.ShouldProcess($t, "Copy from $s")) {
        Assert-NoLink $s $source 'The source path'
        Assert-NoLink $t '' 'The target path'
        # Copy to a new name beside it first, so the installed file stays until its replacement is written.
        # Then delete and move rather than overwrite: overwriting a hard link would write into the file it shares.
        # A short name, so long game paths still fit.
        $temp = Join-Path $folder ('.' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.tmp')
        $written = $false
        try {
            [System.IO.File]::Copy($s, $temp, $false)
            $written = $true
            # The copy takes the source's read-only bit, which would block deleting it below.
            Clear-ReadOnly $temp
            if ([System.IO.File]::Exists($t)) {
                Clear-ReadOnly $t
                [System.IO.File]::Delete($t)
            }
            [System.IO.File]::Move($temp, $t)
        } finally {
            # Keep the new copy only if it is all that is left of this file.
            # A cleanup failure must not replace the error that got us here.
            try {
                if ([System.IO.File]::Exists($temp) -and (-not $written -or [System.IO.File]::Exists($t))) {
                    Clear-ReadOnly $temp
                    [System.IO.File]::Delete($temp)
                }
            } catch {
                Write-Warning "Could not remove the temporary file $temp; the next run removes it."
            }
        }
        Write-Output "  $verbCopied ($($item.Kind)): $($item.Rel)"
        $copied++
    } elseif ($whatIf) {
        Write-Output "  $verbCopied ($($item.Kind)): $($item.Rel)"
        $copied++
    } else {
        $declined = $true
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
    if ($script:phase -eq 'prepare') {
        Stop-Install "Could not compile the path helper (Add-Type; is %TEMP% writable?): $detail`n$state" 2
    }
    if ($script:phase -eq 'apply') {
        $state = 'The add-on may be partly updated: fix the cause and run the script again.'
    }
    if ($denied) {
        # The account running this script, not whoever opens the administrator prompt: with a separate admin
        # account, %USERNAME% there would grant the admin instead.
        $me = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
        Stop-Install ("Permission denied: $($denied.Message)`n$state`n" +
            "Hint: folders under Program Files are not writable by normal users. Once, from an administrator Command " +
            "Prompt, create the add-on folder and give this account ($me) write access to it:`n" +
            "  mkdir `"$target`"`n" +
            "  icacls `"$target`" /grant `"${me}:(OI)(CI)M`"`n" +
            "then run this script again from a normal PowerShell as $me. Do not run this script as administrator.") 2
    }
    Stop-Install "Install failed: $detail`n$state" 2
}
