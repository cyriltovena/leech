#!/bin/bash
# Proves that window.sh detaches only the image it attached and never forces. Needs no Leech build,
# window or permissions. It mounts throwaway images and removes them again.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
state=$(cd "$(mktemp -d /private/tmp/leech-mount-test.XXXXXXXX)" && pwd -P)
other_device='' holder=''
fail() { echo "mount-test: $*" >&2; exit 1; }
# shellcheck source=tools/mac-window/mount.sh
. "$here/mount.sh"

finish() {
    local code=$?
    trap - EXIT
    if [ -n "$holder" ]; then kill "$holder" 2>/dev/null || true; wait "$holder" 2>/dev/null || true; fi
    if [ -n "$other_device" ]; then hdiutil detach -quiet "$other_device" || code=1; fi
    if [ -e "$record" ]; then (unmount_image) || code=1; fi
    if [ "$code" = 0 ]; then rm -rf "$state"; else echo "mount-test: kept $state" >&2; fi
    exit "$code"
}
trap finish EXIT

attach_other() {
    hdiutil attach -plist -nobrowse -mountpoint "$1" "$state/other.dmg" > "$state/other.plist" 2>/dev/null
    other_device=$(plutil -extract system-entities.0.dev-entry raw "$state/other.plist")
}
other_is_safe() { [ "$(cat "$1/keep.txt")" = keep ] || fail "$2: the other volume was detached"; }
refuses() {
    local want=$1 out
    if out=$( (unmount_image) 2>&1); then fail "expected a refusal: $want"; fi
    case "$out" in *"$want"*) ;; *) fail "expected '$want', got '$out'" ;; esac
    [ -e "$record" ] && [ -e "$image" ] || fail "a refusal must keep the record and the image"
}

hdiutil create -quiet -size 10m -fs APFS -volname leech-other "$state/other.dmg"
mkdir "$state/other"
attach_other "$state/other"
echo keep > "$state/other/keep.txt"

mount_image
unmount_image
[ ! -e "$volume" ] && [ ! -e "$image" ] && [ ! -e "$record" ] || fail "stop left something behind"
other_is_safe "$state/other" "normal stop"
echo "ok  stop detaches its own image and leaves another one attached"

mount_image
cp "$record" "$state/good"
printf '%s\t%s\n' "$(stat -f /dev/%Sd "$state/other")" "$volume" > "$record"
refuses "is not the one this run attached"
other_is_safe "$state/other" "stale device"
cp "$state/good" "$record"
echo "ok  a record that names another volume's device is refused"

rm "$record"
if out=$( (unmount_image) 2>&1); then fail "stop must report an image without a record"; fi
case "$out" in *"no record of it"*"$device"*) ;; *) fail "unexpected report: $out" ;; esac
cp "$state/good" "$record"
owns_mount || fail "an image without a record must stay mounted"
echo "ok  an attached image without a record is reported, not ignored"

sleep 60 > "$volume/busy" & holder=$!
until [ -e "$volume/busy" ]; do sleep 0.1; done
refuses "stays mounted"
owns_mount || fail "a failed detach must leave the volume mounted"
kill "$holder"; wait "$holder" 2>/dev/null || true; holder=''
echo "ok  a volume in use stays mounted and the failure is reported"

hdiutil detach -quiet "$device"
hdiutil detach -quiet "$other_device"; other_device=''
mkdir -p "$volume"
attach_other "$volume"
refuses "is not the one this run attached"
other_is_safe "$volume" "same mount point"
hdiutil detach -quiet "$other_device"; other_device=''
echo "ok  another volume at the same mount point stays attached"

unmount_image
[ ! -e "$record" ] || fail "an image that is already ejected must clear the record"
echo "ok  stop succeeds when the image is already ejected"
