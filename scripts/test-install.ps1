<#
.SYNOPSIS
    Tests scripts\install.ps1 against fake _forever_ folders in a temp directory.

.DESCRIPTION
    Plain Windows PowerShell 5.1, no Pester needed. Each case copies install.ps1 and the add-on into a throwaway
    checkout under %TEMP%, points the script's default game folder at a fake _forever_ folder there, runs it in a
    child process the way an agent does, and checks the exit code, the output and the files on disk. Exits 0 when
    every case passes, 1 otherwise.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy RemoteSigned -File scripts\test-install.ps1

.PARAMETER Only
    Run only the cases whose name matches this wildcard pattern. Used by the suite itself to run one probe
    case in a child process.
#>
# CmdletBinding, so a misspelled parameter (such as -Onyl) is an error, not silently ignored.
[CmdletBinding()]
param(
    [string]$Only
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$installScript = Join-Path $PSScriptRoot 'install.ps1'
$selfScript = $MyInvocation.MyCommand.Path
$addonSource = Join-Path $repoRoot 'BisChecklist'
$script:failures = 0
$script:passes = 0
$script:skips = 0

$principal = New-Object System.Security.Principal.WindowsPrincipal([System.Security.Principal.WindowsIdentity]::GetCurrent())
$isElevated = $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
$gitAvailable = [bool](Get-Command git -ErrorAction SilentlyContinue)

# Environment variables that point git at another repository whatever -C says.
$gitEnvVars = @('GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'GIT_OBJECT_DIRECTORY', 'GIT_COMMON_DIR')

# Runs git in $Dir for test setup, with the variables above cleared for the call, so it can only ever act on the
# sandbox repository it names. Variables that inject configuration (GIT_CONFIG, GIT_CONFIG_GLOBAL,
# GIT_CONFIG_COUNT with GIT_CONFIG_KEY_n and GIT_CONFIG_VALUE_n, and so on) and GIT_TEMPLATE_DIR are cleared too.
function Invoke-TestGit([string]$Dir, [string[]]$GitArgs, [switch]$Check) {
    $names = @($gitEnvVars) + @('GIT_TEMPLATE_DIR') +
        @(Get-ChildItem Env: | Where-Object { $_.Name -like 'GIT_CONFIG*' } | ForEach-Object { $_.Name })
    $saved = @{}
    foreach ($name in $names) {
        $saved[$name] = [System.Environment]::GetEnvironmentVariable($name)
        [System.Environment]::SetEnvironmentVariable($name, $null)
    }
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        # Output is returned as strings; setup calls discard it with [void]. Stderr lines arrive as ErrorRecords,
        # whose text is in .Exception.Message (a blank one would otherwise print as its type name).
        $out = @(& git -C $Dir @GitArgs 2>&1 | ForEach-Object {
            if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message } else { [string]$_ }
        })
        # With -Check a failed git call stops the case, instead of letting it run on a half-made repository.
        if ($Check -and $LASTEXITCODE -ne 0) {
            throw "git $($GitArgs -join ' ') failed in ${Dir} (exit $LASTEXITCODE): $($out -join ' ')"
        }
        $out
    } finally {
        $ErrorActionPreference = $old
        foreach ($name in $names) { [System.Environment]::SetEnvironmentVariable($name, $saved[$name]) }
    }
}

# A git checkout with one commit of everything in $Dir. The commit runs no hooks and signs nothing, whatever the
# user's global configuration says.
function New-TestRepo([string]$Dir) {
    [void](Invoke-TestGit $Dir @('init', '-q') -Check)
    [void](Invoke-TestGit $Dir @('add', '-A') -Check)
    [void](Invoke-TestGit $Dir @('-c', 'user.name=test', '-c', 'user.email=test@example.invalid',
        '-c', 'core.hooksPath=NUL', '-c', 'commit.gpgsign=false', 'commit', '-q', '-m', 'test') -Check)
}

# --- Sandbox --------------------------------------------------------------------------------------------

# Copies the add-on and install.ps1 into $Repo, patching the script for the sandbox. $Elevated is 'false' (the
# normal cases, so they also run on CI runners, which are always elevated), 'true' (to test the refusal on any
# machine) or 'real' (unpatched detection).
function Copy-Checkout([string]$Repo, [string]$DefaultWowDir, [string]$Elevated = 'false', [switch]$BreakMove) {
    [void](New-Item -ItemType Directory -Path (Join-Path $Repo 'scripts') -Force)
    $text = [System.IO.File]::ReadAllText($installScript)
    # Point the default game folder into the sandbox, so no test can ever reach a real install.
    $line = '$DefaultWowDir = ''C:\Program Files (x86)\World of Warcraft\_forever_'''
    if (-not $text.Contains($line)) { throw 'install.ps1 no longer has the expected $DefaultWowDir line' }
    $text = $text.Replace($line, "`$DefaultWowDir = '$($DefaultWowDir -replace "'", "''")'")
    $check = '$principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)'
    if (-not $text.Contains($check)) { throw 'install.ps1 no longer has the expected elevation check' }
    if ($Elevated -ne 'real') { $text = $text.Replace($check, "`$$Elevated") }
    if ($BreakMove) {
        # Make the final rename of a copied file fail, after the copy and the delete of the old file.
        $move = '[System.IO.File]::Move($temp, $t)'
        if (-not $text.Contains($move)) { throw 'install.ps1 no longer has the expected Move call' }
        $text = $text.Replace($move, "throw 'simulated rename failure'")
    }
    [System.IO.File]::WriteAllText((Join-Path $Repo 'scripts\install.ps1'), $text, (New-Object System.Text.UTF8Encoding($true)))
    Copy-Item -LiteralPath $addonSource -Destination (Join-Path $Repo 'BisChecklist') -Recurse
}

function New-Sandbox {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ('bis-install-test-' + [guid]::NewGuid().ToString('N'))
    $repo = Join-Path $root 'repo'
    $wow = Join-Path $root 'World of Warcraft\_forever_'
    [void](New-Item -ItemType Directory -Path $wow)
    Copy-Checkout $repo $wow
    # Stand-ins for things the installer must never touch.
    [void](New-Item -ItemType Directory -Path (Join-Path $wow 'WTF'))
    Set-Content -LiteralPath (Join-Path $wow 'WTF\Config.wtf') -Value 'SET test "1"'
    Set-Content -LiteralPath (Join-Path $wow 'WowClassic.exe') -Value 'not a game'
    return New-Object PSObject -Property @{
        Root = $root
        Repo = $repo
        Script = (Join-Path $repo 'scripts\install.ps1')
        Source = (Join-Path $repo 'BisChecklist')
        Wow = $wow
        Target = (Join-Path $wow 'Interface\AddOns\BisChecklist')
    }
}

function Test-ReparsePoint([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $item) { return $false }
    return (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
}

# Every entry under a folder, without following junctions. Yields "rel\" for folders, "rel -> link" for links
# and "rel <hash>" for files.
function Get-Entries([string]$Root) {
    $out = New-Object System.Collections.Generic.List[string]
    if (-not [System.IO.Directory]::Exists($Root)) { return $out }
    $pending = New-Object System.Collections.Generic.Stack[string]
    $pending.Push($Root)
    while ($pending.Count -gt 0) {
        $dir = $pending.Pop()
        foreach ($entry in [System.IO.Directory]::GetFileSystemEntries($dir)) {
            $rel = $entry.Substring($Root.Length + 1)
            if (Test-ReparsePoint $entry) {
                $out.Add("$rel -> link")
            } elseif ([System.IO.Directory]::Exists($entry)) {
                $out.Add("$rel\")
                $pending.Push($entry)
            } else {
                $bytes = [System.IO.File]::ReadAllBytes($entry)
                $sha = [System.Security.Cryptography.SHA256]::Create()
                $out.Add("$rel $([System.BitConverter]::ToString($sha.ComputeHash($bytes)))")
                $sha.Dispose()
            }
        }
    }
    return $out
}

function Get-Snapshot([string]$Root) {
    return ((Get-Entries $Root | Sort-Object) -join "`n")
}

# _forever_ outside the add-on folder. Interface\ and Interface\AddOns\ are left out because the installer may
# create them on a fresh client.
function Get-OutsideSnapshot($Box) {
    # Links there are set up by the tests themselves.
    $skip = @('Interface\', 'Interface\AddOns\', 'Interface -> link', 'Interface\AddOns -> link')
    $prefix = 'Interface\AddOns\BisChecklist'
    $lines = Get-Entries $Box.Wow | Where-Object {
        $skip -notcontains $_ -and -not ($_.StartsWith("$prefix\") -or $_.StartsWith("$prefix "))
    }
    return (($lines | Sort-Object) -join "`n")
}

function Remove-Links([string]$Root) {
    if (-not [System.IO.Directory]::Exists($Root)) { return }
    foreach ($entry in [System.IO.Directory]::GetFileSystemEntries($Root)) {
        if (Test-ReparsePoint $entry) {
            # Unlinks the junction itself, never what it points at.
            [System.IO.Directory]::Delete($entry, $false)
        } elseif ([System.IO.Directory]::Exists($entry)) {
            Remove-Links $entry
        }
    }
}

function Remove-Sandbox($Box) {
    Remove-Links $Box.Root
    Get-ChildItem -LiteralPath $Box.Root -Recurse -Force -ErrorAction SilentlyContinue |
        ForEach-Object { $_.Attributes = 'Normal' }
    Remove-Item -LiteralPath $Box.Root -Recurse -Force -ErrorAction SilentlyContinue
}

function New-Junction([string]$Link, [string]$To) {
    [void](New-Item -ItemType Junction -Path $Link -Value $To)
    Assert-True (Test-ReparsePoint $Link) "junction was not created at $Link"
}

# --- Running the script ---------------------------------------------------------------------------------

function Invoke-Install($Box, [string[]]$Arguments, [string[]]$InputText = $null, [string]$ScriptPath = $null) {
    if (-not $ScriptPath) { $ScriptPath = $Box.Script }
    Assert-Sandboxed $Box $ScriptPath $Arguments
    $all = @($Arguments)
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        if ($InputText) {
            $lines = $InputText | & powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File $ScriptPath @all 2>&1 |
                ForEach-Object { [string]$_ }
        } else {
            $lines = & powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File $ScriptPath @all 2>&1 |
                ForEach-Object { [string]$_ }
        }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $old
    }
    return New-Object PSObject -Property @{ Code = $code; Output = (@($lines) -join "`n") }
}

# Every run must stay inside the sandbox, so the suite is safe on a machine with the game installed: the script
# must have its default folder patched, and any -WowDir or WOW_FOREVER_DIR must point under the sandbox (or at a
# drive or path the script refuses as text before touching the disk). A value with a double quote or a NUL is
# always refused, wherever it points.
function Assert-Sandboxed($Box, [string]$ScriptPath, [string[]]$Arguments) {
    # The script's default game folder must have been patched to a path under the sandbox. Copy-Checkout writes
    # it as a PowerShell literal, with any apostrophe doubled, so read it back the same way.
    $text = [System.IO.File]::ReadAllText($ScriptPath)
    $m = [regex]::Match($text, '(?m)^\$DefaultWowDir = ''((?:[^'']|'''')*)''\s*$')
    if (-not $m.Success) { throw "refusing to run ${ScriptPath}: no `$DefaultWowDir line found" }
    $default = $m.Groups[1].Value -replace "''", "'"
    if (-not (Test-UnderSandbox $Box $default)) {
        throw "refusing to run ${ScriptPath}: its default game folder $default is not in the sandbox"
    }
    # Only the arguments the suite uses: -WowDir <value>, -WhatIf and -Confirm. Anything else (an abbreviation
    # such as -Wow, or a positional path) could name a folder this guard never sees.
    $values = @()
    $args2 = @($Arguments)
    for ($i = 0; $i -lt $args2.Count; $i++) {
        $a = $args2[$i]
        if ($a -ceq '-WowDir') {
            if ($i + 1 -ge $args2.Count) { throw 'refusing to run: -WowDir without a value' }
            $values += $args2[$i + 1]
            $i++
        } elseif (@('-WhatIf', '-Confirm') -cnotcontains $a) {
            throw "refusing to run with an argument the sandbox guard does not know: $a"
        }
    }
    if ($env:WOW_FOREVER_DIR) { $values += $env:WOW_FOREVER_DIR }
    foreach ($v in $values) {
        # A double quote or a NUL is not skipped as "refused as text": on a command line a quote can end the value
        # early and turn the rest into other arguments, and Windows cuts the whole command line at a NUL, dropping
        # -WowDir's value and everything after it (such as -WhatIf). Either way the guard cannot tell what the
        # script would see, so refuse it.
        if ($v -match '[\x00"]') {
            throw "refusing to run with a game folder containing a double quote or a NUL: $($v -replace '\x00', '<NUL>')"
        }
        # Values that are not a full local path ending in _forever_ are refused as text, before the disk.
        # So are paths with a wildcard. A '..' is not refused here: Test-UnderSandbox resolves it.
        $refusedAsText = ($v -notmatch '^[A-Za-z]:[\\/]') -or ($v -notmatch '_forever_[\\/]*$') -or ($v -match '[*?<>|]')
        if (-not $refusedAsText -and -not (Test-UnderSandbox $Box $v)) {
            throw "refusing to run with game folder $v outside the sandbox"
        }
    }
}

# Under the sandbox folder, or on a drive letter Find-FreeDrive handed out in this run (a missing drive, or a
# subst drive mapped into the sandbox).
function Test-UnderSandbox($Box, [string]$Path) {
    # Resolved first: a prefix test alone would let <sandbox>\..\elsewhere through.
    try {
        $Path = [System.IO.Path]::GetFullPath($Path)
    } catch {
        return $false
    }
    if ($Path.StartsWith($Box.Root + '\', [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    foreach ($d in $script:freeDrives) {
        if ($Path.StartsWith("${d}:\", [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

# Starts the script with -Confirm and a stdin the test writes to, so a test can change the disk while the script
# waits at a prompt. Returns the process; finish with Complete-Install.
function Start-Install($Box, [string[]]$Arguments) {
    Assert-Sandboxed $Box $Box.Script $Arguments
    $psi = New-Object System.Diagnostics.ProcessStartInfo 'powershell.exe'
    $quoted = @($Arguments | ForEach-Object { '"' + $_ + '"' }) -join ' '
    $psi.Arguments = "-NoProfile -ExecutionPolicy RemoteSigned -File `"$($Box.Script)`" -Confirm $quoted"
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEndAsync()
    $err = $p.StandardError.ReadToEndAsync()
    return New-Object PSObject -Property @{ Process = $p; Out = $out; Err = $err }
}

function Complete-Install($Run) {
    $Run.Process.StandardInput.Close()
    if (-not $Run.Process.WaitForExit(60000)) {
        $Run.Process.Kill()
        throw 'install.ps1 did not finish'
    }
    return New-Object PSObject -Property @{
        Code = $Run.Process.ExitCode
        Output = ($Run.Out.Result + "`n" + $Run.Err.Result)
    }
}

function Wait-Until([scriptblock]$Condition, [string]$What) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while (-not (& $Condition)) {
        if ($sw.Elapsed.TotalSeconds -gt 60) { throw "timed out waiting for $What" }
        Start-Sleep -Milliseconds 100
    }
}

$script:freeDrives = @()
function Find-FreeDrive([switch]$Last) {
    $free = @([char[]]'QRSTUVWXYZ' | Where-Object { -not (Test-Path "${_}:\") })
    if ($free.Count -eq 0) { return $null }
    $pick = $free[0]
    if ($Last) { $pick = $free[-1] }
    # Remembered, so the sandbox guard allows game folders on this drive letter and no other.
    $script:freeDrives += [string]$pick
    return $pick
}

function Add-DenyRule([string]$Path, [string]$Rights, [string]$Inherit = 'ContainerInherit, ObjectInherit') {
    $me = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    $acl = Get-Acl -LiteralPath $Path
    $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($me, $Rights, $Inherit, 'None', 'Deny')
    $acl.AddAccessRule($rule)
    Set-Acl -LiteralPath $Path -AclObject $acl
    return $rule
}

function Remove-DenyRule([string]$Path, $Rule) {
    $acl = Get-Acl -LiteralPath $Path
    [void]$acl.RemoveAccessRule($Rule)
    Set-Acl -LiteralPath $Path -AclObject $acl
}

# --- Assertions -----------------------------------------------------------------------------------------

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "Assertion failed: $Message" }
}

function Assert-Code($Result, [int]$Expected) {
    Assert-True ($Result.Code -eq $Expected) "exit code $($Result.Code), expected $Expected. Output:`n$($Result.Output)"
    # Every failure must be a clear message, never a raw PowerShell error record.
    Assert-True ($Result.Output -notmatch 'CategoryInfo|FullyQualifiedErrorId|At line:') "raw error in output:`n$($Result.Output)"
}

function Assert-Output($Result, [string]$Pattern) {
    Assert-True ($Result.Output -match $Pattern) "output does not match '$Pattern'. Output:`n$($Result.Output)"
}

function Assert-NoOutput($Result, [string]$Pattern) {
    Assert-True ($Result.Output -notmatch $Pattern) "output matches '$Pattern'. Output:`n$($Result.Output)"
}

function Assert-Mirrored($Box) {
    Assert-True ((Get-Snapshot $Box.Target) -eq (Get-Snapshot $Box.Source)) 'target does not mirror source'
}

function Assert-NotInstalled($Box) {
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $Box.Wow 'Interface'))) 'Interface was created'
}

# Runs a case in a fresh sandbox and checks that nothing in _forever_ outside the add-on folder changed.
function Test-Case([string]$Name, [scriptblock]$Body) {
    if ($Only -and $Name -notlike $Only) { return }
    $box = New-Sandbox
    try {
        $outside = Get-OutsideSnapshot $box
        $result = & $Body $box
        if ($result -eq 'skip') {
            Write-Output "SKIP  $Name"
            $script:skips++
            return
        }
        Assert-True ((Get-OutsideSnapshot $box) -eq $outside) '_forever_ changed outside Interface\AddOns\BisChecklist'
        Write-Output "PASS  $Name"
        $script:passes++
    } catch {
        Write-Output "FAIL  $Name"
        Write-Output ("      " + ($_.Exception.Message -replace "`n", "`n      "))
        $script:failures++
    } finally {
        Remove-Sandbox $box
    }
}

# Keep the caller's own settings out of the tests and their child processes. GIT_DIR and friends override
# git -C, so from a git hook (or a shell that sets them) the tests' own git commands would land in that real
# repository.
$sandboxedVars = @('WOW_FOREVER_DIR') + $gitEnvVars

# Clears the variables for the run and returns their old values, for Restore-SandboxedEnv.
function Clear-SandboxedEnv {
    $saved = @{}
    foreach ($name in $sandboxedVars) {
        $saved[$name] = [System.Environment]::GetEnvironmentVariable($name)
        [System.Environment]::SetEnvironmentVariable($name, $null)
    }
    return $saved
}

function Restore-SandboxedEnv($Saved) {
    foreach ($name in $sandboxedVars) { [System.Environment]::SetEnvironmentVariable($name, $Saved[$name]) }
}

$savedEnv = Clear-SandboxedEnv

try {

# --- Installing -----------------------------------------------------------------------------------------

Test-Case 'fresh install copies the add-on' {
    param($box)
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Mirrored $box
    Assert-Output $r ([regex]::Escape("Source: $($box.Source)"))
    Assert-Output $r ([regex]::Escape("Target: $($box.Target)"))
    Assert-Output $r 'Commit: '
    Assert-Output $r 'created: .*\\Interface\\AddOns\\BisChecklist\\'
    Assert-Output $r 'copied \(added\): BisChecklist\.toc'
    Assert-Output $r 'Changed Lua files load on /reload; a new file or a TOC change needs a client restart\.'
    Assert-NoOutput $r 'WARNING'
}

Test-Case 'reinstall is idempotent' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    $before = Get-Snapshot $box.Target
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'Nothing changed'
    Assert-NoOutput $r 'copied \(|removed: |created: '
    Assert-True ((Get-Snapshot $box.Target) -eq $before) 'target changed on reinstall'
}

Test-Case 'changed file is updated' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    Add-Content -LiteralPath (Join-Path $box.Source 'Core.lua') -Value '-- changed'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'copied \(updated\): Core\.lua'
    Assert-Mirrored $box
}

Test-Case 'file and folder removed from source are removed from target' {
    param($box)
    Set-Content -LiteralPath (Join-Path $box.Source 'Old.lua') -Value '-- old'
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Source 'Media'))
    Set-Content -LiteralPath (Join-Path $box.Source 'Media\icon.txt') -Value 'icon'
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    Assert-True (Test-Path -LiteralPath (Join-Path $box.Target 'Media\icon.txt')) 'nested file not copied'
    Remove-Item -LiteralPath (Join-Path $box.Source 'Old.lua')
    Remove-Item -LiteralPath (Join-Path $box.Source 'Media') -Recurse
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'removed: Old\.lua'
    Assert-Output $r 'removed: Media\\'
    Assert-Mirrored $box
}

Test-Case 'removing only an empty folder is reported as a change' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Target 'Empty'))
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'removed: Empty\\'
    Assert-NoOutput $r 'Nothing changed'
    Assert-Mirrored $box
}

Test-Case 'stale files named Keys and Count are removed' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    Set-Content -LiteralPath (Join-Path $box.Target 'Keys') -Value 'x'
    Set-Content -LiteralPath (Join-Path $box.Target 'Count') -Value 'x'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Mirrored $box
}

Test-Case 'read-only files and a read-only stale folder are handled' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    $core = Join-Path $box.Target 'Core.lua'
    $stale = Join-Path $box.Target 'Stale.lua'
    $staleDir = Join-Path $box.Target 'StaleDir'
    Set-Content -LiteralPath $stale -Value '-- stale'
    [void](New-Item -ItemType Directory -Path $staleDir)
    Set-Content -LiteralPath (Join-Path $staleDir 'x.lua') -Value '-- x'
    Set-ItemProperty -LiteralPath (Join-Path $staleDir 'x.lua') -Name IsReadOnly -Value $true
    (Get-Item -LiteralPath $staleDir).Attributes = 'Directory, ReadOnly'
    Set-ItemProperty -LiteralPath $core -Name IsReadOnly -Value $true
    Set-ItemProperty -LiteralPath $stale -Name IsReadOnly -Value $true
    Add-Content -LiteralPath (Join-Path $box.Source 'Core.lua') -Value '-- changed'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'copied \(updated\): Core\.lua'
    Assert-Output $r 'removed: StaleDir\\'
    Assert-Mirrored $box
}

Test-Case 'a folder where the source has a file, and the reverse, are replaced' {
    param($box)
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Source 'Media'))
    Set-Content -LiteralPath (Join-Path $box.Source 'Media\icon.txt') -Value 'icon'
    [void](New-Item -ItemType Directory -Path $box.Target -Force)
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Target 'Core.lua'))
    Set-Content -LiteralPath (Join-Path $box.Target 'Core.lua\inner.lua') -Value '-- inner'
    Set-Content -LiteralPath (Join-Path $box.Target 'Media') -Value 'a file, not a folder'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'copied \(replaced\): Core\.lua'
    Assert-Mirrored $box
}

Test-Case 'a hard link in the target is replaced, not written through' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    $outside = Join-Path $box.Root 'outside.lua'
    Set-Content -LiteralPath $outside -Value '-- outside'
    $core = Join-Path $box.Target 'Core.lua'
    Remove-Item -LiteralPath $core
    [void](New-Item -ItemType HardLink -Path $core -Value $outside)
    # Attributes are shared through the link: Hidden and Archive must survive.
    (Get-Item -LiteralPath $outside -Force).Attributes = 'Hidden, Archive'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'copied \(updated\): Core\.lua'
    Assert-True ((Get-Content -LiteralPath $outside) -eq '-- outside') 'file outside the target was overwritten'
    $attrs = (Get-Item -LiteralPath $outside -Force).Attributes
    Assert-True ($attrs -eq ([System.IO.FileAttributes]'Hidden, Archive')) "attributes of the outside file changed to $attrs"
    Assert-Mirrored $box
}

Test-Case 'a failed copy leaves the installed file in place' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    $core = Join-Path $box.Target 'Core.lua'
    $installed = Get-Content -LiteralPath $core -Raw
    Add-Content -LiteralPath (Join-Path $box.Source 'Core.lua') -Value '-- changed'
    # Deny creating files in the add-on folder only: the old file could still be deleted.
    $rule = Add-DenyRule $box.Target 'CreateFiles' 'None'
    try {
        $r = Invoke-Install $box @('-WowDir', $box.Wow)
        $r2 = Invoke-Install $box @('-WowDir', $box.Wow)
    } finally {
        Remove-DenyRule $box.Target $rule
    }
    Assert-Code $r 2
    Assert-Code $r2 2
    Assert-True ((Get-Content -LiteralPath $core -Raw) -eq $installed) 'Core.lua was lost or changed'
    Assert-True (@(Get-ChildItem -LiteralPath $box.Target -Force -Filter '*.tmp').Count -eq 0) 'a temporary file was left'
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    Assert-Mirrored $box
}

Test-Case 'a locked target with a read-only source leaves no temp file and reports the real error' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    $src = Join-Path $box.Source 'Core.lua'
    Add-Content -LiteralPath $src -Value '-- changed'
    Set-ItemProperty -LiteralPath $src -Name IsReadOnly -Value $true
    # Readable (for hashing) but not deletable.
    $lock = [System.IO.File]::Open((Join-Path $box.Target 'Core.lua'), 'Open', 'Read', 'Read')
    try {
        $r = Invoke-Install $box @('-WowDir', $box.Wow)
    } finally {
        $lock.Dispose()
    }
    Assert-Code $r 2
    Assert-NoOutput $r 'Permission denied|icacls'
    Assert-Output $r 'being used by another process'
    Assert-True (@(Get-ChildItem -LiteralPath $box.Target -Force -Filter '*.tmp').Count -eq 0) 'a temporary file was left'
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    Assert-Mirrored $box
}

Test-Case 'a rename that fails after the delete keeps the new copy, and the next run recovers' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    $core = Join-Path $box.Target 'Core.lua'
    Add-Content -LiteralPath (Join-Path $box.Source 'Core.lua') -Value '-- changed'
    # A copy of the script whose final rename throws, after the copy and the delete have worked.
    $broken = Join-Path $box.Root 'repo-broken-move'
    Copy-Checkout $broken $box.Wow -BreakMove
    Copy-Item -LiteralPath (Join-Path $box.Source 'Core.lua') -Destination (Join-Path $broken 'BisChecklist\Core.lua') -Force
    $r = Invoke-Install $box @('-WowDir', $box.Wow) -ScriptPath (Join-Path $broken 'scripts\install.ps1')
    Assert-Code $r 2
    Assert-Output $r 'simulated rename failure'
    Assert-Output $r 'partly updated'
    Assert-True (-not (Test-Path -LiteralPath $core)) 'expected the rename to fail after the delete'
    # With the old file gone, the new copy is all that is left, so it must be kept.
    $temps = @(Get-ChildItem -LiteralPath $box.Target -Force -Filter '*.tmp')
    Assert-True ($temps.Count -eq 1) 'the new copy should be kept under its temporary name'
    $kept = [System.IO.File]::ReadAllText($temps[0].FullName)
    Assert-True ($kept -eq [System.IO.File]::ReadAllText((Join-Path $box.Source 'Core.lua'))) 'the kept copy is not the new file'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'copied \(added\): Core\.lua'
    Assert-Output $r ('removed: ' + [regex]::Escape($temps[0].Name))
    Assert-Mirrored $box
}

Test-Case 'refuses when Interface or AddOns is a file' {
    param($box)
    Set-Content -LiteralPath (Join-Path $box.Wow 'Interface') -Value 'a file'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'Interface exists but is a file'
    Remove-Item -LiteralPath (Join-Path $box.Wow 'Interface')
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Wow 'Interface'))
    Set-Content -LiteralPath (Join-Path $box.Wow 'Interface\AddOns') -Value 'a file'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'AddOns exists but is a file'
    Assert-True ((Get-Content -LiteralPath (Join-Path $box.Wow 'Interface\AddOns')) -eq 'a file') 'AddOns file changed'
    Remove-Item -LiteralPath (Join-Path $box.Wow 'Interface\AddOns')
}

Test-Case 'installs into a long game path' {
    param($box)
    # About 195 characters for _forever_, as on a deeply nested library folder.
    $base = Join-Path $box.Root 'Long'
    $pad = 195 - $base.Length - '\\_forever_'.Length
    Assert-True ($pad -gt 10) 'sandbox path is already too long for this case'
    $wow = Join-Path (Join-Path $base ('L' * $pad)) '_forever_'
    Assert-True ($wow.Length -eq 195) "game path is $($wow.Length) characters"
    [void](New-Item -ItemType Directory -Path $wow)
    $r = Invoke-Install $box @('-WowDir', $wow)
    Assert-Code $r 0
    Add-Content -LiteralPath (Join-Path $box.Source 'WowApi.lua') -Value '-- changed'
    $r = Invoke-Install $box @('-WowDir', $wow)
    Assert-Code $r 0
    Assert-Output $r 'copied \(updated\): WowApi\.lua'
    $target = Join-Path $wow 'Interface\AddOns\BisChecklist'
    Assert-True ((Get-Snapshot $target) -eq (Get-Snapshot $box.Source)) 'target does not mirror source'
}

Test-Case 'attribute bits the enum does not name are handled' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    $core = Join-Path $box.Target 'Core.lua'
    $stale = Join-Path $box.Target 'Stale.lua'
    Set-Content -LiteralPath $stale -Value '-- stale'
    Add-Content -LiteralPath (Join-Path $box.Source 'Core.lua') -Value '-- changed'
    # Read-only, archive and OneDrive's pinned bit (0x80000), which [System.IO.FileAttributes] has no name for.
    foreach ($p in @($core, $stale)) {
        [System.IO.File]::SetAttributes($p, [System.Enum]::ToObject([System.IO.FileAttributes], 0x80021))
    }
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'removed: Stale\.lua'
    Assert-Output $r 'copied \(updated\): Core\.lua'
    Assert-Mirrored $box
}

Test-Case 'links are checked again right before each write' {
    param($box)
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Source 'Media'))
    Set-Content -LiteralPath (Join-Path $box.Source 'Media\icon.txt') -Value 'icon'
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    Set-Content -LiteralPath (Join-Path $box.Target 'Stale1.lua') -Value '-- 1'
    Set-Content -LiteralPath (Join-Path $box.Target 'Stale2.lua') -Value '-- 2'
    Set-Content -LiteralPath (Join-Path $box.Source 'Media\icon.txt') -Value 'icon v2'
    $elsewhere = Join-Path $box.Root 'elsewhere'
    [void](New-Item -ItemType Directory -Path $elsewhere)
    Set-Content -LiteralPath (Join-Path $elsewhere 'icon.txt') -Value 'keep me'
    # Planned: remove Stale1, remove Stale2, copy Media\icon.txt. While the script waits at the second prompt,
    # Media becomes a junction; the copy after it must be refused.
    $run = Start-Install $box @('-WowDir', $box.Wow)
    $run.Process.StandardInput.WriteLine('Y')
    Wait-Until { -not (Test-Path -LiteralPath (Join-Path $box.Target 'Stale1.lua')) } 'the first removal'
    Move-Item -LiteralPath (Join-Path $box.Target 'Media') -Destination (Join-Path $box.Root 'MediaMoved')
    New-Junction (Join-Path $box.Target 'Media') $elsewhere
    $run.Process.StandardInput.WriteLine('Y')
    $run.Process.StandardInput.WriteLine('Y')
    $r = Complete-Install $run
    Assert-Code $r 1
    Assert-Output $r 'junction or symbolic link'
    Assert-Output $r 'partly updated'
    Assert-True ((Get-Snapshot $elsewhere) -match '^icon\.txt [0-9A-F-]+$') 'something was written behind the junction'
    Assert-True ((Get-Content -LiteralPath (Join-Path $elsewhere 'icon.txt')) -eq 'keep me') 'file behind the junction changed'
}

Test-Case 'a source folder swapped for a junction during a prompt is not copied from' {
    param($box)
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Source 'Media'))
    Set-Content -LiteralPath (Join-Path $box.Source 'Media\icon.txt') -Value 'icon'
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    Set-Content -LiteralPath (Join-Path $box.Target 'Stale1.lua') -Value '-- 1'
    Set-Content -LiteralPath (Join-Path $box.Source 'Media\icon.txt') -Value 'icon v2'
    $elsewhere = Join-Path $box.Root 'elsewhere'
    [void](New-Item -ItemType Directory -Path $elsewhere)
    Set-Content -LiteralPath (Join-Path $elsewhere 'icon.txt') -Value 'secret'
    # Prompts: remove Stale1.lua, then copy Media\icon.txt. While the script waits at the copy prompt, the
    # source's Media folder becomes a junction to a folder outside the checkout.
    $run = Start-Install $box @('-WowDir', $box.Wow)
    $run.Process.StandardInput.WriteLine('Y')
    Wait-Until { -not (Test-Path -LiteralPath (Join-Path $box.Target 'Stale1.lua')) } 'the first removal'
    Start-Sleep -Milliseconds 500
    Move-Item -LiteralPath (Join-Path $box.Source 'Media') -Destination (Join-Path $box.Root 'MediaSourceMoved')
    New-Junction (Join-Path $box.Source 'Media') $elsewhere
    $run.Process.StandardInput.WriteLine('Y')
    $run.Process.StandardInput.WriteLine('Y')
    $r = Complete-Install $run
    Assert-Code $r 1
    Assert-Output $r 'The source path goes through a junction'
    Assert-Output $r 'partly updated'
    Assert-True ((Get-Content -LiteralPath (Join-Path $box.Target 'Media\icon.txt')) -eq 'icon') 'copied from behind the junction'
}

Test-Case 'a refusal before any change does not say partly updated' {
    param($box)
    $elsewhere = Join-Path $box.Root 'elsewhere'
    [void](New-Item -ItemType Directory -Path $elsewhere)
    # A link on the target path, found while checking the paths.
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Wow 'Interface'))
    New-Junction (Join-Path $box.Wow 'Interface\AddOns') $elsewhere
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'junction or symbolic link'
    Assert-NoOutput $r 'partly updated'
    [System.IO.Directory]::Delete((Join-Path $box.Wow 'Interface\AddOns'), $false)
    # A link inside the installed add-on, found while planning.
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    New-Junction (Join-Path $box.Target 'Nested') $elsewhere
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'junction or symbolic link'
    Assert-NoOutput $r 'partly updated'
}

Test-Case 'a folder swapped for a junction during its own prompt is not deleted through' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    Set-Content -LiteralPath (Join-Path $box.Target 'Stale1.lua') -Value '-- 1'
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Target 'Sub'))
    Set-Content -LiteralPath (Join-Path $box.Target 'Sub\x.lua') -Value '-- x'
    $elsewhere = Join-Path $box.Root 'elsewhere'
    [void](New-Item -ItemType Directory -Path $elsewhere)
    Set-Content -LiteralPath (Join-Path $elsewhere 'x.lua') -Value 'keep me'
    # Planned: remove Stale1.lua, then Sub\x.lua. Once Stale1.lua is gone the script is waiting at the prompt for
    # Sub\x.lua, past any check made before that prompt; Sub becomes a junction, and the answer is Yes.
    $run = Start-Install $box @('-WowDir', $box.Wow)
    $run.Process.StandardInput.WriteLine('Y')
    Wait-Until { -not (Test-Path -LiteralPath (Join-Path $box.Target 'Stale1.lua')) } 'the first removal'
    Start-Sleep -Milliseconds 500
    Move-Item -LiteralPath (Join-Path $box.Target 'Sub') -Destination (Join-Path $box.Root 'SubMoved')
    New-Junction (Join-Path $box.Target 'Sub') $elsewhere
    $run.Process.StandardInput.WriteLine('Y')
    $run.Process.StandardInput.WriteLine('Y')
    $r = Complete-Install $run
    Assert-Code $r 1
    Assert-Output $r 'junction or symbolic link'
    Assert-Output $r 'partly updated'
    Assert-True (Test-Path -LiteralPath (Join-Path $elsewhere 'x.lua')) 'the file behind the junction was deleted'
}

# The three folder steps re-check for links inside their ShouldProcess block too. Each case waits at the prompt
# for that step, swaps a junction in, then answers Yes.
Test-Case 'a junction swapped in while creating Interface\AddOns is refused' {
    param($box)
    $elsewhere = Join-Path $box.Root 'elsewhere'
    [void](New-Item -ItemType Directory -Path $elsewhere)
    # Fresh client: prompts are create Interface, create Interface\AddOns, create the add-on folder, ...
    $run = Start-Install $box @('-WowDir', $box.Wow)
    $run.Process.StandardInput.WriteLine('Y')
    Wait-Until { Test-Path -LiteralPath (Join-Path $box.Wow 'Interface') } 'Interface to be created'
    Start-Sleep -Milliseconds 500
    New-Junction (Join-Path $box.Wow 'Interface\AddOns') $elsewhere
    # Yes to AddOns, then No: a later check (on the add-on folder) must not be what catches it.
    $run.Process.StandardInput.WriteLine('Y')
    foreach ($i in 1..10) { $run.Process.StandardInput.WriteLine('N') }
    $r = Complete-Install $run
    Assert-Code $r 1
    Assert-Output $r 'junction or symbolic link'
    Assert-Output $r 'partly updated'
    Assert-True ((Get-Snapshot $elsewhere) -eq '') 'something was created behind the junction'
}

Test-Case 'a junction swapped in for a stale folder is not removed' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    Set-Content -LiteralPath (Join-Path $box.Target 'Stale1.lua') -Value '-- 1'
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Target 'Empty'))
    $elsewhere = Join-Path $box.Root 'elsewhere'
    [void](New-Item -ItemType Directory -Path $elsewhere)
    # Prompts: remove Stale1.lua, then remove the empty folder Empty.
    $run = Start-Install $box @('-WowDir', $box.Wow)
    $run.Process.StandardInput.WriteLine('Y')
    Wait-Until { -not (Test-Path -LiteralPath (Join-Path $box.Target 'Stale1.lua')) } 'the first removal'
    Start-Sleep -Milliseconds 500
    [System.IO.Directory]::Delete((Join-Path $box.Target 'Empty'), $false)
    New-Junction (Join-Path $box.Target 'Empty') $elsewhere
    foreach ($i in 1..10) { $run.Process.StandardInput.WriteLine('Y') }
    $r = Complete-Install $run
    Assert-Code $r 1
    Assert-Output $r 'junction or symbolic link'
    Assert-Output $r 'partly updated'
    Assert-True (Test-ReparsePoint (Join-Path $box.Target 'Empty')) 'the junction was removed'
}

Test-Case 'a junction swapped in for a folder about to be created is refused' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    Set-Content -LiteralPath (Join-Path $box.Target 'Stale1.lua') -Value '-- 1'
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Source 'Media'))
    Set-Content -LiteralPath (Join-Path $box.Source 'Media\icon.txt') -Value 'icon'
    $elsewhere = Join-Path $box.Root 'elsewhere'
    [void](New-Item -ItemType Directory -Path $elsewhere)
    # Prompts: remove Stale1.lua, then create Media, then copy Media\icon.txt.
    $run = Start-Install $box @('-WowDir', $box.Wow)
    $run.Process.StandardInput.WriteLine('Y')
    Wait-Until { -not (Test-Path -LiteralPath (Join-Path $box.Target 'Stale1.lua')) } 'the first removal'
    Start-Sleep -Milliseconds 500
    New-Junction (Join-Path $box.Target 'Media') $elsewhere
    # Yes to the folder only; the copy after it would be caught by its own check.
    $run.Process.StandardInput.WriteLine('Y')
    $run.Process.StandardInput.WriteLine('N')
    $r = Complete-Install $run
    Assert-Code $r 1
    Assert-Output $r 'junction or symbolic link'
    Assert-Output $r 'partly updated'
    Assert-NoOutput $r 'skipped: Media'
    Assert-True ((Get-Snapshot $elsewhere) -eq '') 'something was written behind the junction'
}

# --- WhatIf and Confirm ---------------------------------------------------------------------------------

Test-Case 'WhatIf changes nothing on a fresh folder' {
    param($box)
    $before = Get-Snapshot $box.Wow
    $r = Invoke-Install $box @('-WowDir', $box.Wow, '-WhatIf')
    Assert-Code $r 0
    Assert-Output $r 'would copy \(added\): BisChecklist\.toc'
    Assert-Output $r 'would create: '
    Assert-NotInstalled $box
    Assert-True ((Get-Snapshot $box.Wow) -eq $before) '_forever_ changed'
}

Test-Case 'WhatIf changes nothing on an installed folder' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    Set-Content -LiteralPath (Join-Path $box.Target 'Stale.lua') -Value '-- stale'
    Add-Content -LiteralPath (Join-Path $box.Source 'Core.lua') -Value '-- changed'
    $before = Get-Snapshot $box.Wow
    $r = Invoke-Install $box @('-WowDir', $box.Wow, '-WhatIf')
    Assert-Code $r 0
    Assert-Output $r 'would remove: Stale\.lua'
    Assert-Output $r 'would copy \(updated\): Core\.lua'
    Assert-True ((Get-Snapshot $box.Wow) -eq $before) '_forever_ changed'
}

Test-Case 'Confirm: keeping a file keeps its folder, and the run still succeeds' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Target 'Stale'))
    Set-Content -LiteralPath (Join-Path $box.Target 'Stale\x.lua') -Value '-- x'
    # No to removing Stale\x.lua; the folder removal must then be skipped, not attempted.
    $r = Invoke-Install $box @('-WowDir', $box.Wow, '-Confirm') -InputText @('N', 'Y', 'Y', 'Y')
    Assert-Code $r 0
    Assert-Output $r 'skipped: Stale\\ \(not empty'
    Assert-True (Test-Path -LiteralPath (Join-Path $box.Target 'Stale\x.lua')) 'the kept file was removed'
}

Test-Case 'Confirm: a folder not created skips the copies into it' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Source 'Media'))
    Set-Content -LiteralPath (Join-Path $box.Source 'Media\icon.txt') -Value 'icon'
    # No to creating Media; then yes to anything else.
    $r = Invoke-Install $box @('-WowDir', $box.Wow, '-Confirm') -InputText @('N', 'Y', 'Y', 'Y')
    Assert-Code $r 0
    Assert-Output $r 'skipped: Media\\icon\.txt \(its folder was not created\)'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $box.Target 'Media'))) 'Media was created'
}

Test-Case 'Confirm: a kept file or folder in the way of the other type is skipped' {
    param($box)
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Source 'Media'))
    Set-Content -LiteralPath (Join-Path $box.Source 'Media\icon.txt') -Value 'icon'
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Target 'Core.lua') -Force)
    Set-Content -LiteralPath (Join-Path $box.Target 'Core.lua\inner.lua') -Value '-- inner'
    Set-Content -LiteralPath (Join-Path $box.Target 'Media') -Value 'a file, not a folder'
    # No to every prompt: the two removals are declined, so nothing may be built on top of them.
    $r = Invoke-Install $box @('-WowDir', $box.Wow, '-Confirm') -InputText @('N', 'N', 'N', 'N', 'N', 'N', 'N', 'N', 'N', 'N')
    Assert-Code $r 0
    Assert-Output $r 'skipped: Media\\ \(a file that was kept is in the way\)'
    Assert-Output $r 'skipped: Core\.lua \(a folder that was kept is in the way\)'
    Assert-True ((Get-Content -LiteralPath (Join-Path $box.Target 'Media')) -eq 'a file, not a folder') 'Media file changed'
}

Test-Case 'Confirm answered No to All changes and reports nothing' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    Set-Content -LiteralPath (Join-Path $box.Target 'Stale.lua') -Value '-- stale'
    Add-Content -LiteralPath (Join-Path $box.Source 'Core.lua') -Value '-- changed'
    $before = Get-Snapshot $box.Wow
    $r = Invoke-Install $box @('-WowDir', $box.Wow, '-Confirm') -InputText @('L')
    Assert-Code $r 0
    Assert-NoOutput $r 'copied \(|removed: '
    Assert-Output $r 'Nothing changed'
    Assert-True ((Get-Snapshot $box.Wow) -eq $before) '_forever_ changed'
}

# --- Finding the game folder ----------------------------------------------------------------------------

Test-Case 'the default folder is used when nothing is set' {
    param($box)
    $r = Invoke-Install $box @()
    Assert-Code $r 0
    Assert-Output $r 'Game folder from: default'
    Assert-Mirrored $box
}

Test-Case 'WOW_FOREVER_DIR is used when -WowDir is not given' {
    param($box)
    # Point the default elsewhere, so only the variable can make this pass.
    Copy-Checkout (Join-Path $box.Root 'repo2') (Join-Path $box.Root 'nowhere\_forever_')
    $env:WOW_FOREVER_DIR = $box.Wow
    try {
        $r = Invoke-Install $box @() -ScriptPath (Join-Path $box.Root 'repo2\scripts\install.ps1')
    } finally {
        $env:WOW_FOREVER_DIR = $null
    }
    Assert-Code $r 0
    Assert-Output $r 'Game folder from: WOW_FOREVER_DIR'
    Assert-True ((Get-Snapshot $box.Target) -eq (Get-Snapshot (Join-Path $box.Root 'repo2\BisChecklist'))) 'not installed'
}

Test-Case '-WowDir wins over WOW_FOREVER_DIR' {
    param($box)
    $env:WOW_FOREVER_DIR = Join-Path $box.Root 'nowhere\_forever_'
    try {
        $r = Invoke-Install $box @('-WowDir', $box.Wow)
    } finally {
        $env:WOW_FOREVER_DIR = $null
    }
    Assert-Code $r 0
    Assert-Output $r 'Game folder from: -WowDir'
}

Test-Case 'refuses a missing _forever_ folder and creates nothing' {
    param($box)
    $missing = Join-Path $box.Root 'Other\_forever_'
    $r = Invoke-Install $box @('-WowDir', $missing)
    Assert-Code $r 1
    Assert-Output $r 'does not exist'
    Assert-Output $r 'WOW_FOREVER_DIR'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $box.Root 'Other'))) 'missing folder was created'
}

Test-Case 'refuses the World of Warcraft folder instead of _forever_' {
    param($box)
    $r = Invoke-Install $box @('-WowDir', (Split-Path -Parent $box.Wow))
    Assert-Code $r 1
    Assert-Output $r 'must be the _forever_ folder'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $box.Wow) 'Interface'))) 'Interface was created'
}

Test-Case 'refuses another client folder and leaves its add-on alone' {
    param($box)
    $era = Join-Path (Split-Path -Parent $box.Wow) '_classic_era_'
    $mine = Join-Path $era 'Interface\AddOns\BisChecklist\sub\mine.lua'
    [void](New-Item -ItemType Directory -Path (Split-Path -Parent $mine))
    Set-Content -LiteralPath $mine -Value '-- mine'
    $r = Invoke-Install $box @('-WowDir', $era)
    Assert-Code $r 1
    Assert-Output $r 'must be the _forever_ folder'
    Assert-True (Test-Path -LiteralPath $mine) 'file in the other client was deleted'
}

Test-Case 'refuses relative, drive-relative, UNC and provider paths' {
    param($box)
    $drive = $box.Root.Substring(0, 2)
    $old = [System.Environment]::CurrentDirectory
    [System.Environment]::CurrentDirectory = $box.Repo
    try {
        foreach ($p in @('.', '_forever_', '.\_forever_', "$drive..\_forever_", "$drive" + '_forever_',
                         '\\localhost\c$\_forever_', 'HKCU:\_forever_', '\\?\C:\_forever_')) {
            $r = Invoke-Install $box @('-WowDir', $p)
            Assert-Code $r 1
            Assert-Output $r 'must be a full path'
        }
    } finally {
        [System.Environment]::CurrentDirectory = $old
    }
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $box.Repo 'Interface'))) 'Interface was created in the checkout'
    Assert-NotInstalled $box
}

Test-Case 'refuses a .. segment, trailing dots and wildcards' {
    param($box)
    foreach ($p in @((Join-Path $box.Wow '..\_forever_'), (Join-Path $box.Wow '.. \_forever_'),
                     ($box.Wow + '.'), (Join-Path $box.Root '*\_forever_'))) {
        $r = Invoke-Install $box @('-WowDir', $p)
        Assert-Code $r 1
        Assert-Output $r "segment|dot or space|not allowed"
    }
    Assert-NotInstalled $box
}

Test-Case 'refuses a drive that does not exist' {
    param($box)
    $free = Find-FreeDrive
    if (-not $free) { return 'skip' }
    $r = Invoke-Install $box @('-WowDir', "${free}:\Games\_forever_")
    Assert-Code $r 1
    Assert-Output $r 'does not exist'
}

# --- Links and overlaps ---------------------------------------------------------------------------------

Test-Case 'refuses a junction at the target, and leaves what it points at alone' {
    param($box)
    $elsewhere = Join-Path $box.Root 'elsewhere'
    [void](New-Item -ItemType Directory -Path $elsewhere)
    Set-Content -LiteralPath (Join-Path $elsewhere 'precious.txt') -Value 'keep me'
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Wow 'Interface\AddOns'))
    New-Junction $box.Target $elsewhere
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'junction or symbolic link'
    Assert-True ((Get-Snapshot $elsewhere) -match 'precious\.txt') 'file behind the junction was deleted'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $elsewhere 'BisChecklist.toc'))) 'wrote through the junction'
}

Test-Case 'refuses a dangling junction at the target' {
    param($box)
    $gone = Join-Path $box.Root 'gone'
    [void](New-Item -ItemType Directory -Path $gone)
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Wow 'Interface\AddOns'))
    New-Junction $box.Target $gone
    Remove-Item -LiteralPath $gone
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'junction or symbolic link'
    Assert-True (-not (Test-Path -LiteralPath $gone)) 'created the folder behind a dangling junction'
}

Test-Case 'refuses a junction at Interface and at AddOns' {
    param($box)
    $elsewhere = Join-Path $box.Root 'elsewhere'
    [void](New-Item -ItemType Directory -Path (Join-Path $elsewhere 'AddOns'))
    New-Junction (Join-Path $box.Wow 'Interface') $elsewhere
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'junction or symbolic link'
    [System.IO.Directory]::Delete((Join-Path $box.Wow 'Interface'), $false)
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Wow 'Interface'))
    New-Junction (Join-Path $box.Wow 'Interface\AddOns') (Join-Path $elsewhere 'AddOns')
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'junction or symbolic link'
    Assert-True ((Get-Snapshot $elsewhere) -eq 'AddOns\') 'wrote through a junction'
}

Test-Case 'refuses a _forever_ that is a junction, or sits under one' {
    param($box)
    $elsewhere = Join-Path $box.Root 'elsewhere'
    [void](New-Item -ItemType Directory -Path (Join-Path $elsewhere 'Interface\AddOns\BisChecklist'))
    Set-Content -LiteralPath (Join-Path $elsewhere 'Interface\AddOns\BisChecklist\precious.txt') -Value 'keep me'
    $linked = Join-Path $box.Root 'Linked\_forever_'
    [void](New-Item -ItemType Directory -Path (Split-Path -Parent $linked))
    New-Junction $linked $elsewhere
    $r = Invoke-Install $box @('-WowDir', $linked)
    Assert-Code $r 1
    Assert-Output $r 'Pass the real path'
    # And a junction above _forever_: WowLink -> the real World of Warcraft folder.
    New-Junction (Join-Path $box.Root 'WowLink') (Split-Path -Parent $box.Wow)
    $r = Invoke-Install $box @('-WowDir', (Join-Path $box.Root 'WowLink\_forever_'))
    Assert-Code $r 1
    Assert-Output $r 'Pass the real path'
    Assert-True (Test-Path -LiteralPath (Join-Path $elsewhere 'Interface\AddOns\BisChecklist\precious.txt')) 'precious.txt was deleted'
    Assert-NotInstalled $box
}

Test-Case 'refuses a junction nested in the target' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    $elsewhere = Join-Path $box.Root 'elsewhere'
    [void](New-Item -ItemType Directory -Path $elsewhere)
    Set-Content -LiteralPath (Join-Path $elsewhere 'precious.txt') -Value 'keep me'
    New-Junction (Join-Path $box.Target 'Nested') $elsewhere
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'junction or symbolic link'
    Assert-True (Test-Path -LiteralPath (Join-Path $elsewhere 'precious.txt')) 'file behind the junction was deleted'
}

Test-Case 'refuses a junction in the source' {
    param($box)
    $elsewhere = Join-Path $box.Root 'elsewhere'
    [void](New-Item -ItemType Directory -Path $elsewhere)
    Set-Content -LiteralPath (Join-Path $elsewhere 'secret.txt') -Value 'secret'
    New-Junction (Join-Path $box.Source 'Libs') $elsewhere
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'Source contains a junction'
    Assert-NotInstalled $box
}

Test-Case 'refuses a target containing .git' {
    param($box)
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Target '.git'))
    Set-Content -LiteralPath (Join-Path $box.Target '.git\HEAD') -Value 'ref: refs/heads/main'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r '\.git'
    Assert-True (Test-Path -LiteralPath (Join-Path $box.Target '.git\HEAD')) '.git was deleted'
}

Test-Case 'refuses a checkout at the target reached through a subst drive' {
    param($box)
    $free = Find-FreeDrive -Last
    if (-not $free) { return 'skip' }
    $addons = Join-Path $box.Wow 'Interface\AddOns'
    Copy-Checkout $box.Target $box.Wow
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Target '.git'))
    & subst.exe "${free}:" $addons | Out-Null
    try {
        Assert-True (Test-Path "${free}:\BisChecklist\scripts\install.ps1") 'subst drive was not created'
        $r = Invoke-Install $box @('-WowDir', $box.Wow) -ScriptPath "${free}:\BisChecklist\scripts\install.ps1"
    } finally {
        & subst.exe "${free}:" /D | Out-Null
    }
    Assert-Code $r 1
    Assert-Output $r 'overlap'
    Assert-True (Test-Path -LiteralPath (Join-Path $box.Target '.git')) 'the checkout .git was deleted'
    Assert-True (Test-Path -LiteralPath (Join-Path $box.Target 'scripts\install.ps1')) 'the checkout was changed'
}

Test-Case 'refuses a _forever_ reached through a subst drive' {
    param($box)
    $free = Find-FreeDrive -Last
    if (-not $free) { return 'skip' }
    # Behind a subst drive, junctions in the real path cannot be seen; the real path must be passed.
    & subst.exe "${free}:" (Split-Path -Parent $box.Wow) | Out-Null
    try {
        Assert-True (Test-Path "${free}:\_forever_") 'subst drive was not created'
        $r = Invoke-Install $box @('-WowDir', "${free}:\_forever_")
    } finally {
        & subst.exe "${free}:" /D | Out-Null
    }
    Assert-Code $r 1
    Assert-Output $r 'resolves to'
    Assert-Output $r 'Pass the real path'
    Assert-NotInstalled $box
}

Test-Case 'a cmd trailing backslash before the quote gets a clear message' {
    param($box)
    Assert-Sandboxed $box $box.Script @("-WowDir", $box.Wow)
    # The raw command line cmd hands over for: -WowDir "C:\...\_forever_\" -WhatIf. Started directly, not
    # through cmd, so the sandbox path is never parsed by cmd.
    $psi = New-Object System.Diagnostics.ProcessStartInfo 'powershell.exe'
    $psi.Arguments = "-NoProfile -ExecutionPolicy RemoteSigned -File `"$($box.Script)`" -WowDir `"$($box.Wow)\`" -WhatIf"
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEndAsync()
    $err = $p.StandardError.ReadToEndAsync()
    $p.WaitForExit()
    $r = New-Object PSObject -Property @{ Code = $p.ExitCode; Output = ($out.Result + "`n" + $err.Result) }
    Assert-Code $r 1
    Assert-Output $r 'double quote'
    Assert-Output $r 'Remove the trailing backslash'
    Assert-NotInstalled $box
}

Test-Case 'refuses a target file name ending in a dot' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    $odd = '\\?\' + (Join-Path $box.Target 'Core.lua.')
    [System.IO.File]::WriteAllText($odd, '-- odd')
    try {
        $r = Invoke-Install $box @('-WowDir', $box.Wow)
        Assert-Code $r 1
        Assert-Output $r 'dot or space'
        Assert-True (Test-Path -LiteralPath (Join-Path $box.Target 'Core.lua')) 'Core.lua was deleted'
    } finally {
        [System.IO.File]::Delete($odd)
    }
}

Test-Case 'refuses a target that is a file, and keeps it' {
    param($box)
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Wow 'Interface\AddOns'))
    Set-Content -LiteralPath $box.Target -Value 'not a folder'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'is a file'
    Assert-True ((Get-Content -LiteralPath $box.Target) -eq 'not a folder') 'the file was changed'
}

# --- Source checks --------------------------------------------------------------------------------------

Test-Case 'refuses a missing TOC' {
    param($box)
    Remove-Item -LiteralPath (Join-Path $box.Source 'BisChecklist.toc')
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'no BisChecklist\.toc'
    Assert-NotInstalled $box
}

Test-Case 'refuses a source with only a TOC, and keeps the installed files' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    $installed = Get-Snapshot $box.Target
    Get-ChildItem -LiteralPath $box.Source | Where-Object { $_.Name -ne 'BisChecklist.toc' } | Remove-Item
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'missing from the source'
    Assert-True ((Get-Snapshot $box.Target) -eq $installed) 'installed files were changed'
}

Test-Case 'refuses an empty TOC' {
    param($box)
    Set-Content -LiteralPath (Join-Path $box.Source 'BisChecklist.toc') -Value ''
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'lists no files'
    Assert-NotInstalled $box
}

Test-Case 'interface mismatch warns but installs' {
    param($box)
    $toc = Join-Path $box.Source 'BisChecklist.toc'
    (Get-Content -LiteralPath $toc) -replace '^## Interface: .*$', '## Interface: 11507' | Set-Content -LiteralPath $toc
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'WARNING: BisChecklist\.toc does not list interface 16001'
}

Test-Case 'commit line marks local changes' {
    param($box)
    if (-not $gitAvailable) { return 'skip' }
    New-TestRepo $box.Repo
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'Commit: [0-9a-f]{7,}\r?(\n|$)'
    # An edit hidden from git status by skip-worktree is still reported.
    [void](Invoke-TestGit $box.Repo @('update-index', '--skip-worktree', 'BisChecklist/Data.lua') -Check)
    Add-Content -LiteralPath (Join-Path $box.Source 'Data.lua') -Value '-- hidden edit'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'Commit: [0-9a-f]{7,} \(maybe modified: 1 files .*skip-worktree'
    Set-Content -LiteralPath (Join-Path $box.Source 'Untracked.lua') -Value '-- new'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'Commit: [0-9a-f]{7,} \(modified'
}

Test-Case 'commit line works from a checkout path with non-ASCII characters' {
    param($box)
    if (-not $gitAvailable) { return 'skip' }
    # "Jos<e-acute>\repo", built from a code point so this file stays ASCII for PowerShell 5.1.
    $repo = Join-Path $box.Root ('Jos' + [char]0x00E9 + '\repo')
    Copy-Checkout $repo $box.Wow
    New-TestRepo $repo
    $r = Invoke-Install $box @('-WowDir', $box.Wow) -ScriptPath (Join-Path $repo 'scripts\install.ps1')
    Assert-Code $r 0
    Assert-Output $r 'Commit: [0-9a-f]{7,}\r?(\n|$)'
}

Test-Case 'commit line does not report a surrounding repository' {
    param($box)
    if (-not $gitAvailable) { return 'skip' }
    [void](Invoke-TestGit $box.Root @('init', '-q') -Check)
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'Commit: unknown \(this folder is not the top of a git checkout'
}

# Points every variable in $gitEnvVars at the repository in $Other, as a git hook might.
function Set-GitEnvTo([string]$Other) {
    $env:GIT_DIR = Join-Path $Other '.git'
    $env:GIT_WORK_TREE = $Other
    $env:GIT_INDEX_FILE = Join-Path $Other '.git\index'
    $env:GIT_OBJECT_DIRECTORY = Join-Path $Other '.git\objects'
    $env:GIT_COMMON_DIR = Join-Path $Other '.git'
    foreach ($name in $gitEnvVars) {
        if (-not [System.Environment]::GetEnvironmentVariable($name)) { throw "Set-GitEnvTo does not set $name" }
    }
}

# A throwaway repository for the git variables to point at, and a snapshot of everything a leak could change in it.
function New-OtherRepo($Box) {
    $other = Join-Path $Box.Root 'other-repo'
    [void](New-Item -ItemType Directory -Path $other)
    Set-Content -LiteralPath (Join-Path $other 'keep.txt') -Value 'keep'
    New-TestRepo $other
    return $other
}

function Get-RepoState([string]$Dir) {
    return ((@(Invoke-TestGit $Dir @('rev-parse', 'HEAD') -Check) + @(Invoke-TestGit $Dir @('ls-files') -Check) +
        @(Invoke-TestGit $Dir @('status', '--porcelain') -Check) + @(Invoke-TestGit $Dir @('count-objects', '-v') -Check)) -join "`n")
}

Test-Case 'test git setup ignores GIT_DIR and the other git variables' {
    param($box)
    if (-not $gitAvailable) { return 'skip' }
    $other = New-OtherRepo $box
    $before = Get-RepoState $other
    $saved = Clear-SandboxedEnv
    try {
        Set-GitEnvTo $other
        New-TestRepo $box.Repo
    } finally {
        Restore-SandboxedEnv $saved
    }
    Assert-True ((Get-RepoState $other) -eq $before) 'the repository named by the git variables was changed'
    Assert-True (Test-Path -LiteralPath (Join-Path $box.Repo '.git')) 'the sandbox repository was not created'
    $files = @(Invoke-TestGit $box.Repo @('ls-files') -Check)
    Assert-True ($files -contains 'BisChecklist/Core.lua') 'the sandbox repository has no commit of the add-on'
    # Its objects are in its own object store, not the other repository's.
    $type = @(Invoke-TestGit $box.Repo @('cat-file', '-t', 'HEAD:BisChecklist/Core.lua') -Check)
    Assert-True ($type -contains 'blob') 'the sandbox commit is missing its objects'
}

Test-Case 'test git setup stops when a git call fails' {
    param($box)
    if (-not $gitAvailable) { return 'skip' }
    # git -C on a file, not a folder, fails; the case must stop there, not go on with no repository.
    $notADir = Join-Path $box.Root 'not-a-folder'
    Set-Content -LiteralPath $notADir -Value 'x'
    try {
        New-TestRepo $notADir
    } catch {
        Assert-True ($_.Exception.Message -match 'git init -q failed') "unexpected error: $($_.Exception.Message)"
        return
    }
    throw 'New-TestRepo went on after git init failed'
}

Test-Case 'test git setup stops when git add or git commit fails' {
    param($box)
    if (-not $gitAvailable) { return 'skip' }
    # add: another git holds the index lock.
    $locked = Join-Path $box.Root 'locked'
    [void](New-Item -ItemType Directory -Path $locked)
    Set-Content -LiteralPath (Join-Path $locked 'a.txt') -Value 'a'
    [void](Invoke-TestGit $locked @('init', '-q') -Check)
    Set-Content -LiteralPath (Join-Path $locked '.git\index.lock') -Value ''
    $message = $null
    try { New-TestRepo $locked } catch { $message = $_.Exception.Message }
    Assert-True ($message -match 'git add -A failed') "git add did not stop the setup: $message"
    # commit: an empty folder has nothing to commit.
    $empty = Join-Path $box.Root 'empty'
    [void](New-Item -ItemType Directory -Path $empty)
    $message = $null
    try { New-TestRepo $empty } catch { $message = $_.Exception.Message }
    Assert-True ($message -match 'commit -q -m test failed') "git commit did not stop the setup: $message"
    Assert-True ($message -notmatch 'RemoteException') "stderr shows as a type name: $message"
}

Test-Case 'the run clears WOW_FOREVER_DIR and the git variables, and restores them' {
    param($box)
    $saved = Clear-SandboxedEnv
    try {
        $env:WOW_FOREVER_DIR = Join-Path $box.Root 'nowhere\_forever_'
        Set-GitEnvTo (Join-Path $box.Root 'other-repo')
        $values = @{}
        foreach ($name in $sandboxedVars) { $values[$name] = [System.Environment]::GetEnvironmentVariable($name) }
        $inner = Clear-SandboxedEnv
        foreach ($name in $sandboxedVars) {
            Assert-True (-not [System.Environment]::GetEnvironmentVariable($name)) "$name was not cleared"
            Assert-True ($inner[$name] -eq $values[$name]) "$name was not saved"
        }
        Restore-SandboxedEnv $inner
        foreach ($name in $sandboxedVars) {
            Assert-True ([System.Environment]::GetEnvironmentVariable($name) -eq $values[$name]) "$name was not restored"
        }
    } finally {
        Restore-SandboxedEnv $saved
    }
}

# Runs in a child copy of the suite (see the next case), and in the normal run, where it passes trivially.
Test-Case 'probe: the git variables and WOW_FOREVER_DIR are clear during the run' {
    param($box)
    # Listed here, not taken from $sandboxedVars: a name dropped from that list must still be caught.
    foreach ($name in @('WOW_FOREVER_DIR', 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'GIT_OBJECT_DIRECTORY',
                          'GIT_COMMON_DIR')) {
        Assert-True (-not [System.Environment]::GetEnvironmentVariable($name)) "$name is set during the run"
    }
}

Test-Case 'the run-wide clear removes git variables and WOW_FOREVER_DIR set by the caller' {
    param($box)
    $saved = Clear-SandboxedEnv
    $old = $ErrorActionPreference
    try {
        # The caller's environment, as a git hook or a configured shell would leave it.
        $env:WOW_FOREVER_DIR = Join-Path $box.Root 'nowhere\_forever_'
        Set-GitEnvTo (Join-Path $box.Root 'other-repo')
        $ErrorActionPreference = 'Continue'
        $lines = & powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File $selfScript -Only 'probe: *' 2>&1 |
            ForEach-Object { [string]$_ }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $old
        Restore-SandboxedEnv $saved
    }
    $out = @($lines) -join "`n"
    Assert-True ($code -eq 0) "the child run failed (exit $code):`n$out"
    Assert-True ($out -match 'PASS  probe: the git variables') "the probe did not pass:`n$out"
    Assert-True ($out -match '(?m)^1 passed, 0 failed') "the child run did not run exactly the probe:`n$out"
}

Test-Case 'an -Only that matches nothing fails, and a misspelled parameter is rejected' {
    param($box)
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lines = & powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File $selfScript -Only 'no such case' 2>&1 |
            ForEach-Object { [string]$_ }
        $noMatch = $LASTEXITCODE
        $null = & powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File $selfScript -Onyl 'probe: *' 2>&1
        $misspelled = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $old
    }
    Assert-True ($noMatch -ne 0) 'an -Only that matched nothing exited 0'
    Assert-True ((@($lines) -join "`n") -match 'No case matches') 'no message for an -Only that matched nothing'
    Assert-True ($misspelled -ne 0) 'a misspelled -Onyl was accepted'
}

Test-Case 'the commit line ignores GIT_DIR and the other git variables' {
    param($box)
    if (-not $gitAvailable) { return 'skip' }
    $other = New-OtherRepo $box
    New-TestRepo $box.Repo
    $mine = (@(Invoke-TestGit $box.Repo @('rev-parse', '--short', 'HEAD') -Check))[0]
    $theirs = (@(Invoke-TestGit $other @('rev-parse', '--short', 'HEAD') -Check))[0]
    Assert-True ($mine -ne $theirs) 'the two repositories have the same commit'
    $saved = Clear-SandboxedEnv
    try {
        Set-GitEnvTo $other
        $r = Invoke-Install $box @('-WowDir', $box.Wow)
    } finally {
        Restore-SandboxedEnv $saved
    }
    Assert-Code $r 0
    Assert-Output $r ('Commit: ' + [regex]::Escape($mine) + '\r?(\n|$)')
    Assert-NoOutput $r ([regex]::Escape($theirs))
}

# --- Failures -------------------------------------------------------------------------------------------

Test-Case 'a refused write fails with the permission error and a hint' {
    param($box)
    $addons = Join-Path $box.Wow 'Interface\AddOns'
    [void](New-Item -ItemType Directory -Path $addons)
    $rule = Add-DenyRule $addons 'Write'
    try {
        $r = Invoke-Install $box @('-WowDir', $box.Wow)
    } finally {
        Remove-DenyRule $addons $rule
    }
    $me = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    Assert-Code $r 2
    Assert-Output $r 'Permission denied'
    # The grant names this account, never %USERNAME% (the admin account's name in an admin prompt).
    Assert-Output $r ([regex]::Escape("/grant `"${me}:(OI)(CI)M`""))
    Assert-NoOutput $r '%USERNAME%'
    Assert-Output $r 'Do not run this script as administrator'
}

Test-Case 'a locked file while planning fails with exit 2 and changes nothing' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    Add-Content -LiteralPath (Join-Path $box.Source 'Core.lua') -Value '-- changed'
    $before = Get-Snapshot $box.Target
    $lock = [System.IO.File]::Open((Join-Path $box.Target 'Core.lua'), 'Open', 'Read', 'None')
    try {
        $r = Invoke-Install $box @('-WowDir', $box.Wow)
    } finally {
        $lock.Dispose()
    }
    Assert-Code $r 2
    Assert-Output $r 'Nothing was changed'
    Assert-True ((Get-Snapshot $box.Target) -eq $before) 'target changed'
}

Test-Case 'a locked file while applying fails with exit 2 and says to run again' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    $stale = Join-Path $box.Target 'Stale.lua'
    Set-Content -LiteralPath $stale -Value '-- stale'
    $lock = [System.IO.File]::Open($stale, 'Open', 'Read', 'None')
    try {
        $r = Invoke-Install $box @('-WowDir', $box.Wow)
    } finally {
        $lock.Dispose()
    }
    Assert-Code $r 2
    Assert-Output $r 'partly updated'
    Assert-Output $r 'run the script again'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Mirrored $box
}

Test-Case 'a failure to compile the path helper exits 2 and changes nothing' {
    param($box)
    # Add-Type compiles through %TEMP%; a file there instead of a folder makes it fail.
    $notADir = Join-Path $box.Root 'temp-is-a-file'
    Set-Content -LiteralPath $notADir -Value 'x'
    $saved = $env:TEMP, $env:TMP
    $env:TEMP = $notADir
    $env:TMP = $notADir
    try {
        $r = Invoke-Install $box @('-WowDir', $box.Wow)
    } finally {
        $env:TEMP, $env:TMP = $saved
    }
    Assert-Code $r 2
    Assert-Output $r 'Could not compile the path helper'
    Assert-Output $r 'Nothing was changed'
    Assert-NotInstalled $box
}

Test-Case 'refuses to run elevated (detection forced on)' {
    param($box)
    Copy-Checkout (Join-Path $box.Root 'repo-elevated') $box.Wow 'true'
    $r = Invoke-Install $box @('-WowDir', $box.Wow) -ScriptPath (Join-Path $box.Root 'repo-elevated\scripts\install.ps1')
    Assert-Code $r 1
    Assert-Output $r 'Refusing to run as administrator'
    Assert-Output $r 'install by hand'
    Assert-NotInstalled $box
}

Test-Case 'refuses to run elevated (real detection, elevated runs only)' {
    param($box)
    if (-not $isElevated) { return 'skip' }
    Copy-Checkout (Join-Path $box.Root 'repo-real') $box.Wow 'real'
    $r = Invoke-Install $box @('-WowDir', $box.Wow) -ScriptPath (Join-Path $box.Root 'repo-real\scripts\install.ps1')
    Assert-Code $r 1
    Assert-Output $r 'Refusing to run as administrator'
    Assert-NotInstalled $box
}

Test-Case 'the real elevation check lets a normal shell install (non-elevated runs only)' {
    param($box)
    if ($isElevated) { return 'skip' }
    Copy-Checkout (Join-Path $box.Root 'repo-real') $box.Wow 'real'
    $r = Invoke-Install $box @('-WowDir', $box.Wow) -ScriptPath (Join-Path $box.Root 'repo-real\scripts\install.ps1')
    Assert-Code $r 0
    Assert-True ((Get-Snapshot $box.Target) -eq (Get-Snapshot (Join-Path $box.Root 'repo-real\BisChecklist'))) 'not installed'
}

Test-Case 'the sandbox guard itself: apostrophes pass, unknown arguments and drives do not' {
    param($box)
    # A sandbox under a folder with an apostrophe, as with TEMP under C:\Users\O'Brien.
    $root = Join-Path $box.Root "O'Brien"
    $odd = New-Object PSObject -Property @{ Root = $root; Wow = (Join-Path $root 'World of Warcraft\_forever_') }
    Copy-Checkout (Join-Path $root 'repo') $odd.Wow
    $script = Join-Path $root 'repo\scripts\install.ps1'
    Assert-Sandboxed $odd $script @('-WowDir', $odd.Wow, '-WhatIf')
    Assert-Sandboxed $odd $script @()
    $refused = 0
    $unused = @([char[]]'QRSTUVWXYZ' | Where-Object { $script:freeDrives -notcontains [string]$_ }) | Select-Object -First 1
    $cases = @(
        @('-Wow', 'C:\Program Files (x86)\World of Warcraft\_forever_'),
        @('C:\Program Files (x86)\World of Warcraft\_forever_'),
        @('-WowDir', 'C:\Program Files (x86)\World of Warcraft\_forever_'),
        # Starts like a path the script refuses as text, but resolves to the real install.
        @('-WowDir', 'C:\Program Files (x86)\World of Warcraft\_retail_\..\_forever_'),
        # Starts inside the sandbox, but resolves outside it.
        @('-WowDir', ($root + '\..\..\World of Warcraft\_forever_')),
        # A double quote is refused, not skipped: here it would end the value early and pass -WhatIf as its own
        # argument to a real install ...
        @('-WowDir', 'C:\Program Files (x86)\World of Warcraft\_forever_" -WhatIf'),
        # ... and it is refused even inside the sandbox.
        @('-WowDir', ($odd.Wow + '"')),
        # A NUL: the value no longer ends in _forever_, but Windows cuts the command line at the NUL, so the child
        # would see no -WowDir value at all.
        @('-WowDir', ($odd.Wow + [char]0 + 'x'), '-WhatIf'),
        @('-WowDir')
    )
    if ($unused) { $cases += ,@('-WowDir', "${unused}:\Games\_forever_") }
    foreach ($c in $cases) {
        try {
            Assert-Sandboxed $odd $script $c
        } catch {
            $refused++
            continue
        }
        throw "the guard let through: $(($c -join ' ') -replace '\x00', '<NUL>')"
    }
    Assert-True ($refused -eq $cases.Count) 'not every unsafe argument list was refused'
    # A quoted WOW_FOREVER_DIR is refused too, even with no -WowDir at all.
    $savedForever = $env:WOW_FOREVER_DIR
    $env:WOW_FOREVER_DIR = $odd.Wow + '"'
    $message = $null
    try {
        Assert-Sandboxed $odd $script @()
    } catch {
        $message = $_.Exception.Message
    } finally {
        $env:WOW_FOREVER_DIR = $savedForever
    }
    Assert-True ($message -match 'double quote or a NUL') "a quoted WOW_FOREVER_DIR was not refused: $message"
    # And an unpatched script is refused outright.
    try {
        Assert-Sandboxed $odd $installScript @('-WowDir', $odd.Wow)
    } catch {
        return
    }
    throw 'the guard let an unpatched install.ps1 through'
}

Test-Case 'the install script has no switch to allow elevation' {
    param($box)
    $params = (Get-Command $installScript).Parameters.Keys
    Assert-True (@($params | Where-Object { $_ -match 'Elevat|Admin' }).Count -eq 0) "unexpected parameter: $($params -join ', ')"
}

} finally {
    Restore-SandboxedEnv $savedEnv
}

Write-Output ''
Write-Output "$script:passes passed, $script:failures failed, $script:skips skipped (elevated: $isElevated)"
if ($script:failures -gt 0) { exit 1 }
# A filter that matches nothing must not look like a passing run.
if ($Only -and ($script:passes + $script:failures + $script:skips) -eq 0) {
    Write-Output "No case matches -Only '$Only'."
    exit 1
}
exit 0
