#Requires -Version 7.4
[CmdletBinding(DefaultParameterSetName = 'Compare')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Compare')] [string]$Baseline,
    [Parameter(Mandatory, ParameterSetName = 'Compare')]
    [Parameter(Mandatory, ParameterSetName = 'Single')] [string]$Candidate,
    [Parameter(Mandatory, ParameterSetName = 'Prepare')] [switch]$Prepare,
    [Parameter(Mandatory, ParameterSetName = 'Single')] [string]$Root,
    [Parameter(Mandatory, ParameterSetName = 'Prepare')]
    [Parameter(Mandatory, ParameterSetName = 'Single')] [ValidateSet('wide', 'deep')] [string]$Layout,
    [Parameter(ParameterSetName = 'Compare')]
    [Parameter(Mandatory, ParameterSetName = 'Prepare')]
    [Parameter(Mandatory, ParameterSetName = 'Single')]
    [ValidateRange(1, 1000000)] [int]$Files = 100000,
    [Parameter(ParameterSetName = 'Compare')]
    [ValidateRange(1, 99)] [int]$Samples = 5,
    [Parameter(ParameterSetName = 'Compare')] [switch]$Smoke
)

$ErrorActionPreference = 'Stop'
if ($PSCmdlet.ParameterSetName -eq 'Prepare' -and !$Prepare) { throw 'Specify -Prepare to create a fixture' }

function Get-Executable($path) {
    $exe = Get-Item -LiteralPath $path
    if ($exe -isnot [IO.FileInfo] -or $exe.Extension -ne '.exe') { throw 'Expected a Leech executable' }
    $exe.FullName
}
function Assert-Ntfs($path) {
    $drive = [IO.DriveInfo]::new($path)
    if ($drive.DriveType -ne 'Fixed' -or $drive.DriveFormat -ne 'NTFS') { throw 'Use a local NTFS directory' }
}

function Measure-Scan($exe, $root, $expectedNodes) {
    $start = [Diagnostics.ProcessStartInfo]::new($exe)
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.ArgumentList.Add($root)
    $start.ArgumentList.Add('--time')
    $process = [Diagnostics.Process]::Start($start)
    try {
        $output = $process.StandardOutput.ReadToEndAsync()
        $errors = $process.StandardError.ReadToEndAsync()
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $peak = 0L
        while (!$process.HasExited) {
            if ($clock.Elapsed.TotalMinutes -ge 5) { throw 'Scan timed out' }
            if (!$Smoke) {
                $process.Refresh()
                try { $peak = [Math]::Max($peak, $process.PrivateMemorySize64) }
                catch { if (!$process.HasExited) { throw } }
            }
            if ($process.WaitForExit(1)) { break }
        }
        if ($process.ExitCode -ne 0 -or $errors.Result) { throw "Scan failed ($($process.ExitCode)): $($errors.Result)" }
        if ($output.Result -notmatch '^([\d,]+) files, ([\d,]+) nodes, 0 private,.*\r?\nread (\d+) ms, finish (\d+) ms' -or
            [int]$Matches[1].Replace(',', '') -ne $Files -or
            [int]$Matches[2].Replace(',', '') -ne $expectedNodes) { throw 'Incomplete scan' }
        if ($Smoke) { return }
        if (!$peak) { throw 'No memory sample, increase the file count' }
        @{ Read = [long]$Matches[3]; Finish = [long]$Matches[4]; Private = $peak }
    } finally {
        if (!$process.HasExited) { $process.Kill(); $process.WaitForExit() }
        $process.Dispose()
    }
}

function Median($values) {
    $sorted = @($values | Sort-Object)
    ($sorted[[Math]::Floor(($Samples - 1) / 2)] + $sorted[[Math]::Floor($Samples / 2)]) / 2
}

$batch = [Math]::Ceiling($Files / 100)
if ($Root) {
    $tree = Get-Item -LiteralPath $Root
    if ($tree -isnot [IO.DirectoryInfo]) { throw 'Expected a local fixture directory' }
    for ($parent = $tree; $parent; $parent = $parent.Parent) {
        if ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Use a fixture path without reparse points' }
    }
    Assert-Ntfs $tree.FullName
    $nodes = if ($Layout -eq 'deep') { 1 + [Math]::Ceiling($Files / $batch) } else { 1 }
    $scan = Measure-Scan (Get-Executable $Candidate) $tree.FullName $nodes
    [pscustomobject]@{
        Layout = $Layout
        Files = $Files
        Samples = 1
        ReadMs = $scan.Read
        FinishMs = $scan.Finish
        PeakPrivateBytes = $scan.Private
    }
    return
}

$temp = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath([IO.Path]::GetTempPath()))
Assert-Ntfs $temp
if (!$Prepare) { $executables = @((Get-Executable $Baseline), (Get-Executable $Candidate)) }
$layouts = if ($Prepare) { $Layout } else { 'wide', 'deep' }
foreach ($layout in $layouts) {
    $tree = [IO.Directory]::CreateTempSubdirectory('leech-')
    $keep = $false
    try {
        $folder = $tree.FullName
        $nodes = 1
        for ($i = 0; $i -lt $Files; $i++) {
            if ($layout -eq 'deep' -and $i % $batch -eq 0) {
                $folder = [IO.Directory]::CreateDirectory("$folder\d").FullName
                $nodes++
            }
            [IO.File]::WriteAllText("$folder\$i", 'x')
        }
        if ($Prepare) {
            $keep = $true
            return $tree.FullName
        }
        $runs = @(@(), @())
        for ($i = 0; $i -le $Samples; $i++) {
            foreach ($index in ($i % 2), (1 - $i % 2)) {
                $scan = Measure-Scan $executables[$index] $tree.FullName $nodes
                if ($i -and !$Smoke) { $runs[$index] += $scan }
            }
        }
        if ($Smoke) {
            Write-Host "Validated $layout layout with $Files files and a node count of $nodes"
            continue
        }
        $results = foreach ($index in 0, 1) {
            $set = $runs[$index]
            [pscustomobject]@{
                Layout = $layout
                Files = $Files
                Samples = $Samples
                Build = ('baseline', 'candidate')[$index]
                ReadMs = Median $set.Read
                FinishMs = Median $set.Finish
                PeakPrivateBytes = ($set.Private | Measure-Object -Maximum).Maximum
            }
        }
        $results
        if ($results[1].ReadMs -gt 1.10 * $results[0].ReadMs) { Write-Warning "$layout read median increased by over 10%" }
        if ($results[1].PeakPrivateBytes -gt 1.15 * $results[0].PeakPrivateBytes) { Write-Warning "$layout peak private memory increased by over 15%" }
    } finally {
        if (!$keep) {
            $tree.Refresh()
            if ($tree.Parent.FullName -ne $temp -or $tree.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected benchmark directory' }
            $tree.Delete($true)
        }
    }
}
