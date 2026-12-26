# Run from the checkout with the Blood Windows IR in ir-win.
$ErrorActionPreference = 'Stop'
$ir = (Resolve-Path ir-win).Path
# Add custom shader slots to the staged copy of the Blood UI library. The pinned package and the
# builds for other platforms stay on upstream. Start from the upstream copy on every run.
$ui = @(Get-ChildItem "$ir/native" -Recurse -Filter d3d12_win.c)
if ($ui.Count -ne 1) { throw 'Expected one staged copy of the Blood UI library' }
$ui = $ui[0].Directory.Parent.FullName
$upstream = "$ir/ui-upstream"
if (Test-Path $upstream) { Remove-Item $ui -Recurse -Force } else { Move-Item $ui $upstream }
Copy-Item $upstream $ui -Recurse
# A checkout can convert the patch to CRLF. The staged sources use LF.
$patch = [IO.File]::ReadAllText((Resolve-Path tools/blood-ui-windows-materials.patch).Path).Replace("`r`n", "`n")
[IO.File]::WriteAllText("$ir/ui.patch", $patch)
$target = [IO.Path]::GetRelativePath($PWD.Path, $ui).Replace('\', '/')
git -c core.autocrlf=false apply --verbose --directory=$target "$ir/ui.patch"
if ($LASTEXITCODE -ne 0 -or !(Test-Path "$ui/win/materials.hlsl")) { throw 'The Blood UI patch does not match the staged sources' }
# Blood's bootstrap script only links the standard library. Add pkg/ui's Win32 libraries.
$script = Get-Content "$ir/bootstrap.ps1" -Raw
$libs = 'd3d12 dxgi dwrite dcomp dwmapi imm32 ole32 oleaut32 shell32 uuid dxguid user32 gdi32'
$extra = ($libs.Split(' ') | ForEach-Object { "'-l$_'" }) -join ' '
$marker = 'blood0.res @sysLibs'
if (!$script.Contains($marker)) { throw 'Unknown Blood link command' }
$script.Replace($marker, "$marker $extra '-Wl,/subsystem:windows,/entry:mainCRTStartup'") |
    Set-Content "$ir/link.ps1" -Encoding utf8NoBOM
& "$ir/link.ps1"
$dist = (New-Item -ItemType Directory -Force dist).FullName
$exe = Join-Path $dist Leech.exe
Copy-Item "$ir/blood0.exe" $exe
Copy-Item LICENSE, README.md, "$ir/THIRD-PARTY-NOTICES.md", "$ir/UNICODE-LICENSE.txt" $dist
Copy-Item "$ir/LICENSE" "$dist/Blood-LICENSE.txt"

# Test a project path outside the protected AppData Temp. Include spaces, Unicode and a loop.
$sample = Join-Path $ir "LibraryClients test é $([guid]::NewGuid())"
$modules = (New-Item -Type Directory -Path "$sample/node_modules" -Force).FullName
[IO.File]::WriteAllText("$sample/package.json", '{}')
[IO.File]::WriteAllBytes("$modules/bundle.js", [byte[]]::new(2000000))
$null = New-Item -Type Directory -Force -Path "$sample/valid/target", "$sample/ordinary/target", "$sample/ordinary/Cargo.toml"
[IO.File]::WriteAllText("$sample/valid/Cargo.toml", '[package]')
[IO.File]::WriteAllText("$sample/valid/target/unit.o", 'valid')
[IO.File]::WriteAllText("$sample/ordinary/target/unit.o", 'no')
New-Item -Type Junction -Path "$sample/loop" -Target $sample | Out-Null
function Invoke-LeechTest([string]$Arguments, [string]$OutputPath) {
    $process = Start-Process $exe -ArgumentList "`"$sample`" $Arguments" -PassThru -RedirectStandardOutput $OutputPath
    if (!$process.WaitForExit(60000)) { $process.Kill(); throw "Timeout for $Arguments" }
    if ($process.ExitCode -ne 0) { throw "Leech failed for $Arguments with exit code $($process.ExitCode)" }
}
Invoke-LeechTest '--time' "$ir/scan.txt"
$result = Get-Content "$ir/scan.txt" -Raw
Write-Host $result
if ($result -notmatch '^5 files,' -or $result -notmatch '2 items' -or $result -notmatch 'node_modules' -or $result -notmatch '(?m)^\s*5 B\t1\tRust builds\s*$') {
    throw 'Unexpected scan total or cleanup category'
}
if ($result -notmatch '(?m)^Sizes are logical file lengths, not estimates of space freed\.\r?$') { throw 'Missing Windows logical size explanation' }
$checkout = (New-Item -Type Directory -Path "$sample/feature").FullName
[IO.File]::WriteAllText("$checkout/.git", 'gitdir: C:\example\.git\worktrees\feature')
# A skipped child hides only the enclosing cache, not its fully scanned sibling.
$null = New-Item -ItemType Directory -Path "$modules/package"
$null = New-Item -ItemType Junction -Path "$modules/package/opaque" -Target "$sample/valid"
Invoke-LeechTest '--time' "$ir/worktree.txt"
$partial = Get-Content "$ir/worktree.txt" -Raw
if ($partial -match '(?m)^.*\tnode_modules\s*$' -or $partial -notmatch '(?m)^\s*5 B\t1\tRust builds\s*$' -or $partial -notmatch '^6 files, [^\r\n]*\b0 private,') {
    throw 'A skipped subtree must exclude its enclosing cache without hiding the unaffected Rust build or adding a permission failure'
}
if ($partial -notmatch '1 linked worktrees') { throw 'Worktree not recognized' }
# Cargo aliases belong to the containing directory, not to the volume or the scan root.
& {
    $sample = Join-Path $ir ("leech-cargo-case-" + [guid]::NewGuid())
    foreach ($row in @(@('canonical','Cargo.toml','target',1), @('manifest','CARGO.TOML','target',2),
                       @('output','Cargo.toml','TARGET',4), @('both','CaRgO.ToMl','TaRgEt',8),
                       @('directory','CARGO.TOML','target',16), @('not-manifest','Cargo.toml','TARGET',32))) {
        $project = Join-Path $sample $row[0]
        $target = (New-Item -ItemType Directory -Path "$project/$($row[2])" -Force).FullName
        if ($row[3] -ge 16) { $null = New-Item -ItemType Directory -Path "$project/$($row[1])" }
        else { [IO.File]::WriteAllText("$project/$($row[1])", '[package]') }
        [IO.File]::WriteAllBytes("$target/object", [byte[]]::new($row[3]))
    }
    if (![IO.File]::Exists("$sample/manifest/Cargo.toml") -or ![IO.Directory]::Exists("$sample/output/target")) { throw 'This smoke needs an ordinary case-insensitive directory' }
    Invoke-LeechTest '--time' "$ir/cargo-case.txt"
    if ((Get-Content "$ir/cargo-case.txt" -Raw) -notmatch '(?m)^\s*15 B\t4\tRust builds\s*$') { throw 'Cargo name case or manifest type changed the scan totals' }
}

# A tag must be a regular file with the exact prefix. Invalid entries still count as files and bytes.
& {
    $sample = Join-Path $ir ("leech-tags-" + [guid]::NewGuid())
    $tag = 'Signature: 8a477f597d28d172789f06886806bc55'
    foreach ($dir in 'good','short','wrong/target','folder/CACHEDIR.TAG','cargo/target',
                     'plain/sub/.GiT','linked/sub','bare/sub/Refs','bare/sub/OBJECTS') {
        $null = New-Item -ItemType Directory -Force -Path "$sample/$dir"
    }
    # Neither a tag nor a familiar cache name overrides a nested Git repository.
    foreach ($dir in 'plain','linked','bare') { [IO.File]::WriteAllText("$sample/$dir/CACHEDIR.TAG", $tag) }
    [IO.File]::WriteAllText("$sample/linked/sub/.git", 'gitdir: C:\example\.git\worktrees\feature')
    [IO.File]::WriteAllText("$sample/bare/sub/head", 'ref: refs/heads/main')
    [IO.File]::WriteAllText("$sample/good/CACHEDIR.TAG", "$tag#")
    [IO.File]::WriteAllText("$sample/short/CACHEDIR.TAG", $tag.Substring(0, 42))
    [IO.File]::WriteAllText("$sample/wrong/target/CACHEDIR.TAG", $tag.Substring(0, 42) + '0')
    [IO.File]::WriteAllText("$sample/folder/x", 'x')
    [IO.File]::WriteAllText("$sample/cargo/Cargo.toml", '')
    [IO.File]::WriteAllText("$sample/cargo/target/CACHEDIR.TAG", 'x')
    Invoke-LeechTest '--time' "$ir/tags.txt"
    $out = Get-Content "$ir/tags.txt" -Raw
    $inventory = '^11 files, \d+ nodes, 0 private, 321 B, '
    if ($out -notmatch ($inventory + '45 B bloat in 2 items') -or $out -notmatch '1 linked worktrees' -or
        $out -notmatch '(?m)^\s*44 B\t1\tApp caches\s*$' -or $out -notmatch '(?m)^\s*1 B\t1\tRust builds\s*$') {
        throw 'Bad cache tag classification or inventory'
    }
    Invoke-LeechTest '--time --recheck' "$ir/recheck.txt"
    if ($out -match 'Cache recheck' -or (Get-Content "$ir/recheck.txt" -Raw) -notmatch 'Cache recheck: 2 of 2 matched the scan\. Cleanup disabled\.') {
        throw 'Expected a read-only recheck of the two eligible caches only when requested'
    }
    $lock = [IO.File]::Open("$sample/good/CACHEDIR.TAG", 'Open', 'Read', 'None')
    try {
        Invoke-LeechTest '--time' "$ir/locked-tag.txt"
        if ((Get-Content "$ir/locked-tag.txt" -Raw) -notmatch ($inventory + '1 B bloat in 1 items')) {
            throw 'A locked tag must not identify a cache or change the inventory'
        }
    } finally { $lock.Dispose() }
}

# A shared target only changes the label of an existing tagged cache.
& {
    $sample = Join-Path $ir ("leech-cargo-config-" + [guid]::NewGuid())
    $tag = 'Signature: 8a477f597d28d172789f06886806bc55'
    foreach ($dir in 'project/.cargo','project/target','other-project/.cargo','shared-cache','other-cache','bad-dir/CACHEDIR.TAG','bad-empty','bad-sig','AppData') {
        $null = New-Item -ItemType Directory -Force -Path "$sample/$dir"
    }
    foreach ($f in @(
        @('project/Cargo.toml', '[workspace]'), @('other-project/Cargo.toml', '[package]'), @('project/target/a', 'a'),
        @('project/.cargo/config.toml', 'build.target-dir = "../shared-cache"'), @('other-project/.cargo/config.toml', 'build.target-dir = "../shared-cache"'),
        @('shared-cache/CACHEDIR.TAG', $tag), @('other-cache/CACHEDIR.TAG', $tag), @('AppData/CACHEDIR.TAG', $tag),
        @('bad-empty/CACHEDIR.TAG', ''), @('bad-sig/CACHEDIR.TAG', 'Signature: 00000000000000000000000000000000')
    )) { [IO.File]::WriteAllText("$sample/$($f[0])", $f[1]) }
    foreach ($b in @(@('shared-cache/a', 10), @('other-cache/b', 30), @('bad-dir/x', 10), @('bad-empty/x', 20))) {
        [IO.File]::WriteAllBytes("$sample/$($b[0])", [byte[]]::new($b[1]))
    }
    foreach ($case in @(
        @('', '', 'configured.txt', '54 B\t2', '116 B\t2', 'Configured target not identified'),
        @('project/.cargo/config', '[build', 'shared.txt', '54 B\t2', '116 B\t2', 'Shared target must remain identified by another valid project'),
        @('other-project/.cargo/config', '[build', 'legacy.txt', '1 B\t1', '169 B\t3', 'Ambiguous or invalid declaration must keep both original categories'),
        @('project/.cargo/config', "build.target-dir = '../bad-dir'", 'protected-cargo.txt', '1 B\t1', '169 B\t3', 'Invalid or protected cache bad-dir reclassified as a Rust build'),
        @('project/.cargo/config', "build.target-dir = '../bad-empty'", 'protected-cargo.txt', '1 B\t1', '169 B\t3', 'Invalid or protected cache bad-empty reclassified as a Rust build'),
        @('project/.cargo/config', "build.target-dir = '../bad-sig'", 'protected-cargo.txt', '1 B\t1', '169 B\t3', 'Invalid or protected cache bad-sig reclassified as a Rust build'),
        @('project/.cargo/config', "build.target-dir = '../AppData'", 'protected-cargo.txt', '1 B\t1', '169 B\t3', 'Invalid or protected cache AppData reclassified as a Rust build')
    )) {
        if ($case[0]) { [IO.File]::WriteAllText("$sample/$($case[0])", $case[1]) }
        Invoke-LeechTest '--time' "$ir/$($case[2])"
        $out = Get-Content "$ir/$($case[2])" -Raw
        if ($out -notmatch "(?m)^\s*$($case[3])\tRust builds\s*$" -or $out -notmatch "(?m)^\s*$($case[4])\tApp caches\s*$") { throw $case[5] }
    }
}

# Use the software Direct3D adapter on runners without a physical GPU.
$env:BLOOD_UI_FORCE_WARP = '1'
[IO.File]::WriteAllBytes("$sample/video.bin", [byte[]]::new(3000000))
Invoke-LeechTest '--render 2 2.03 10 120' "$ir/frame.bgra"
if ((Get-Item "$ir/frame.bgra").Length -lt 1440*900*4) { throw 'Missing offscreen frame' }
# A scripted scene exits with 6 unless the vessel, halo and cutaway shaders all registered.
Invoke-LeechTest '--render 3 3.03 10 180 flow' "$ir/flow.bgra"
if ((Get-Item "$ir/flow.bgra").Length -lt 1440*900*4) { throw 'Missing 3D frame' }

$app = Start-Process $exe -ArgumentList "`"$sample`"" -PassThru
try {
    if (!$app.WaitForInputIdle(30000)) { throw 'The window did not initialize' }
    $app.Refresh()
    if (!$app.MainWindowHandle -or !$app.Responding) { throw 'Missing or unresponsive window' }
    Write-Host "Window ready: $($app.MainWindowTitle)"
    # Invoke the actual header controls. Restrict dialog lookup to this fixture process.
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
    Add-Type -Namespace LeechTest -Name Native -MemberDefinition @'
        [System.Runtime.InteropServices.DllImport("user32.dll")]
        public static extern System.IntPtr GetWindow(System.IntPtr owner, uint command);
'@
    $owner = $app.MainWindowHandle
    $window = [Windows.Automation.AutomationElement]::FromHandle($owner)
    function Wait-LeechButton([string]$Name) {
        $condition = [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty, $Name)
        $timer = [Diagnostics.Stopwatch]::StartNew()
        do {
            $element = $window.FindFirst('Descendants', $condition)
            if ($element -and $element.Current.IsEnabled) { return $element }
            Start-Sleep -Milliseconds 100
        } while ($timer.Elapsed.TotalSeconds -lt 15 -and !$app.HasExited)
        throw "Missing Leech control: $Name"
    }
    foreach ($name in @('This PC', 'Folder…')) {
        $button = Wait-LeechButton $name
        $button.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
        # The modal picker is an owned popup, not necessarily a desktop UIA child.
        $timer = [Diagnostics.Stopwatch]::StartNew()
        do {
            Start-Sleep -Milliseconds 100
            $popup = [LeechTest.Native]::GetWindow($owner, 6) # GW_ENABLEDPOPUP
        } while (($popup -eq [IntPtr]::Zero -or $popup -eq $owner) -and $timer.Elapsed.TotalSeconds -lt 15 -and !$app.HasExited)
        if ($popup -eq [IntPtr]::Zero -or $popup -eq $owner) {
            $labels = $window.FindAll('Descendants', [Windows.Automation.Condition]::TrueCondition) | ForEach-Object { $_.Current.Name }
            throw "No picker for $name. Leech controls: $($labels -join ', ')"
        }
        $dialog = [Windows.Automation.AutomationElement]::FromHandle($popup)
        if ($dialog.Current.ProcessId -ne $app.Id -or $dialog.Current.ClassName -ne '#32770') {
            throw "Unexpected popup: $($dialog.Current.ClassName) $($dialog.Current.Name)"
        }
        $dialog.GetCurrentPattern([Windows.Automation.WindowPattern]::Pattern).Close()
        $null = Wait-LeechButton 'Home'
        Write-Host "Opened and cancelled $name"
    }
    if (!$app.CloseMainWindow() -or !$app.WaitForExit(15000) -or $app.ExitCode -ne 0) {
        throw 'The window did not close normally'
    }
} finally {
    if (!$app.HasExited) { $app.Kill() }
}
# An NTFS filename can contain a UTF-16 code unit that cannot be displayed as UTF-8.
[IO.File]::WriteAllBytes([IO.Path]::Combine($sample, "omitted-$([char]0xD800)"), [byte[]]::new(1))
Invoke-LeechTest '--time' "$ir/partial.txt"
if ((Get-Content "$ir/partial.txt" -Raw) -notmatch '\b1 private,') { throw 'A skipped filename must mark its folder incomplete' }

# Match the reported Rust project from the parent and from the project itself.
$parent = Join-Path $ir "roots-$([guid]::NewGuid())"
$project = Join-Path $parent 'LibraryClients'
$null = New-Item -ItemType Directory -Path "$project/target", "$project/.git" -Force
[IO.File]::WriteAllText("$project/Cargo.toml", '')
[IO.File]::WriteAllBytes("$project/target/build", [byte[]]::new(65536))
foreach ($sample in @($parent, $project)) {
    Invoke-LeechTest '--time' "$ir/rust.txt"
    if ((Get-Content "$ir/rust.txt" -Raw) -notmatch 'Rust builds') { throw "Missing Rust build under $sample" }
}

# A bare Git repository must not qualify as a project root.
$sample = Join-Path $ir "LibraryClients-bare-$([guid]::NewGuid())"
$null = New-Item -ItemType Directory -Path "$sample/refs", "$sample/objects", "$sample/target" -Force
[IO.File]::WriteAllText("$sample/HEAD", 'ref: refs/heads/main')
[IO.File]::WriteAllText("$sample/Cargo.toml", '')
[IO.File]::WriteAllText("$sample/target/file", 'x')
Invoke-LeechTest '--time' "$ir/bare.txt"
if ((Get-Content "$ir/bare.txt" -Raw) -notmatch '^3 files, [^\r\n]*0 B bloat in 0 items') { throw 'Expected a protected bare repository' }

# A skipped Git marker still protects the repository. Never follow its target.
Rename-Item -LiteralPath "$sample/objects" -NewName 'store'
$null = New-Item -Type Junction -Path "$sample/objects" -Target $sample
Invoke-LeechTest '--time' "$ir/bare-link.txt"
if ((Get-Content "$ir/bare-link.txt" -Raw) -notmatch '^3 files, [^\r\n]*0 B bloat in 0 items') { throw 'A junction hid a bare repository' }

# A protected ancestor must still block a direct scan, even with different casing.
foreach ($path in @('AppData/LibraryClients', 'aPpDaTa/libraryClients', 'lIBRary/client', 'Example.APP/client')) {
    $sample = Join-Path $ir "guard-$([guid]::NewGuid())/$path"
    $null = New-Item -ItemType Directory -Path "$sample/node_modules" -Force
    [IO.File]::WriteAllText("$sample/package.json", '{}')
    [IO.File]::WriteAllText("$sample/node_modules/file.js", 'x')
    Invoke-LeechTest '--time' "$ir/protected.txt"
    if ((Get-Content "$ir/protected.txt" -Raw) -notmatch '^2 files, [^\r\n]*0 B bloat in 0 items') { throw "Expected a protected root under $sample" }
}

# A file is not a scan root. Reject it without printing an empty scan report.
$fileRoot = Join-Path $modules 'bundle.js'
$bad = Start-Process $exe -ArgumentList "`"$fileRoot`" --time" -WindowStyle Hidden -PassThru -RedirectStandardOutput "$ir/file-root.out" -RedirectStandardError "$ir/file-root.err"
if (!$bad.WaitForExit(30000)) { $bad.Kill(); throw 'Timed out rejecting a file root' }
if ($bad.ExitCode -ne 1 -or (Get-Item "$ir/file-root.out").Length -ne 0 -or
    [IO.File]::ReadAllText("$ir/file-root.err").Trim() -cne "leech: $($fileRoot.Replace('\','/')) is not a folder") { throw 'Expected a file-root argument error' }
