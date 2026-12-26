param([Parameter(Mandatory)][string]$Dist, [Parameter(Mandatory)][string]$Work)
$ErrorActionPreference = 'Stop'

$root = (New-Item -ItemType Directory -Path $Work).FullName
$candidate = (New-Item -ItemType Directory -Path "$root/candidate").FullName
$name = 'leech-windows-x64.zip'
$zip = Join-Path $candidate $name
$sums = Join-Path $candidate SHA256SUMS
Compress-Archive -Path "$Dist/*" -DestinationPath $zip
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash.ToLowerInvariant()
"$hash  $name" | Set-Content -LiteralPath $sums -Encoding ascii

Write-Host "$hash  $name"

$app = Join-Path $root 'Leech essai é'
$sample = (New-Item -ItemType Directory -Path "$root/Données test").FullName
[IO.File]::WriteAllBytes("$sample/sample.bin", [byte[]]::new(1000))
Expand-Archive -LiteralPath $zip -DestinationPath $app
foreach ($file in 'Leech.exe', 'README.md', 'LICENSE', 'Blood-LICENSE.txt', 'THIRD-PARTY-NOTICES.md', 'UNICODE-LICENSE.txt') {
    if ((Get-FileHash -LiteralPath "$app/$file").Hash -ne (Get-FileHash -LiteralPath "$Dist/$file").Hash) { throw "ZIP changed $file" }
}
$output = Join-Path $root scan.txt
$process = Start-Process "$app/Leech.exe" -WorkingDirectory $app -ArgumentList "`"$sample`" --time" `
    -WindowStyle Hidden -PassThru -RedirectStandardOutput $output
try {
    if (!$process.WaitForExit(60000)) {
        $process.Kill()
        $process.WaitForExit()
        throw 'ZIP scan timed out'
    }
    if ($process.ExitCode -ne 0) { throw "ZIP scan failed with exit code $($process.ExitCode)" }
} finally {
    $process.Dispose()
}
$result = Get-Content -LiteralPath $output -Raw
Write-Host $result
if ($result -notmatch '^1 files, 1 nodes, 0 private, 1 KB,') { throw 'Unexpected ZIP scan totals' }
