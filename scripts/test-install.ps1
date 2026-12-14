<#
.SYNOPSIS
    Tests scripts\install.ps1 against fake _forever_ folders in a temp directory.

.DESCRIPTION
    Plain Windows PowerShell 5.1, no Pester needed. Each case copies install.ps1 and the add-on into a throwaway
    checkout under %TEMP%, runs the script in a child process the way an agent does, and checks the exit code,
    the output and the files on disk. Exits 0 when every case passes, 1 otherwise.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\test-install.ps1
#>
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$installScript = Join-Path $PSScriptRoot 'install.ps1'
$addonSource = Join-Path $repoRoot 'BisChecklist'
$script:failures = 0
$script:passes = 0

function New-Sandbox {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ('bis-install-test-' + [guid]::NewGuid().ToString('N'))
    $repo = Join-Path $root 'repo'
    $wow = Join-Path $root 'World of Warcraft\_forever_'
    [void](New-Item -ItemType Directory -Path (Join-Path $repo 'scripts'))
    Copy-Item -LiteralPath $installScript -Destination (Join-Path $repo 'scripts\install.ps1')
    Copy-Item -LiteralPath $addonSource -Destination (Join-Path $repo 'BisChecklist') -Recurse
    [void](New-Item -ItemType Directory -Path $wow)
    # Stand-ins for things the installer must never touch.
    [void](New-Item -ItemType Directory -Path (Join-Path $wow 'WTF'))
    Set-Content -LiteralPath (Join-Path $wow 'WTF\Config.wtf') -Value 'SET test "1"'
    Set-Content -LiteralPath (Join-Path $wow 'WowClassic.exe') -Value 'not a game'
    return @{
        Root = $root
        Repo = $repo
        Script = (Join-Path $repo 'scripts\install.ps1')
        Source = (Join-Path $repo 'BisChecklist')
        Wow = $wow
        Target = (Join-Path $wow 'Interface\AddOns\BisChecklist')
    }
}

function Remove-Sandbox($Box) {
    # Unlink junctions first so the recursive delete cannot follow them.
    Get-ChildItem -LiteralPath $Box.Root -Recurse -Force -Attributes ReparsePoint -ErrorAction SilentlyContinue |
        ForEach-Object { cmd /c rmdir "$($_.FullName)" | Out-Null }
    Remove-Item -LiteralPath $Box.Root -Recurse -Force -ErrorAction SilentlyContinue
}

function Invoke-Install($Box, [string[]]$Arguments) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lines = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Box.Script @Arguments 2>&1 |
            ForEach-Object { [string]$_ }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $old
    }
    return @{ Code = $code; Output = ($lines -join "`n") }
}

# Relative path and hash of every file under a folder, for comparing two trees.
function Get-Snapshot([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    $full = (Resolve-Path -LiteralPath $Path).ProviderPath
    $items = Get-ChildItem -LiteralPath $full -Recurse -Force | Sort-Object FullName | ForEach-Object {
        $rel = $_.FullName.Substring($full.Length + 1)
        if ($_.PSIsContainer) { "$rel\" } else { "$rel $((Get-FileHash -LiteralPath $_.FullName).Hash)" }
    }
    return ($items -join "`n")
}

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "Assertion failed: $Message" }
}

function Assert-Code($Result, [int]$Expected) {
    Assert-True ($Result.Code -eq $Expected) "exit code $($Result.Code), expected $Expected. Output:`n$($Result.Output)"
}

function Assert-Output($Result, [string]$Pattern) {
    Assert-True ($Result.Output -match $Pattern) "output does not match '$Pattern'. Output:`n$($Result.Output)"
}

function Assert-Untouched($Box) {
    Assert-True ((Get-Content -LiteralPath (Join-Path $Box.Wow 'WTF\Config.wtf')) -eq 'SET test "1"') 'WTF was changed'
    Assert-True ((Get-Content -LiteralPath (Join-Path $Box.Wow 'WowClassic.exe')) -eq 'not a game') 'game file was changed'
}

function Test-Case([string]$Name, [scriptblock]$Body) {
    $box = New-Sandbox
    try {
        & $Body $box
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

# Keep the caller's own setting out of the child processes.
$savedEnv = $env:WOW_FOREVER_DIR
$env:WOW_FOREVER_DIR = $null

try {

Test-Case 'fresh install copies the add-on' {
    param($box)
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-True ((Get-Snapshot $box.Target) -eq (Get-Snapshot $box.Source)) 'target does not mirror source'
    Assert-Output $r ([regex]::Escape("Source: $($box.Source)"))
    Assert-Output $r ([regex]::Escape("Target: $($box.Target)"))
    Assert-Output $r 'Commit: '
    Assert-Output $r 'copied \(added\): BisChecklist\.toc'
    Assert-Output $r 'Changed Lua files load on /reload; a new file or a TOC change needs a client restart\.'
    Assert-True ($r.Output -notmatch 'WARNING') 'unexpected interface warning'
    Assert-Untouched $box
}

Test-Case 'reinstall is idempotent' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    $before = Get-Snapshot $box.Target
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'Already up to date'
    Assert-True ($r.Output -notmatch 'copied \(|removed: ') 'second run copied or removed files'
    Assert-True ((Get-Snapshot $box.Target) -eq $before) 'target changed on reinstall'
}

Test-Case 'changed file is updated' {
    param($box)
    Assert-Code (Invoke-Install $box @('-WowDir', $box.Wow)) 0
    Add-Content -LiteralPath (Join-Path $box.Source 'Core.lua') -Value '-- changed'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'copied \(updated\): Core\.lua'
    Assert-True ((Get-Snapshot $box.Target) -eq (Get-Snapshot $box.Source)) 'target does not mirror source'
}

Test-Case 'file removed from source is removed from target' {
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
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $box.Target 'Old.lua'))) 'Old.lua still in target'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $box.Target 'Media'))) 'Media still in target'
    Assert-True ((Get-Snapshot $box.Target) -eq (Get-Snapshot $box.Source)) 'target does not mirror source'
    Assert-Untouched $box
}

Test-Case 'WhatIf changes nothing on a fresh folder' {
    param($box)
    $before = Get-Snapshot $box.Wow
    $r = Invoke-Install $box @('-WowDir', $box.Wow, '-WhatIf')
    Assert-Code $r 0
    Assert-Output $r 'would copy \(added\): BisChecklist\.toc'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $box.Wow 'Interface'))) 'Interface was created'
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

Test-Case 'WOW_FOREVER_DIR is used when -WowDir is not given' {
    param($box)
    $env:WOW_FOREVER_DIR = $box.Wow
    try {
        $r = Invoke-Install $box @()
    } finally {
        $env:WOW_FOREVER_DIR = $null
    }
    Assert-Code $r 0
    Assert-Output $r 'Game folder from: WOW_FOREVER_DIR'
    Assert-True ((Get-Snapshot $box.Target) -eq (Get-Snapshot $box.Source)) 'target does not mirror source'
}

Test-Case '-WowDir wins over WOW_FOREVER_DIR' {
    param($box)
    $env:WOW_FOREVER_DIR = Join-Path $box.Root 'nowhere'
    try {
        $r = Invoke-Install $box @('-WowDir', $box.Wow)
    } finally {
        $env:WOW_FOREVER_DIR = $null
    }
    Assert-Code $r 0
    Assert-Output $r 'Game folder from: -WowDir'
}

Test-Case 'interface mismatch warns but installs' {
    param($box)
    $toc = Join-Path $box.Source 'BisChecklist.toc'
    (Get-Content -LiteralPath $toc) -replace '^## Interface: .*$', '## Interface: 11507' | Set-Content -LiteralPath $toc
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 0
    Assert-Output $r 'WARNING: BisChecklist\.toc does not list interface 16001'
}

Test-Case 'refuses a missing _forever_ folder and creates nothing' {
    param($box)
    $missing = Join-Path $box.Root 'World of Warcraft\_missing_'
    $r = Invoke-Install $box @('-WowDir', $missing)
    Assert-Code $r 1
    Assert-Output $r 'does not exist'
    Assert-Output $r 'WOW_FOREVER_DIR'
    Assert-True (-not (Test-Path -LiteralPath $missing)) 'missing folder was created'
}

Test-Case 'refuses a missing TOC' {
    param($box)
    Remove-Item -LiteralPath (Join-Path $box.Source 'BisChecklist.toc')
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'no BisChecklist\.toc'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $box.Wow 'Interface'))) 'Interface was created'
}

Test-Case 'refuses a .. segment' {
    param($box)
    $r = Invoke-Install $box @('-WowDir', (Join-Path $box.Wow '..\_forever_'))
    Assert-Code $r 1
    Assert-Output $r "'\.\.' segment"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $box.Wow 'Interface'))) 'Interface was created'
}

Test-Case 'refuses a target that resolves elsewhere through a junction' {
    param($box)
    $elsewhere = Join-Path $box.Root 'elsewhere'
    [void](New-Item -ItemType Directory -Path $elsewhere)
    Set-Content -LiteralPath (Join-Path $elsewhere 'precious.txt') -Value 'keep me'
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Wow 'Interface\AddOns'))
    cmd /c mklink /J "$($box.Target)" "$elsewhere" | Out-Null
    Assert-True (Test-Path -LiteralPath $box.Target) 'junction was not created'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'junction or symbolic link'
    Assert-True (Test-Path -LiteralPath (Join-Path $elsewhere 'precious.txt')) 'file behind the junction was deleted'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $elsewhere 'BisChecklist.toc'))) 'wrote through the junction'
}

Test-Case 'refuses a target that is a file' {
    param($box)
    [void](New-Item -ItemType Directory -Path (Join-Path $box.Wow 'Interface\AddOns'))
    Set-Content -LiteralPath $box.Target -Value 'not a folder'
    $r = Invoke-Install $box @('-WowDir', $box.Wow)
    Assert-Code $r 1
    Assert-Output $r 'is a file'
}

Test-Case 'a refused write fails with the permission error and a hint' {
    param($box)
    $addons = Join-Path $box.Wow 'Interface\AddOns'
    [void](New-Item -ItemType Directory -Path $addons)
    $me = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    $acl = Get-Acl -LiteralPath $addons
    $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($me, 'Write', 'ContainerInherit, ObjectInherit', 'None', 'Deny')
    $acl.AddAccessRule($rule)
    Set-Acl -LiteralPath $addons -AclObject $acl
    try {
        $r = Invoke-Install $box @('-WowDir', $box.Wow)
    } finally {
        $acl = Get-Acl -LiteralPath $addons
        [void]$acl.RemoveAccessRule($rule)
        Set-Acl -LiteralPath $addons -AclObject $acl
    }
    Assert-Code $r 2
    Assert-Output $r 'Permission denied'
    Assert-Output $r 'will not elevate'
}

} finally {
    $env:WOW_FOREVER_DIR = $savedEnv
}

Write-Output ''
Write-Output "$script:passes passed, $script:failures failed"
if ($script:failures -gt 0) { exit 1 }
exit 0
