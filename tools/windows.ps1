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
# Blood's --emit-ir bootstrap writes blood0.res even when the package defines
# Windows metadata. Keep Leech's version and icon in the linked preview too.
$version = @(Select-String -Path updates.blood -Pattern '^priv const VERSION: str = "([0-9]+\.[0-9]+\.[0-9]+)"$')
if ($version.Count -ne 1) { throw 'Expected one Leech version in updates.blood' }
$version = $version[0].Matches[0].Groups[1].Value + '.0'
[IO.File]::WriteAllText("$ir/version.rc", @"
1 ICON "packaging/Leech.ico"
1 VERSIONINFO
FILEVERSION $($version.Replace('.', ','))
PRODUCTVERSION $($version.Replace('.', ','))
FILETYPE 1
BEGIN
    BLOCK "StringFileInfo"
    BEGIN
        BLOCK "040904B0"
        BEGIN
            VALUE "FileDescription", "Leech"
            VALUE "FileVersion", "$version"
            VALUE "InternalName", "Leech"
            VALUE "OriginalFilename", "Leech.exe"
            VALUE "ProductName", "Leech"
            VALUE "ProductVersion", "$version"
        END
    END
    BLOCK "VarFileInfo"
    BEGIN
        VALUE "Translation", 0x409, 1200
    END
END
"@)
& llvm-rc.exe /FO "$ir/version.res" "$ir/version.rc"
if ($LASTEXITCODE -ne 0) { throw 'Failed to compile Leech version information' }

# Blood 0.0.30 puts RT_VERSION first after the null header. Keep the manifest and any
# other resources byte for byte, including the original alignment and language.
$resources = [IO.File]::ReadAllBytes("$ir/blood0.res")
# Each header starts with the payload size and header size, then ordinal type and ID.
if ([BitConverter]::ToUInt32($resources, 0) -ne 0 -or [BitConverter]::ToUInt32($resources, 4) -ne 32 -or
    [BitConverter]::ToUInt32($resources, 36) -ne 32 -or
    [BitConverter]::ToUInt32($resources, 40) -ne 0x0010FFFF -or [BitConverter]::ToUInt32($resources, 44) -ne 0x0001FFFF) {
    throw 'Unexpected Blood resource layout'
}
$end = 64 + [BitConverter]::ToUInt32($resources, 32)
$end += (4 - $end % 4) % 4
if ($end -eq 64 -or $end -ge $resources.Length) { throw 'Invalid Blood version resource' }
[IO.File]::WriteAllBytes("$ir/remaining.res", $resources[0..31] + $resources[$end..($resources.Length - 1)])
# Blood's bootstrap script only links the standard library. Add pkg/ui's Win32 libraries.
$script = Get-Content "$ir/bootstrap.ps1" -Raw
$libs = 'd3d12 dxgi dwrite dcomp dwmapi imm32 ole32 oleaut32 shell32 uuid dxguid user32 gdi32'
$extra = ($libs.Split(' ') | ForEach-Object { "'-l$_'" }) -join ' '
$marker = 'blood0.res @sysLibs'
if (!$script.Contains($marker)) { throw 'Unknown Blood link command' }
$script.Replace($marker, "version.res remaining.res @sysLibs $extra '-Wl,/subsystem:windows,/entry:mainCRTStartup'") |
    Set-Content "$ir/link.ps1" -Encoding utf8NoBOM
& "$ir/link.ps1"
$dist = (New-Item -ItemType Directory -Force dist).FullName
$exe = Join-Path $dist Leech.exe
Copy-Item "$ir/blood0.exe" $exe
Add-Type -AssemblyName System.Drawing
$icon = [Drawing.Icon]::ExtractAssociatedIcon($exe)
if (!$icon) { throw 'Missing Leech icon' }
$icon.Dispose()
$info = [Diagnostics.FileVersionInfo]::GetVersionInfo($exe)
$fileVersion = "$($info.FileMajorPart).$($info.FileMinorPart).$($info.FileBuildPart).$($info.FilePrivatePart)"
$productVersion = "$($info.ProductMajorPart).$($info.ProductMinorPart).$($info.ProductBuildPart).$($info.ProductPrivatePart)"
if ($info.ProductName -cne 'Leech' -or $info.FileDescription -cne 'Leech' -or
    $info.InternalName -cne 'Leech' -or $info.OriginalFilename -cne 'Leech.exe' -or
    $info.FileVersion -cne $version -or $info.ProductVersion -cne $version -or
    $fileVersion -ne $version -or $productVersion -ne $version) {
    throw "Unexpected Leech.exe version information: $info"
}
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
    $process = Start-Process $exe -ArgumentList "`"$sample`" $Arguments" -WindowStyle Hidden -PassThru -RedirectStandardOutput $OutputPath
    if (!$process.WaitForExit(60000)) { $process.Kill(); $process.WaitForExit(); throw "Timeout for $Arguments" }
    if ($process.ExitCode -ne 0) { throw "Leech failed for $Arguments with exit code $($process.ExitCode)" }
}
& {
    $sample = "$sample/loop"
    Invoke-LeechTest '--time' "$ir/skipped-root.txt"
    $report = Get-Content "$ir/skipped-root.txt" -Raw
    if ($report -notmatch '^0 files, 1 nodes, 0 private,' -or $report -notmatch 'Partial scan: 1 folder with skipped entries, 0 with read errors') {
        throw 'A junction selected as the root must be skipped without reporting an access error'
    }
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
if ($partial -notmatch 'Partial scan: 2 folders with skipped entries, 0 with read errors') { throw 'Missing skipped folders' }
Invoke-LeechTest '--time --recheck' "$ir/partial-recheck.txt"
$review = Get-Content "$ir/partial-recheck.txt" -Raw
if ($review -match '(?m)^.*\tnode_modules\s*$' -or $review -notmatch 'Cache recheck: 1 of 1 matched the scan\. Cleanup disabled\.' -or
    (Get-Item -LiteralPath "$modules/bundle.js").Length -ne 2000000 -or !(Test-Path -LiteralPath "$modules/package/opaque")) {
    throw 'Recheck must skip the incomplete cache, preserve its contents and match the unaffected Rust build'
}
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
& {
    $sample = Join-Path $ir "cutaway-$([guid]::NewGuid())"
    $null = New-Item -ItemType Directory -Force -Path "$sample/project/assets", "$sample/archive"
    [IO.File]::WriteAllBytes("$sample/project/assets/clip.mp4", [byte[]]::new(12MB))
    [IO.File]::WriteAllBytes("$sample/archive/backup.zip", [byte[]]::new(4MB))
    # The tiny scan plays at 100x. The cutaway opens 55 frames after the scan and unfolds over about 50 more.
    Invoke-LeechTest '--render 0.75 0.77 100 45' "$ir/frame.bgra"
    Invoke-LeechTest '--render 2.25 2.27 100 135 flow' "$ir/flow.bgra"
    & "$PSScriptRoot/windows-frames.ps1" "$ir/frame.bgra" "$ir/flow.bgra"
}

# A folder with one small file has no moving tiles to trigger a final redraw.
$small = (New-Item -ItemType Directory -Path "$sample/Données test").FullName
[IO.File]::WriteAllBytes("$small/data.bin", [byte[]]::new(1000))
$app = Start-Process $exe -ArgumentList "`"$small`"" -PassThru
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
    function Wait-LeechElement([string]$Name, [switch]$Gone) {
        $condition = [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty, $Name)
        $timer = [Diagnostics.Stopwatch]::StartNew()
        do {
            $element = $window.FindFirst('Descendants', $condition)
            if ($Gone) { if (!$element) { return } }
            elseif ($element -and $element.Current.IsEnabled) { return $element }
            Start-Sleep -Milliseconds 100
        } while ($timer.Elapsed.TotalSeconds -lt 15 -and !$app.HasExited)
        throw "Timed out waiting for Leech control '$Name' (gone: $Gone)"
    }
    function Invoke-LeechButton([string]$Name) {
        (Wait-LeechElement $Name).GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
    }
    $null = Wait-LeechElement 'Rescan'
    $null = Wait-LeechElement '1 KB in Données test'
    foreach ($name in @('This PC', 'Folder…')) {
        Invoke-LeechButton $name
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
        $null = Wait-LeechElement 'Home'
        Write-Host "Opened and cancelled $name"
    }
    # Keep the tiny-folder check above independent of the 3D scene.
    [IO.File]::WriteAllBytes("$small/clip.mp4", [byte[]]::new(2000000))
    Invoke-LeechButton 'Rescan'
    $null = Wait-LeechElement '2 MB in Données test'
    $null = Wait-LeechElement 'Root since last scan'
    $null = Wait-LeechElement 'Files in root'
    $null = Wait-LeechElement '+2 MB'
    Invoke-LeechButton '3D'
    $null = Wait-LeechElement 'Pause'
    Invoke-LeechButton 'Inspect selected file'
    $null = Wait-LeechElement 'Show in File Explorer'
    Invoke-LeechButton 'Flat'
    Wait-LeechElement 'Pause' -Gone
    $null = Wait-LeechElement 'clip.mp4'
    $null = Wait-LeechElement 'Show in File Explorer'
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
