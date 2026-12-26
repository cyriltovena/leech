#Requires -Version 7.4
param(
    [Parameter(Mandatory)] [string]$Baseline,
    [Parameter(Mandatory)] [string]$Candidate,
    [ValidateRange(1, 1000000)] [int]$Files = 100000,
    [ValidateRange(1, 99)] [int]$Samples = 5
)

$ErrorActionPreference = 'Stop'
$executables = @($Baseline, $Candidate) | ForEach-Object {
    $exe = Get-Item -LiteralPath $_
    if ($exe -isnot [IO.FileInfo] -or $exe.Extension -ne '.exe') { throw 'Expected a Leech executable' }
    $exe.FullName
}
$temp = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath([IO.Path]::GetTempPath()))
$drive = [IO.DriveInfo]::new($temp)
if ($drive.DriveType -ne 'Fixed' -or $drive.DriveFormat -ne 'NTFS') { throw 'Use a local NTFS temp directory' }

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
            $process.Refresh()
            try { $peak = [Math]::Max($peak, $process.PrivateMemorySize64) }
            catch { if (!$process.HasExited) { throw } }
            if ($process.WaitForExit(1)) { break }
        }
        if ($process.ExitCode -ne 0 -or $errors.Result) { throw "Scan failed ($($process.ExitCode)): $($errors.Result)" }
        if ($output.Result -notmatch '^([\d,]+) files, ([\d,]+) nodes, 0 private,.*\r?\nread (\d+) ms, finish (\d+) ms' -or
            [int]$Matches[1].Replace(',', '') -ne $Files -or
            [int]$Matches[2].Replace(',', '') -ne $expectedNodes) { throw 'Incomplete scan' }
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

foreach ($layout in 'wide', 'deep') {
    $tree = [IO.Directory]::CreateTempSubdirectory('leech-')
    try {
        $folder = $tree.FullName
        $nodes = 1
        $batch = [Math]::Ceiling($Files / 100)
        for ($i = 0; $i -lt $Files; $i++) {
            if ($layout -eq 'deep' -and $i % $batch -eq 0) {
                $folder = [IO.Directory]::CreateDirectory("$folder\d").FullName
                $nodes++
            }
            [IO.File]::WriteAllText("$folder\$i", 'x')
        }
        $runs = @(@(), @())
        for ($i = 0; $i -le $Samples; $i++) {
            foreach ($index in ($i % 2), (1 - $i % 2)) {
                $scan = Measure-Scan $executables[$index] $tree.FullName $nodes
                if ($i) { $runs[$index] += $scan }
            }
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
        $tree.Refresh()
        if ($tree.Parent.FullName -ne $temp -or $tree.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected benchmark directory' }
        $tree.Delete($true)
    }
}
