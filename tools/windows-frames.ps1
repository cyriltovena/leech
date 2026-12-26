param([string]$Frame, [string]$Flow)
$ErrorActionPreference = 'Stop'

# The 1440 x 900 offscreen surface renders at 2x. Sample only the map, as in linux-smoke.py.
foreach ($path in $Frame, $Flow) {
    $pixels = [IO.File]::ReadAllBytes($path)
    if ($pixels.Length -ne 2880*1800*4) { throw "Unexpected frame size for ${path}: $($pixels.Length) bytes" }
    $tiles = 0
    $background = $false
    $reds = [Collections.Generic.HashSet[byte]]::new()
    for ($y = 250; $y -lt 1600; $y += 8) {
        for ($x = 300; $x -lt 1980; $x += 8) {
            $i = 4 * ($y * 2880 + $x)
            if ($pixels[$i+3] -ne 255) { continue }
            $r = $pixels[$i+2]
            $g = $pixels[$i+1]
            $b = $pixels[$i]
            if ($r -gt 40 -and $r -gt $g -and $b -gt $g) { $tiles++ } else { $background = $true }
            if ($r -ge 50 -and $r -le 230 -and $r -gt 2*$g -and $r -gt 2*$b) { $null = $reds.Add($r) }
        }
    }
    if ($path -eq $Frame -and ($tiles -lt 100 -or !$background -or $reds.Count -ge 32)) { throw "Invalid 2D control: $tiles tile samples, $($reds.Count) deep red levels" }
    if ($path -eq $Flow -and $reds.Count -lt 32) { throw "Missing 3D cutaway shading: $($reds.Count) distinct red levels" }
    Write-Host "$path has $tiles colored samples and $($reds.Count) distinct deep red levels"
}
