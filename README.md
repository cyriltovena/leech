# Leech 🩸

**[Explore the interactive disk map →](https://leech-mac.vercel.app/)**

A native disk explorer written with [Blood](https://github.com/anomalyco/blood). Leech uses Metal on macOS, Vulkan on Linux and Direct3D 12 on Windows.

## Install with Homebrew

On macOS 15 or later, the [formula](https://github.com/cyriltovena/homebrew-tap) provides the app and the terminal command for Intel and Apple silicon. Quit Leech and its menu bar helper before you switch. If you installed the cask, run `brew uninstall --cask cyriltovena/tap/cyriltovena-leech` first. Move any manual copy out of Applications.

```sh
brew install cyriltovena/tap/leech && leech --link-app
```

Open Leech from your Applications folder, Raycast or Spotlight. The link in `~/Applications` follows upgrades and never replaces an existing app. If you already use the formula, upgrade it and run `leech --link-app` once.

Run `leech "$HOME"` to scan your home folder or `leech /` for **This Mac**. macOS can restrict access to some folders. Leech reports skipped folders. Press **⌘R** to rescan.

The Mac app has an ad hoc signature and no Apple notarization. macOS can block the first launch.

- **Upgrade** — Quit Leech and its menu bar helper. Run `brew update`, then `brew upgrade cyriltovena/tap/leech`.
- **Uninstall** — Turn off **Start at login** and quit both processes. Run `leech --unlink-app && brew uninstall cyriltovena/tap/leech`.

<details>
<summary><strong>Alternative: install the app only</strong></summary>

Use `brew install --cask cyriltovena/tap/cyriltovena-leech` for a copy in `/Applications` without the terminal command. Choose just one method. Use `brew upgrade --cask cyriltovena/tap/cyriltovena-leech` to update or `brew uninstall --cask cyriltovena/tap/cyriltovena-leech` to remove it.

</details>

## Mac updates

In the map window, choose **Leech → Check for Updates…** to see the latest stable [GitHub release](https://github.com/cyriltovena/leech/releases) and its plain-text notes. [Transfusion](https://github.com/cyriltovena/transfusion) checks the running copy. No scan data goes to GitHub. [View the update panel](docs/updates.png).

For a verified Homebrew install, Leech checks the cask or formula with `brew info` when a newer release exists. **Install Update** uses Homebrew only if the unpinned package matches the release. A separately signed direct app can use Sparkle. Loose binaries, pinned packages and unsupported apps keep the release link.

Updates are manual by default. Select **Automatically install updates when Leech is idle** to check when the map opens and daily while it stays open. Clear the checkbox to stop future automatic updates. Leech waits for scans, worktree checks and cleanup before it starts an install or restart. Choose **Update Ready… → Restart Leech** when you are ready.

## Mac menu bar

Choose **Leech → Show Leech in Menu Bar**, or run `leech --menu-bar`. Click the drop to check the free space on your startup disk. [View the panel](docs/menu-bar.png). The value refreshes once a minute, when the Mac wakes and when you open the panel. You can close the map without stopping the menu bar.

- **Scan now** scans **This Mac** once, using the same data volume as `leech /`. You can cancel the scan. A completed **This Mac** map scan also updates the estimate. Scans of individual folders leave it unchanged. Opening the panel never starts a scan.
- **Cleanup estimate** counts suggested folders before map filters. The meter shows used space in burgundy, the cleanup estimate in bright red and free space in white. It excludes personal selections, Git worktrees and the Trash. A partial scan missed some paths. The estimate can differ from the space you recover.
- **Review in Leech** opens the **This Mac** map. Moving items to the Trash clears the old estimate. Emptying the Trash is separate.
- **Start at login** is optional in the packaged app. **Quit menu bar** stops the current session.

Leech stores only the summary, the scan time and a free space reading in `~/Library/Application Support/com.github.cyriltovena.leech`. It suggests a new scan if available space drops by at least 10 GB. It never schedules a background disk scan.

## Linux with Nix

From this checkout, run the graphical explorer or print a scan summary:

```sh
nix run .
nix run . -- "$HOME" --time
```

Leech starts in your home directory. If it is unavailable, Leech starts at the filesystem root. An explicit path takes priority.

To add Leech to your application menu, run `nix profile install .` from this checkout. Desktops that register folder handlers from your profile can also offer Leech in a folder's **Open With** menu. To scan a folder directly from the command line, run `nix run . -- /path/to/folder`.

Use **Folder…** (`Ctrl+O`) to choose a directory, **Home** to return to your home directory, or **Volumes** to scan a different mount. The picker uses Zenity. **Reveal** asks the desktop file manager to select the item and falls back to opening its parent.

The flake supplies Blood 0.0.25, Clang, wgpu-native and the desktop tools. The graphical view needs a Vulkan driver and a Wayland or X11 session. On x86-64 the Blood compiler requires x86-64-v3. Tested on x86-64 NixOS with Wayland.

The Nix build enables liquid tiles and the 3D view through Vulkan. If a material cannot load, Leech falls back to flat tiles or hides the 3D control. The flake applies `tools/blood-ui-linux-materials.patch` to the pinned Blood UI at compile time. Use `nix develop` or `scripts/build-linux.sh` (Clang 19 or later) for local builds; the stock Linux UI lacks the material registration function. Scans count allocated blocks, skip mounted subdirectories and do not follow directory symlinks. Scan each mounted volume separately. Reflinks can count more than once. The desktop actions use xdg-open and GIO Trash.

The Linux scan lists the Nix store, Cargo registry and Git downloads, Flatpak installations and common distribution package caches for inspection. These totals include installed software and shared data. Leech disables Trash for those trees and their enclosing caches. Use the owning package manager to check what can be removed.

For local development with Blood 0.0.25 already installed, run `nix develop`, then `blood pkg fetch` and `blood test`.

To smoke-test the packaged renderer without a desktop session, run:

```sh
nix build
python3 tools/linux-smoke.py result/bin/leech
```

The smoke needs Python 3 and a Vulkan driver. To use Mesa's software driver (Lavapipe), set `VK_DRIVER_FILES` to the path of its `lvp_icd` JSON file before running the script. The script checks scan totals and the 2D cleanup tile, then opens 3D on a second sample and verifies cutaway shading rather than just a complete frame.

## Linux release tarball

Prebuilt Linux archives (`leech-<version>-linux-x86_64.tar.gz`, `leech-<version>-linux-arm64.tar.gz`, and `SHA256SUMS-linux`) are published from [Releases](https://github.com/cyriltovena/leech/releases) by the [Linux release workflow](.github/workflows/linux-release.yml). They include the same liquid tiles and 3D view as the Nix build, with the same Vulkan, Wayland or X11, and x86-64-v3 requirements. Install Zenity for the **Folder…** picker.

Verify the checksum and Sigstore build provenance with the GitHub CLI before running a tarball:

```sh
sha256sum --ignore-missing -c SHA256SUMS-linux
gh attestation verify "leech-<version>-linux-x86_64.tar.gz" \
  --repo cyriltovena/leech \
  --signer-workflow cyriltovena/leech/.github/workflows/linux-release.yml \
  --source-ref "refs/tags/v<version>" \
  --deny-self-hosted-runners
```

### AppImage

The same release also publishes AppImages (`leech-<version>-linux-x86_64.AppImage` and `leech-<version>-linux-arm64.AppImage`) with the same bundled `libwgpu_native.so`, Vulkan, Wayland or X11, and x86-64-v3 requirements. Install Zenity for the **Folder…** picker.

```sh
chmod +x "leech-<version>-linux-x86_64.AppImage"
./"leech-<version>-linux-x86_64.AppImage"
```

If FUSE is unavailable, run with `--appimage-extract-and-run`.

Verify the checksum and Sigstore build provenance before running an AppImage:

```sh
sha256sum --ignore-missing -c SHA256SUMS-linux
gh attestation verify "leech-<version>-linux-x86_64.AppImage" \
  --repo cyriltovena/leech \
  --signer-workflow cyriltovena/leech/.github/workflows/linux-release.yml \
  --source-ref "refs/tags/v<version>" \
  --deny-self-hosted-runners
```

On Arch Linux, use the Linux release tarball above when available. The [Arch PKGBUILD](packaging/arch/README.md) is a historical example pinned to Leech 0.1.2 and Blood 0.0.22.

### Optional Cachix binary cache

Leech builds from source by default and does not configure or trust any Cachix cache. If your repository maintainer publishes a cache, get its URL and signing public key from a source you trust. To opt in, add both to your Nix configuration (replace the placeholders and keep your existing entries):

```conf
extra-substituters = https://<cache-name>.cachix.org
extra-trusted-public-keys = <cache-signing-public-key>
```

On a multi-user Nix installation, ask your administrator to add these to the daemon configuration if your user cannot set them. A cache hit requires the same `x86_64-linux` package output and locked dependencies as a published build. If that output is not cached, `nix run .` can still build it locally.

To publish from your own repository, create a Cachix cache you control and a write token scoped to that cache. In GitHub's Actions settings, set the repository variable `LEECH_CACHIX_CACHE` to the cache name (not a URL) and the repository secret `CACHIX_AUTH_TOKEN` to the token. Only enable this in a repository where you trust the people who can push to `main` or edit workflows.

The Linux workflow uploads the tested package and its runtime dependencies only after a successful build and scan/Vulkan smoke test on a push to `main` or a manual **Linux** run from `main`. Pull requests, tags and other branches do not publish. Leave the variable unset or remove it to disable publication; when it is set, a missing token or failed upload fails the workflow.

## Windows preview

Use Windows 10 or 11 on a processor that supports x86-64-v3. AVX2 alone is insufficient. Download the Windows ZIP from [Releases](https://github.com/cyriltovena/leech/releases). Compare the ZIP's SHA-256 with its entry in `SHA256SUMS` before extracting it. The preview is unsigned.

Open **Leech.exe** to scan your user profile. If the profile is unavailable, Leech starts on the system drive. If Windows reports a missing VCRUNTIME140.dll, install or repair the [Microsoft Visual C++ x64 runtime](https://aka.ms/vc14/vc_redist.x64.exe) and retry. See the [Windows ZIP release checks](docs/windows-zip.md) for verification, upgrades and removal.

Choose **This PC** to see drives, **Folder…** (`Ctrl+O`) to start at the current folder, or **Home** to return to your profile. Select a drive or folder and click **Scan**. Leech keeps your current map if you cancel or the folder is inaccessible. You can also drag a folder onto the executable or pass a path in PowerShell.

```powershell
.\Leech.exe "D:\Projects"
```

**Manual updates** — Some releases omit Windows. [v0.1.11](https://github.com/cyriltovena/leech/releases/tag/v0.1.11) includes `leech-0.1.11-windows-x64.zip` and `SHA256SUMS`. Quit Leech and extract the verified ZIP into a new folder. Keep the previous folder until the new copy opens and scans correctly.

**Rescan** (`Ctrl+R`) scans the entire map again and refreshes the scan time and free space. In **Flat**, open a subfolder and press `Ctrl+Shift+R` to scan only that folder and its contents. It becomes the new map root. Use **Folder…** to reopen a parent. If the folder or drive is unavailable, Leech keeps the current map.

The Windows preview includes the live map, the 3D view, search, filters, worktree inspection and **Show in File Explorer**. Leech skips reparse points and offline placeholders. The sizes are logical file lengths, so sparse files and hard links can inflate totals. The map compiles its shaders with the `d3dcompiler_47.dll` that ships with Windows. If that fails, Leech draws flat tiles or hides the 3D control.

Use **Copy Path** (`Ctrl+Shift+C`) to copy the full path of the item in the inspector. From the 3D file list, choose **Inspect selected file** first. With the inspector closed, the shortcut copies the current folder’s path.

### Windows cleanup

Click **Cleanup…** to see all current results across pages. The dialog shows the total and how many folders are eligible. If you picked a matching folder, it appears first and is checked if eligible. **Select all** checks all eligible folders, including those below the visible rows. **Review only** rows explain why they cannot be selected. **Clear all** unchecks the selection. Scroll or drag the scrollbar to review the full paths. The scrollbar fades when idle. **Cancel** or Escape closes the review without changing files.

![Windows cleanup dialog with one cache selected](docs/windows-cleanup.png)

- **Move to Recycle Bin** lets you restore the folder from Windows. If the drive cannot recycle it, Leech reports the failure and never retries as a permanent deletion.
- **Delete permanently…** opens a [second confirmation](docs/windows-delete-confirmation.png). **Delete forever** removes the selected folders and their contents without using the Recycle Bin. This cannot be undone. **Back** returns to the selection.

The desktop scan records cache identities on fixed local NTFS drives. Leech checks that `CACHEDIR.TAG` is a regular file starting with the exact 43-byte signature. A tag alone never authorizes cleanup. Scan roots, individual files, incomplete caches, configured Cargo targets and caches containing Git checkouts, linked worktrees or bare repositories stay out of cleanup.

Cleanup uses the paths from the original scan without checking their identities or contents again. **If a folder changes or is replaced, cleanup can remove the replacement and any new files.** Close applications that might change these folders and rescan if needed. Permanent deletion processes up to four folders at a time. Recycling runs one folder at a time. The dialog shows each folder's status and counts finished and failed operations. If a permanent deletion fails partway through, rescan to see what remains.

For an unprotected, tagged cache already in the scan, a local Cargo project’s `build.target-dir` can identify a direct child of the project or its parent as a Rust build. Names must match exactly. The directory may be shared. Leech does not follow the configured path or infer past environment or command-line overrides.

## Explore your disk

Leech draws the disk as it scans. Larger tiles use more space. Red shows folders worth a closer look, such as build output, package caches and local model downloads. On the flat map, file extensions set the glass color. Videos use plum, images use rose, audio uses violet, archives and disk images use amber, and documents use taupe. Other files and folders use neutral glass. These colors do not affect cleanup.

On macOS and Windows, move the pointer over a file to light up the veins in the glass. The footer shows the path and size of the tile under the pointer.

![Leech flat map with sample files and three folders to review](docs/treemap.jpg)

Switch to **3D** to follow a large file through its parent folders. Each layer has its own size scale.

![Leech showing the path from a sample workspace to node_modules](docs/leech.png)

## Find and review files and folders

- Search by path or category. Combine categories with size and age filters. **Matches only** resizes the map to show the results.
- Click a file or a folder title to inspect it. Double-click a folder to enter it. Press Escape to clear your selection or go up a level.
- On macOS, right-click or Control-click for the context menu. **Open** enters a folder in Leech. The sidebar **Open** button (⌘O) opens it in Finder. **Reveal** selects the item in Finder. **Copy Path** (⌥⌘C) copies the full path.
- On the macOS **All files** map, ⌘-click to add or remove items. Select a folder or its contents, never both. Press Delete or choose **Move to Trash…** to review paths and the total size. Use **Back** to edit the list. Only the final confirmation moves items.
- Manual cleanup covers eligible local folders and large files in your home folder. A folder includes all its contents. Leech blocks system locations, standard home folders themselves, hidden paths, app bundles, detected Git checkouts, shared files and incomplete folders. Use Xcode to manage simulator runtimes.

![Leech showing a folder and a file in the cleanup review](docs/review.jpg)

- On macOS and Linux, in **Cleanup**, check multiple folders across pages. In 3D, open **Review folders** first. Select **Review** to see the paths and combined size. Use **Back** to edit the selection.
- Click **This Mac** to clear the file trace and return to the root. Drag the 3D map to turn it.

**Check each path before you move it.** Leech uses file and folder names to identify cleanup candidates. A match can still contain files you need. On macOS, the confirmation moves the selected files or folders to the Trash. Each move can succeed or fail independently. Leech never empties the Trash. The size estimate can differ from the space you recover.

## Git worktrees

On Windows, a **Partial scan** reports how many folders had skipped entries or read errors. A junction passed as the scan root counts as skipped. If a folder is incomplete and no file sizes are available, the map says so. Incomplete worktrees keep their scanned sizes on the map and stay out of Git review.

Worktrees are for inspection only. Run Git checks only on repositories you trust. Local checks use cached remote information. The optional GitHub check uses an authenticated `gh` CLI to look up the commit and pull requests on GitHub. Leech does not fetch, push or remove worktrees.

## Build for Windows

Use Blood 0.0.25 on Linux or macOS to generate the Windows build files.

```sh
blood pkg fetch
blood build leech.main --release --emit-ir --target x86_64-pc-windows-msvc -o ir-win
```

Copy the Blood distribution license and notices into that directory as shown in the [Windows workflow](.github/workflows/windows.yml). Transfer the directory and checkout to Windows. Run `./tools/windows.ps1` in PowerShell 7 with Clang, LLD, llvm-rc and the Visual Studio C++ tools. The script builds the app, checks the version of Leech.exe against updates.blood and tests a scan and two Direct3D frames, one of them in 3D.

The Windows checks sample map pixels on the WARP software adapter. The unfolded cutaway must show at least 32 distinct levels of deep red. The workflow saves both BGRA frames on failure.

The pinned Blood UI has no custom Direct3D shaders. The script applies `tools/blood-ui-windows-materials.patch` to the copy of the UI sources in `ir-win` before it compiles them. The patch is specific to the pinned revision, so review it when you upgrade Blood. A plain `blood build` on Windows skips the patch and draws flat tiles.

### Windows scan benchmark

Run the opt-in comparison in PowerShell 7.4 or later with two trusted builds on the same machine. Use a local NTFS temp directory with enough space for a million small files.

```powershell
foreach ($count in 100000, 1000000) {
    ./tools/windows-benchmark.ps1 -Baseline ./preview/Leech.exe -Candidate ./dist/Leech.exe -Files $count
}
```

Each layout gets a fresh temporary tree of one-byte files. The wide layout puts all files in the root. The deep layout spreads them evenly along a chain of 100 directories. Both builds scan the same tree with `--time` before cleanup. The first pair warms the cache. Five measured pairs alternate which build runs first. The script checks file and directory counts and reports median read and finish times in milliseconds and the highest sampled private memory in bytes. Short scans can miss the peak.

Record the build IDs, Windows build, CPU, RAM, storage model and sample count with the aggregate results. Investigate increases above 10% in median read time or 15% in sampled peak private memory before setting CI limits.

Windows CI uses `-Smoke` with 100 files per layout and one measured pair to check scan output and counts without reporting performance.

For separate cold trials, prepare one fixture before rebooting. Save the returned path locally and keep the tree intact across trials.

```powershell
./tools/windows-benchmark.ps1 -Prepare -Layout deep -Files 100000
```

After each fresh boot, set `$fixture` to that path and run one trusted build, alternating builds between boots. Match the layout and file count used during preparation.

```powershell
./tools/windows-benchmark.ps1 -Candidate ./dist/Leech.exe -Root $fixture -Layout deep -Files 100000
```

The script reads the existing tree once without warming it up, writing to it or deleting it. Only the operator can attest to the cache conditions. Record them with each result and remove the prepared fixture manually after the trials.

For UI trials, use the same GPU, driver, window size and map view. Measure the 95th percentile of intervals between presented frames during the scan. In separate trials, time cancellation from the cancel action until the scan worker joins. Report the method and sample counts for each trial.

## Build for macOS

Use an Apple silicon Mac with macOS 15 or later, Xcode Command Line Tools 16.3 or later and [Blood](https://blood-lang.org). The project pins Blood 0.0.25 and the UI library revision.

```sh
git clone https://github.com/cyriltovena/leech.git
cd leech
export BLOOD_TOOLCHAIN=0.0.25
blood pkg fetch
blood build leech.main --release -o leech
./leech "$HOME"
```

## Build a local macOS app

The package script builds a universal app for Intel and Apple silicon Macs on macOS 15 or later. Run it on Apple silicon.

```sh
BLOOD_TOOLCHAIN=0.0.25 ./scripts/package-macos.sh
mkdir -p "$HOME/Applications"
mv -i dist/Leech.app "$HOME/Applications/"
```

For upgrades, quit Leech and replace the previous app in Finder. Press **⌘Space** and type **Leech** to open it. Launching without a folder starts the This Mac scan. To scope a scan, use `open -n "$HOME/Applications/Leech.app" --args "$HOME/Documents"`.

Pass an existing macOS release executable to preserve its architectures and skip compilation, for example `./scripts/package-macos.sh ./leech`. The app is ad hoc signed for local use. Public distribution requires separate signing and notarization for normal Gatekeeper acceptance.

## Development

On Windows x64 use Blood 0.0.25, Git for Windows, Clang and the Visual Studio C++ tools. Run `blood pkg fetch` first. Windows CI lists tests guarded for other platforms with `blood test --list --tag macos,linux`, then runs `blood test --skip-tag macos --skip-tag linux`. The separate packaged app checks cover junctions and Direct3D.

```sh
blood test
blood check
blood lint
```

Run `./leech "$HOME" --time` to print scan statistics without opening a window. The optional `--render` mode writes raw BGRA frames to standard output. Use sample folders for recordings because paths and file names are visible.

On Windows, `Leech.exe "D:\Projects" --time --recheck` collects cache identities during the timed scan and rechecks eligible caches after timing ends. Plain `--time` skips both steps. The second pass verifies each cache root’s path and NTFS identity, then compares Git markers and the scanned inventory. Configured Cargo targets stay unverified because their configuration can live outside the cache. Replacing a subfolder with an identical inventory, changing small files without affecting their totals or changing a marker after its check can go undetected. This check never moves files.

[MIT license](LICENSE)

## Homebrew release

Set `VERSION` in `updates.blood` for both the standalone binary and the app bundle. Run `./scripts/release-macos.sh` on Apple silicon with the pinned Blood toolchain. Set `BLOOD_ROOT` to its install directory if needed. Attach both universal archives (the CLI and the separate `-app.tar.gz` bundle) and both checksums from `dist/` to the matching stable GitHub release. The formula and cask both use the app archive. The CLI archive is available for standalone use. The tap checks for updates twice an hour.

Keep both Homebrew archives free of Sparkle and the Transfusion plug-in. For a direct distribution, use [Transfusion’s separate staging and signing steps](https://github.com/cyriltovena/transfusion/tree/v0.1.0-alpha.9#release-automation-for-direct-apps) on a copy of `dist/Leech.app` with repository `cyriltovena/leech`. Keep the direct ZIP and signed feed separate from the tap archives.
