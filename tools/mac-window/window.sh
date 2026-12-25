#!/bin/bash
# Builds Leech, opens it on sample folders and drives its window. macOS only. Run by hand: see README.md.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd -P)
state="$repo/dist/mac-window/run"
evidence="$repo/dist/mac-window/evidence"
exe="$state/leech"
drive="$state/drive"
blood=${BLOOD:-blood}

usage() {
    cat <<'TEXT'
usage: tools/mac-window/window.sh COMMAND
  build                   compile Leech and the window driver
  start                   mount the sample disk image and open Leech on it
  sample                  print the path of the sample folders
  doctor                  check the build, the sample volume and the window
  tree                    list the text and buttons in the window
  press NAME [NUMBER]     press a button by its name or the start of it
  check NAME              toggle the checkbox of a cleanup row
  type TEXT               replace the text in the search field
  key escape|rescan       press Escape or Command-R
  expect TEXT             wait until the window shows the text
  refute TEXT             wait until the window no longer shows the text
  shot NAME               save the window as a PNG and its text beside it
  scan                    print the scan totals without a window
  frame NAME              render the map to a PNG without a window
  stop                    close Leech, detach the sample volume, keep the evidence
TEXT
}
fail() { echo "window: $*" >&2; exit 1; }
# shellcheck source=tools/mac-window/mount.sh
. "$here/mount.sh"
running() {
    pid=$(cat "$state/pid" 2>/dev/null) || return 1
    # Compare the program too. The system can give an old process id to another program.
    [ "$(ps -p "$pid" -o comm= 2>/dev/null)" = "$exe" ]
}
need_window() { running || fail "Leech is not running. Run: $0 start"; }
need_sample() {
    owns_mount || fail "the sample volume of this run is not mounted. Run: $0 start"
    sample="$volume/sample"
    [ -d "$sample" ] || fail "the sample folders are missing. Run: $0 stop"
}
# A cleanup clears the menu bar estimate in HOME, and HOME decides which personal files can be moved.
leech() { HOME="$state/home" "$exe" "$@"; }
name_ok() { case "${1:-}" in ''|*[!A-Za-z0-9._-]*) fail "give a file name with letters, digits, dots and dashes" ;; esac; }

make_sample() {
    sample="$volume/sample"
    mkdir -p "$sample"/{shop/node_modules/a,old-shop/node_modules/b,crate/target,photos/target,guarded/.next/repo/.git}
    echo '{}' | tee "$sample/shop/package.json" "$sample/old-shop/package.json" >/dev/null
    echo '[package]' > "$sample/crate/Cargo.toml"
    head -c 6000000 /dev/zero > "$sample/shop/node_modules/a/index.js"
    head -c 3000000 /dev/zero > "$sample/old-shop/node_modules/b/index.js"
    head -c 4000000 /dev/zero > "$sample/crate/target/unit.o"
    head -c 2000000 /dev/zero > "$sample/photos/target/photo.raw"
    head -c 1000000 /dev/zero > "$sample/guarded/.next/chunk.js"
    git init -q -b main "$sample/main"
    # The user's own Git hooks must not run on the sample.
    git -C "$sample/main" -c core.hooksPath=/dev/null -c user.name=Leech -c user.email=leech@example.invalid -c commit.gpgsign=false \
        commit -q --allow-empty -m sample
    git -C "$sample/main" -c core.hooksPath=/dev/null worktree add -q -b side "$sample/side"
    find "$sample/old-shop" -exec touch -t 202401010000 {} +
}

command=${1:-}
[ "$#" -gt 0 ] && shift
case "$command" in
build)
    [ "$(uname -s)" = Darwin ] || fail "the window driver needs macOS"
    want=$(sed -n 's/.*toolchain: "\(.*\)".*/\1/p' "$repo/package.blood")
    have=$("$blood" --version | awk '{ print $2 }') || fail "cannot run '$blood'. Set BLOOD to the compiler's path"
    [ "$want" = "$have" ] || fail "package.blood needs Blood $want, found $have. Set BLOOD to the right compiler"
    if running; then fail "Leech is open. Run: $0 stop"; fi
    mkdir -p "$state" "$evidence"
    # Blood keeps the old file and its date when nothing changed, so doctor compares with this instead.
    touch "$state/building"
    swiftc -O "$here/drive.swift" -o "$drive" & swift=$!
    cd "$repo"
    "$blood" pkg fetch
    "$blood" build leech.main --release -o "$exe"
    wait "$swift"
    mv "$state/building" "$state/built"
    ;;
start)
    [ -x "$exe" ] && [ -x "$drive" ] && [ -e "$state/built" ] || fail "nothing to start. Run: $0 build"
    if running; then fail "Leech is already open as process $pid. Drive it or run: $0 stop"; fi
    unmount_image
    mkdir -p "$state/home" "$evidence"
    # Cleanup moves folders to the Trash of their own volume, so this image keeps them out of the user's.
    mount_image
    make_sample
    HOME="$state/home" "$exe" "$sample" > "$state/leech.log" 2>&1 &
    echo "$!" > "$state/pid"
    sleep 0.5
    need_window
    "$drive" "$pid" expect "files in"
    echo "ready	process $pid	$sample"
    ;;
sample)
    need_sample
    echo "$sample"
    ;;
doctor)
    need_window
    need_sample
    stale=$(find "$repo"/*.blood "$repo/package.lock" "$repo"/packaging/*.m "$here/drive.swift" -newer "$state/built" -print)
    [ -z "$stale" ] || fail "these files changed after the build: $stale"
    "$drive" "$pid" expect "files in" >/dev/null
    echo "ok	process $pid	$(git -C "$repo" rev-parse --short HEAD)	$sample"
    ;;
tree|press|check|type|key|expect|refute)
    need_window
    need_sample
    "$drive" "$pid" "$command" "$@"
    ;;
shot)
    need_window
    name_ok "${1:-}"
    id=$("$drive" "$pid" window)
    "$drive" "$pid" tree > "$evidence/$1.txt"
    screencapture -x -o -l"$id" "$evidence/$1.png" || fail "no picture. Allow Screen Recording for the app that runs this shell. The text is in $evidence/$1.txt"
    echo "$evidence/$1.png"
    ;;
scan)
    [ "$#" = 0 ] || fail "scan takes no folder. It reads the sample only"
    need_sample
    leech "$sample" --time
    ;;
frame)
    need_sample
    name_ok "${1:-}"
    leech "$sample" --render 2 2.03 10 120 > "$state/frame.bgra"
    "$drive" png "$state/frame.bgra" "$evidence/$1.png"
    rm "$state/frame.bgra"
    echo "$evidence/$1.png"
    ;;
stop)
    if running; then
        kill "$pid"
        for _ in $(seq 50); do running || break; sleep 0.1; done
        if running; then fail "process $pid did not stop"; fi
    fi
    rm -f "$state/pid"
    unmount_image
    echo "stopped. Evidence: $evidence"
    ;;
*) usage; [ -z "$command" ] || [ "$command" = help ] || exit 2 ;;
esac
