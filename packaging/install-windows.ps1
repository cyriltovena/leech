#Requires -Version 5.1
<#
.SYNOPSIS
    Per-user installer for the portable Leech Windows preview.

.DESCRIPTION
    Copies one known release package into %LOCALAPPDATA%\Programs\Leech and creates a
    Start Menu shortcut, so Windows Search finds Leech.

    The package layout is fixed: Leech.exe, README.md, LICENSE, Blood-LICENSE.txt,
    THIRD-PARTY-NOTICES.md and UNICODE-LICENSE.txt directly in the package root.
    Only those files are copied or removed; everything else in the install folder stays.

    A release ZIP (leech-<version>-windows-x64.zip) is installed only after its SHA256
    matches the entry in SHA256SUMS from the same release. -ChecksumFile defaults to
    SHA256SUMS next to the ZIP.

    No file is written until the package layout, the checksum and the running-app check
    have passed, so a refused or failed install leaves the install folder untouched.

    The install folder is added to the user PATH only with -AddToPath.
    -Uninstall removes the installed files, the shortcuts the installer created and that
    PATH entry, leaving unrelated files in the install folder in place.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File packaging\install-windows.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File packaging\install-windows.ps1 -Source .\leech-0.1.11-windows-x64.zip

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File packaging\install-windows.ps1 -Source .\leech-0.1.11-windows-x64.zip -ChecksumFile .\SHA256SUMS -AddToPath -DesktopShortcut

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File packaging\install-windows.ps1 -Uninstall
#>
[CmdletBinding()]
param(
    [string]$Source = '',
    [string]$ChecksumFile = '',
    [string]$InstallRoot = (Join-Path $env:LOCALAPPDATA 'Programs\Leech'),
    [string]$StartMenuDir = (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'),
    [string]$DesktopDir = ([Environment]::GetFolderPath('Desktop')),
    [switch]$DesktopShortcut,
    [switch]$AddToPath,
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# The only files the installer copies or removes. Keep in sync with the Windows preview ZIP.
$PackageFiles = @(
    'Leech.exe',
    'README.md',
    'LICENSE',
    'Blood-LICENSE.txt',
    'THIRD-PARTY-NOTICES.md',
    'UNICODE-LICENSE.txt'
)

function New-Shortcut {
    param(
        [Parameter(Mandatory = $true)][string]$LinkPath,
        [Parameter(Mandatory = $true)][string]$TargetPath,
        [Parameter(Mandatory = $true)][string]$WorkingDirectory
    )
    $parent = Split-Path -Parent $LinkPath
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    $shell = New-Object -ComObject WScript.Shell
    try {
        $shortcut = $shell.CreateShortcut($LinkPath)
        $shortcut.TargetPath = $TargetPath
        $shortcut.WorkingDirectory = $WorkingDirectory
        $shortcut.Description = 'Leech disk explorer'
        $shortcut.IconLocation = "$TargetPath,0"
        $shortcut.Save()
    } finally {
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
    }
}

function Remove-OwnedShortcut {
    param([Parameter(Mandatory = $true)][string]$LinkPath)
    if (-not (Test-Path -LiteralPath $LinkPath -PathType Leaf)) { return }
    $installedExe = Join-Path $InstallRoot 'Leech.exe'
    $shell = New-Object -ComObject WScript.Shell
    try {
        $target = $shell.CreateShortcut($LinkPath).TargetPath
    } finally {
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
    }
    # Leave a shortcut alone unless it points at the executable this installer manages.
    if ($target -ne $installedExe) { return }
    Remove-Item -LiteralPath $LinkPath -Force
}

function Add-UserPathEntry {
    param([Parameter(Mandatory = $true)][string]$Entry)
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    if ($null -eq $key) { throw 'Cannot open HKCU\Environment to update PATH.' }
    try {
        $old = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $parts = @($old -split ';' | Where-Object { $_ -ne '' })
        if ($parts -contains $Entry) { return $false }
        $new = if ($old.Trim() -eq '') { $Entry } else { $old.TrimEnd(';') + ';' + $Entry }
        $names = @($key.GetValueNames())
        $kind = if ($names -contains 'Path') {
            $key.GetValueKind('Path')
        } else {
            [Microsoft.Win32.RegistryValueKind]::ExpandString
        }
        $key.SetValue('Path', $new, $kind)
        return $true
    } finally {
        $key.Dispose()
    }
}

function Remove-UserPathEntry {
    param([Parameter(Mandatory = $true)][string]$Entry)
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    if ($null -eq $key) { return $false }
    try {
        $old = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $parts = @($old -split ';' | Where-Object { $_ -ne '' })
        if ($parts -notcontains $Entry) { return $false }
        $new = @($parts | Where-Object { $_ -ne $Entry }) -join ';'
        $names = @($key.GetValueNames())
        $kind = if ($names -contains 'Path') {
            $key.GetValueKind('Path')
        } else {
            [Microsoft.Win32.RegistryValueKind]::ExpandString
        }
        $key.SetValue('Path', $new, $kind)
        return $true
    } finally {
        $key.Dispose()
    }
}

function Assert-LeechNotRunning {
    $running = Get-Process -Name 'Leech' -ErrorAction SilentlyContinue
    if ($running) { throw 'Close Leech before installing, upgrading or uninstalling.' }
}

function Assert-PackageLayout {
    param([Parameter(Mandatory = $true)][string]$Directory)
    foreach ($name in $PackageFiles) {
        $path = Join-Path $Directory $name
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Invalid package: $name is missing from the package root of $Directory."
        }
    }
    if ((Get-Item -LiteralPath (Join-Path $Directory 'Leech.exe')).Length -le 0) {
        throw 'Invalid package: Leech.exe is empty.'
    }
    $unexpected = @(Get-ChildItem -LiteralPath $Directory -Force |
        Where-Object { $_.PSIsContainer -or ($PackageFiles -notcontains $_.Name) } |
        ForEach-Object { $_.Name })
    if ($unexpected.Count -gt 0) {
        throw "Invalid package: unexpected entries in the package root: $($unexpected -join ', '). Expected only: $($PackageFiles -join ', ')."
    }
}

function Assert-ReleaseChecksum {
    param(
        [Parameter(Mandatory = $true)][string]$ZipPath,
        [string]$ChecksumFile = ''
    )
    $name = Split-Path -Leaf $ZipPath
    if ($name -notmatch '^leech-\d+\.\d+\.\d+-windows-x64\.zip$') {
        throw "Release ZIP must be named leech-<version>-windows-x64.zip (got: $name)."
    }
    if ([string]::IsNullOrWhiteSpace($ChecksumFile)) {
        $ChecksumFile = Join-Path (Split-Path -Parent $ZipPath) 'SHA256SUMS'
    }
    if (-not (Test-Path -LiteralPath $ChecksumFile -PathType Leaf)) {
        throw "No SHA256SUMS found for $name. Pass -ChecksumFile with the SHA256SUMS from the same release."
    }
    $expected = $null
    foreach ($line in [IO.File]::ReadAllLines($ChecksumFile)) {
        if ($line -match '^([0-9a-fA-F]{64})\s+\*?(.+)$' -and $Matches[2].Trim() -eq $name) {
            $expected = $Matches[1].ToLowerInvariant()
            break
        }
    }
    if (-not $expected) { throw "SHA256SUMS has no entry for $name." }
    $actual = (Get-FileHash -LiteralPath $ZipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $expected) {
        throw "Checksum mismatch for ${name}: expected $expected, got $actual."
    }
}

function Copy-PackageFiles {
    param(
        [Parameter(Mandatory = $true)][string]$From,
        [Parameter(Mandatory = $true)][string]$To
    )
    foreach ($name in $PackageFiles) {
        $dest = Join-Path $To $name
        Copy-Item -LiteralPath (Join-Path $From $name) -Destination $dest -Force
        if ($name -eq 'Leech.exe') {
            Unblock-File -LiteralPath $dest -ErrorAction SilentlyContinue
        }
    }
}

$tempExtract = $null
try {
    if ($Uninstall) {
        Assert-LeechNotRunning
        $removed = 0
        foreach ($name in $PackageFiles) {
            $path = Join-Path $InstallRoot $name
            if (Test-Path -LiteralPath $path -PathType Leaf) {
                Remove-Item -LiteralPath $path -Force
                $removed++
            }
        }
        Remove-OwnedShortcut -LinkPath (Join-Path $StartMenuDir 'Leech.lnk')
        Remove-OwnedShortcut -LinkPath (Join-Path $DesktopDir 'Leech.lnk')
        if (Remove-UserPathEntry -Entry $InstallRoot) {
            Write-Host "Removed $InstallRoot from the user PATH."
        }
        if (Test-Path -LiteralPath $InstallRoot -PathType Container) {
            if (@(Get-ChildItem -LiteralPath $InstallRoot -Force).Count -eq 0) {
                Remove-Item -LiteralPath $InstallRoot -Force
            } else {
                Write-Host "Kept $InstallRoot because it contains other files."
            }
        }
        Write-Host "Removed $removed Leech files and the shortcuts this installer created."
        return
    }

    if ([string]::IsNullOrWhiteSpace($Source)) {
        $Source = Join-Path (Split-Path $PSScriptRoot -Parent) 'dist'
    }
    if (-not (Test-Path -LiteralPath $Source)) {
        throw "Source not found: $Source"
    }
    $item = Get-Item -LiteralPath $Source
    if ($item.PSIsContainer) {
        $sourceDir = $item.FullName
    } elseif ($item.Extension -ieq '.zip') {
        # Verify the release ZIP before extracting anything.
        Assert-ReleaseChecksum -ZipPath $item.FullName -ChecksumFile $ChecksumFile
        $tempExtract = Join-Path ([IO.Path]::GetTempPath()) ('leech-install-' + [guid]::NewGuid().ToString('N'))
        Expand-Archive -LiteralPath $item.FullName -DestinationPath $tempExtract -Force
        $sourceDir = $tempExtract
    } else {
        throw "Source must be a release ZIP or an extracted package folder: $Source"
    }

    # All checks happen before the install folder is touched.
    Assert-PackageLayout -Directory $sourceDir
    Assert-LeechNotRunning

    New-Item -ItemType Directory -Force -Path $InstallRoot | Out-Null
    Copy-PackageFiles -From $sourceDir -To $InstallRoot

    $installedExe = Join-Path $InstallRoot 'Leech.exe'
    $startLink = Join-Path $StartMenuDir 'Leech.lnk'
    New-Shortcut -LinkPath $startLink -TargetPath $installedExe -WorkingDirectory $InstallRoot
    Write-Host "Installed: $installedExe"
    Write-Host "Start Menu shortcut: $startLink"
    if ($DesktopShortcut) {
        $desktopLink = Join-Path $DesktopDir 'Leech.lnk'
        New-Shortcut -LinkPath $desktopLink -TargetPath $installedExe -WorkingDirectory $InstallRoot
        Write-Host "Desktop shortcut: $desktopLink"
    }
    if ($AddToPath) {
        if (Add-UserPathEntry -Entry $InstallRoot) {
            Write-Host "Added $InstallRoot to the user PATH. Open a new terminal to use 'Leech'."
        } else {
            Write-Host "User PATH already contains $InstallRoot."
        }
    }
    Write-Host 'Windows Search can now find Leech via the Start Menu shortcut.'
} finally {
    if ($tempExtract -and (Test-Path -LiteralPath $tempExtract)) {
        Remove-Item -LiteralPath $tempExtract -Recurse -Force -ErrorAction SilentlyContinue
    }
}
