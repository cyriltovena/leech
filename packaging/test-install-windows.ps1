#Requires -Version 5.1
<#
.SYNOPSIS
    Exercises packaging\install-windows.ps1 against the built dist folder.

.DESCRIPTION
    Run on Windows after tools\windows.ps1 has produced dist\Leech.exe.

    Covers:
    - install from a release ZIP with SHA256SUMS (only the listed files copied)
    - upgrade from an extracted package folder
    - refused upgrades that leave the install folder untouched: bad checksum,
      missing SHA256SUMS, unexpected package layout
    - install refused while Leech is running
    - PATH and Desktop shortcut stay opt-in
    - -Uninstall removes the installed files, the installer's shortcuts and the PATH
      entry while unrelated files in the install folder stay in place
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repoRoot = Split-Path $PSScriptRoot -Parent
$installer = Join-Path $PSScriptRoot 'install-windows.ps1'
$dist = Join-Path $repoRoot 'dist'
$pwsh = (Get-Process -Id $PID).Path

$expected = @('Leech.exe', 'README.md', 'LICENSE', 'Blood-LICENSE.txt', 'THIRD-PARTY-NOTICES.md', 'UNICODE-LICENSE.txt')
foreach ($name in $expected) {
    if (-not (Test-Path -LiteralPath (Join-Path $dist $name) -PathType Leaf)) {
        throw "dist\$name is missing. Run tools\windows.ps1 first."
    }
}

$root = Join-Path ([IO.Path]::GetTempPath()) ('leech-install-test-' + [guid]::NewGuid().ToString('N'))
$failures = 0

function Check {
    param([string]$Name, [scriptblock]$Condition)
    $ok = $false
    try { $ok = [bool](& $Condition) } catch { Write-Host "FAIL $Name ($($_.Exception.Message))"; $script:failures++; return }
    if ($ok) { Write-Host "PASS $Name" } else { Write-Host "FAIL $Name"; $script:failures++ }
}

function Invoke-Installer {
    param([string[]]$Arguments)
    & $pwsh -NoProfile -NonInteractive -File $installer @Arguments 2>&1 | Out-Host
    return $LASTEXITCODE
}

function Get-UserPath {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment')
    if ($null -eq $key) { return '' }
    try {
        return [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    } finally {
        $key.Dispose()
    }
}

function Restore-UserPath {
    param([string]$Value, [string]$Kind)
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    if ($null -eq $key) { return }
    try {
        if ($null -eq $Value) {
            $key.DeleteValue('Path', $false)
        } elseif ($Kind -eq 'ExpandString') {
            $key.SetValue('Path', $Value, [Microsoft.Win32.RegistryValueKind]::ExpandString)
        } else {
            $key.SetValue('Path', $Value, [Microsoft.Win32.RegistryValueKind]::String)
        }
    } finally {
        $key.Dispose()
    }
}

function Get-TreeHash {
    param([string]$Dir)
    $lines = @()
    foreach ($item in @(Get-ChildItem -LiteralPath $Dir -Recurse -Force | Sort-Object FullName)) {
        $rel = $item.FullName.Substring($Dir.Length).TrimStart('\', '/')
        if ($item.PSIsContainer) {
            $lines += "D $rel"
        } else {
            $lines += "F $rel $($item.Length) $((Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash)"
        }
    }
    return ($lines -join "`n")
}

function Get-PackageDir {
    param([string]$Path)
    New-Item -ItemType Directory -Force -Path $Path | Out-Null
    foreach ($name in $expected) {
        Copy-Item -LiteralPath (Join-Path $dist $name) -Destination (Join-Path $Path $name)
    }
}

function New-PackageZip {
    param([string]$PkgDir, [string]$ZipPath)
    if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
    Compress-Archive -Path (Join-Path $PkgDir '*') -DestinationPath $ZipPath
}

function Set-ChecksumFile {
    param([string]$ChecksumPath, [string]$ZipPath)
    $name = Split-Path -Leaf $ZipPath
    $hash = (Get-FileHash -LiteralPath $ZipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    Set-Content -LiteralPath $ChecksumPath -Value "$hash  $name" -Encoding ascii
}

$origKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment')
$origPathKind = ''
$origPathValue = $null
if ($null -ne $origKey) {
    $names = @($origKey.GetValueNames())
    if ($names -contains 'Path') {
        $origPathValue = [string]$origKey.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $origPathKind = [string]$origKey.GetValueKind('Path')
    }
    $origKey.Dispose()
}

try {
    $pkg = Join-Path $root 'pkg'
    $installRoot = Join-Path $root 'install'
    $startMenu = Join-Path $root 'startmenu'
    $desktop = Join-Path $root 'desktop'
    New-Item -ItemType Directory -Force -Path $root, $installRoot, $startMenu, $desktop | Out-Null
    Get-PackageDir -Path $pkg

    # Unrelated content in the destination must survive install, upgrade and uninstall.
    $unrelatedFile = Join-Path $installRoot 'keep-me.txt'
    $unrelatedDir = Join-Path $installRoot 'notes'
    New-Item -ItemType Directory -Force -Path $unrelatedDir | Out-Null
    Set-Content -LiteralPath $unrelatedFile -Value 'unrelated file' -Encoding ascii
    Set-Content -LiteralPath (Join-Path $unrelatedDir 'todo.txt') -Value 'unrelated folder' -Encoding ascii

    $pathBefore = Get-UserPath

    # --- 1. install from a release ZIP with SHA256SUMS -----------------------
    $zip0 = Join-Path $root 'leech-0.9.0-windows-x64.zip'
    New-PackageZip -PkgDir $pkg -ZipPath $zip0
    Set-ChecksumFile -ChecksumPath (Join-Path $root 'SHA256SUMS') -ZipPath $zip0

    $rc = Invoke-Installer @('-Source', $zip0, '-InstallRoot', $installRoot, '-StartMenuDir', $startMenu, '-DesktopDir', $desktop)
    Check 'install from release ZIP succeeds' { $rc -eq 0 }
    Check 'install copies every listed file' { @($expected | Where-Object { Test-Path -LiteralPath (Join-Path $installRoot $_) -PathType Leaf }).Count -eq $expected.Count }
    Check 'install keeps unrelated file' { (Get-Content -LiteralPath $unrelatedFile -Raw).Trim() -eq 'unrelated file' }
    Check 'install keeps unrelated folder' { (Get-Content -LiteralPath (Join-Path $unrelatedDir 'todo.txt') -Raw).Trim() -eq 'unrelated folder' }
    Check 'install creates Start Menu shortcut' { Test-Path -LiteralPath (Join-Path $startMenu 'Leech.lnk') -PathType Leaf }
    Check 'Desktop shortcut is opt-in' { -not (Test-Path -LiteralPath (Join-Path $desktop 'Leech.lnk')) }
    Check 'PATH is untouched without -AddToPath' { (Get-UserPath) -eq $pathBefore }

    # --- 2. upgrade from an extracted package folder --------------------------
    Set-Content -LiteralPath (Join-Path $pkg 'README.md') -Value 'upgraded readme' -Encoding ascii
    $rc = Invoke-Installer @('-Source', $pkg, '-InstallRoot', $installRoot, '-StartMenuDir', $startMenu, '-DesktopDir', $desktop)
    Check 'upgrade from folder succeeds' { $rc -eq 0 }
    Check 'upgrade replaces a listed file' { (Get-Content -LiteralPath (Join-Path $installRoot 'README.md') -Raw).Trim() -eq 'upgraded readme' }
    Check 'upgrade keeps unrelated file' { Test-Path -LiteralPath $unrelatedFile -PathType Leaf }

    # --- 3. refused upgrades leave the install folder untouched ---------------
    $snapshot = Get-TreeHash -Dir $installRoot

    $badRoot = Join-Path $root 'bad-checksum'
    $badPkg = Join-Path $badRoot 'pkg'
    Get-PackageDir -Path $badPkg
    Set-Content -LiteralPath (Join-Path $badPkg 'README.md') -Value 'tampered readme' -Encoding ascii
    $zipBad = Join-Path $badRoot 'leech-0.9.1-windows-x64.zip'
    New-PackageZip -PkgDir $badPkg -ZipPath $zipBad
    Set-ChecksumFile -ChecksumPath (Join-Path $badRoot 'SHA256SUMS') -ZipPath $zipBad
    [IO.File]::AppendAllText($zipBad, 'x')

    $rc = Invoke-Installer @('-Source', $zipBad, '-InstallRoot', $installRoot, '-StartMenuDir', $startMenu, '-DesktopDir', $desktop)
    Check 'tampered ZIP is refused' { $rc -ne 0 }
    Check 'refused checksum leaves install folder untouched' { (Get-TreeHash -Dir $installRoot) -eq $snapshot }

    $noSumRoot = Join-Path $root 'no-checksum'
    $noSumPkg = Join-Path $noSumRoot 'pkg'
    Get-PackageDir -Path $noSumPkg
    $zipNoSum = Join-Path $noSumRoot 'leech-0.9.2-windows-x64.zip'
    New-PackageZip -PkgDir $noSumPkg -ZipPath $zipNoSum
    $rc = Invoke-Installer @('-Source', $zipNoSum, '-InstallRoot', $installRoot, '-StartMenuDir', $startMenu, '-DesktopDir', $desktop)
    Check 'ZIP without SHA256SUMS is refused' { $rc -ne 0 }
    Check 'missing checksum leaves install folder untouched' { (Get-TreeHash -Dir $installRoot) -eq $snapshot }

    $extraPkg = Join-Path $root 'extra-pkg'
    Get-PackageDir -Path $extraPkg
    Set-Content -LiteralPath (Join-Path $extraPkg 'unexpected.txt') -Value 'not part of the package' -Encoding ascii
    $rc = Invoke-Installer @('-Source', $extraPkg, '-InstallRoot', $installRoot, '-StartMenuDir', $startMenu, '-DesktopDir', $desktop)
    Check 'package with an unknown file is refused' { $rc -ne 0 }
    Check 'unexpected layout leaves install folder untouched' { (Get-TreeHash -Dir $installRoot) -eq $snapshot }

    # --- 4. install refused while Leech is running ----------------------------
    $installedExe = Join-Path $installRoot 'Leech.exe'
    $started = $null
    try {
        $started = Start-Process -FilePath $installedExe -ArgumentList "`"$root`"" -PassThru
        $deadline = (Get-Date).AddSeconds(15)
        while ((Get-Date) -lt $deadline -and -not (Get-Process -Name 'Leech' -ErrorAction SilentlyContinue)) {
            Start-Sleep -Milliseconds 250
        }
        if (Get-Process -Name 'Leech' -ErrorAction SilentlyContinue) {
            $rc = Invoke-Installer @('-Source', $pkg, '-InstallRoot', $installRoot, '-StartMenuDir', $startMenu, '-DesktopDir', $desktop)
            Check 'install while Leech is running is refused' { $rc -ne 0 }
            Check 'running refusal keeps the installed README' { (Get-Content -LiteralPath (Join-Path $installRoot 'README.md') -Raw).Trim() -eq 'upgraded readme' }
        } else {
            Write-Host 'SKIP running-Leech refusal check (process did not stay up)'
        }
    } finally {
        Get-Process -Name 'Leech' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }

    # --- 5. Desktop shortcut and PATH are opt-in ------------------------------
    $rc = Invoke-Installer @('-Source', $pkg, '-InstallRoot', $installRoot, '-StartMenuDir', $startMenu, '-DesktopDir', $desktop, '-DesktopShortcut')
    Check 'install with -DesktopShortcut succeeds' { $rc -eq 0 }
    Check '-DesktopShortcut creates the shortcut' { Test-Path -LiteralPath (Join-Path $desktop 'Leech.lnk') -PathType Leaf }
    Check 'PATH still untouched without -AddToPath' { (Get-UserPath) -eq $pathBefore }

    $rc = Invoke-Installer @('-Source', $pkg, '-InstallRoot', $installRoot, '-StartMenuDir', $startMenu, '-DesktopDir', $desktop, '-DesktopShortcut', '-AddToPath')
    Check 'install with -AddToPath succeeds' { $rc -eq 0 }
    Check '-AddToPath adds the install folder' { @((Get-UserPath) -split ';') -contains $installRoot }

    # --- 6. uninstall ---------------------------------------------------------
    $rc = Invoke-Installer @('-Uninstall', '-InstallRoot', $installRoot, '-StartMenuDir', $startMenu, '-DesktopDir', $desktop)
    Check 'uninstall succeeds' { $rc -eq 0 }
    Check 'uninstall removes the listed files' { @($expected | Where-Object { Test-Path -LiteralPath (Join-Path $installRoot $_) }).Count -eq 0 }
    Check 'uninstall removes the Start Menu shortcut' { -not (Test-Path -LiteralPath (Join-Path $startMenu 'Leech.lnk')) }
    Check 'uninstall removes the Desktop shortcut' { -not (Test-Path -LiteralPath (Join-Path $desktop 'Leech.lnk')) }
    Check 'uninstall removes the PATH entry' { -not (@((Get-UserPath) -split ';') -contains $installRoot) }
    Check 'uninstall keeps the unrelated file' { (Get-Content -LiteralPath $unrelatedFile -Raw).Trim() -eq 'unrelated file' }
    Check 'uninstall keeps the unrelated folder' { (Get-Content -LiteralPath (Join-Path $unrelatedDir 'todo.txt') -Raw).Trim() -eq 'unrelated folder' }
    Check 'uninstall keeps a non-empty install folder' { Test-Path -LiteralPath $installRoot -PathType Container }

    $rc = Invoke-Installer @('-Uninstall', '-InstallRoot', $installRoot, '-StartMenuDir', $startMenu, '-DesktopDir', $desktop)
    Check 'second uninstall is a no-op' { $rc -eq 0 }
} finally {
    Get-Process -Name 'Leech' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Restore-UserPath -Value $origPathValue -Kind $origPathKind
    if (Test-Path -LiteralPath $root) {
        Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
    }
}

if ($failures -gt 0) {
    throw "$failures installer test(s) failed."
}
Write-Host 'All installer tests passed.'
