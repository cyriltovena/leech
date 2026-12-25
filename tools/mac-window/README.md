# Drive the Leech window on macOS

An optional tool for checking a change in the real window by hand. No build, test or workflow runs it. `blood test` covers the rules; this covers what the user sees and what happens on disk.

It needs an Apple silicon Mac, the Xcode Command Line Tools and the Blood version that `package.blood` pins. Set `BLOOD` to the compiler's path when `blood` is not on `PATH`. The app that runs the shell needs Accessibility permission, and Screen Recording permission for pictures.

```sh
v=tools/mac-window/window.sh
"$v" build
"$v" start
sample=$("$v" sample)
"$v" doctor
```

`"$v" help` lists the commands and `"$v" tree` lists the names in the window. `shot` saves a picture and its text in `dist/mac-window/evidence/`. Run `"$v" stop` at the end, and after a failure too.

## What it can touch

- `start` creates a 64 MB disk image and mounts it under `/private/tmp`. Leech opens on sample folders there, so cleanup moves them to the Trash of that image.
- Leech runs with an empty `HOME` in `dist/mac-window/run/home`. Your files and the menu bar estimate stay out of reach.
- `stop` detaches a volume only when `hdiutil` still ties its device and mount point to the image that `start` attached. It never forces. If the volume is in use or is another one, it stays mounted and `stop` reports why.

`tools/mac-window/mount-test.sh` proves the last point with a second image. It needs no build or permissions.

**Do not point Leech at real files to drive a cleanup.** Large files and folders in the home folder can be selected and moved to the Trash. The sample is outside the home folder, so there they are for inspection only. `blood test` covers selecting personal files.

## Checks

Run the blocks in order after `start`. Every command exits with an error when its result is wrong.

Scan, locate and go back up:

```sh
"$v" expect "3 folders to review"
"$v" expect "16 MB in sample"
"$v" scan | grep "16 MB, 13 MB bloat in 3 items"
"$v" refute "photos"
"$v" refute "guarded"
"$v" press "crate Rust builds"
"$v" press "Locate"
"$v" expect "›"
"$v" key escape
"$v" key escape
"$v" refute "›"
"$v" shot scan
```

Search and filters:

```sh
"$v" type "old-shop"
"$v" expect "1–1 of 1"
"$v" type ""
"$v" press "3 mo"
"$v" expect "1 folder to review"
"$v" press "Any" 2
"$v" press "Rust builds"
"$v" expect "1 selected"
"$v" press "Reset"
"$v" expect "3 folders to review"
```

Worktrees are for inspection only:

```sh
"$v" press "Worktrees"
"$v" press "side Git worktrees"
"$v" refute "Move to Trash"
"$v" press "Check local Git"
"$v" expect "No cached remote contains HEAD"
"$v" refute "Keep · inspect local files"
echo draft > "$sample/side/draft.txt"
"$v" press "Check local Git"
"$v" expect "Keep · inspect local files"
"$v" press "Close"
"$v" press "Cleanup"
```

Largest files, which the sample offers for inspection only:

```sh
"$v" press "3D"
"$v" press "photo.raw"
"$v" expect "photo.raw · 2 MB"
"$v" press "Inspect selected file"
"$v" expect "Protected item or outside your home folder."
"$v" refute "Select for Trash"
"$v" shot largest-files
"$v" press "Close"
"$v" press "Flat"
```

A folder replaced after the scan stays, then two folders move together:

```sh
"$v" press "crate Rust builds"
"$v" press "Move to Trash"
mv "$sample/crate/target" "$sample/crate/original"
mkdir "$sample/crate/target"
"$v" press "Confirm move to Trash"
"$v" expect "Rescan before cleanup"
test -d "$sample/crate/target" && test -f "$sample/crate/original/unit.o"
"$v" press "Close"
"$v" check "shop node_modules"
"$v" check "old-shop node_modules"
"$v" press "Review"
"$v" shot cleanup-review
"$v" press "Move 2 folders to Trash"
"$v" expect "9 MB moved to Trash."
test ! -e "$sample/shop/node_modules" && test ! -e "$sample/old-shop/node_modules"
```

The driver cannot click map tiles, turn the 3D view or check a GitHub pull request.
