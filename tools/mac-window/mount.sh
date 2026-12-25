# Attaches one disk image and detaches only that image. Sourced by window.sh and mount-test.sh.
# The caller sets `state`, a physical path (pwd -P), and defines `fail`.
# shellcheck shell=bash disable=SC2154
image="$state/sample.dmg"
record="$state/mount"

# Prints "DEVICE<tab>MOUNT POINT" for each mounted volume of our image. Fails if hdiutil cannot answer.
image_mounts() {
    local info="$state/info.plist" images entities i j device point
    hdiutil info -plist > "$info" 2>/dev/null || return 1
    images=$(plutil -extract images raw "$info") || return 1
    for ((i = 0; i < images; i++)); do
        [ "$(plutil -extract "images.$i.image-path" raw "$info" 2>/dev/null)" = "$image" ] || continue
        entities=$(plutil -extract "images.$i.system-entities" raw "$info") || return 1
        for ((j = 0; j < entities; j++)); do
            point=$(plutil -extract "images.$i.system-entities.$j.mount-point" raw "$info" 2>/dev/null) || continue
            device=$(plutil -extract "images.$i.system-entities.$j.dev-entry" raw "$info") || return 1
            printf '%s\t%s\n' "$device" "$point"
        done
    done
}

# Reads what this run attached into `device` and `volume`.
read_record() {
    device='' volume=''
    [ -f "$record" ] && IFS=$'\t' read -r device volume < "$record" && [ -n "$device" ] && [ -n "$volume" ]
}

# True when the volume at our mount point is the one this run attached.
# The second check catches another volume mounted on top of ours.
owns_mount() {
    read_record || return 1
    [ "$(image_mounts)" = "$device"$'\t'"$volume" ] &&
        [ "$(stat -f /dev/%Sd "$volume" 2>/dev/null)" = "$device" ]
}

is_mount_point() { [ -d "$1" ] && [ "$(stat -f %d "$1")" != "$(stat -f %d "$(dirname "$1")")" ]; }

mount_image() {
    local mounts
    [ ! -e "$record" ] || fail "an earlier sample is still recorded in $record. Run stop first"
    mounts=$(image_mounts) || fail "hdiutil cannot list the attached images"
    [ -z "$mounts" ] || fail "$image is attached but this tool has no record of it. Eject it yourself: $mounts"
    rm -f "$image"
    hdiutil create -quiet -size 64m -fs APFS -volname leech-window "$image" || fail "cannot create $image"
    # Outside the home folder, where Leech offers no personal file or folder for the Trash.
    volume=$(mktemp -d /private/tmp/leech-window.XXXXXXXX)
    if ! hdiutil attach -plist -nobrowse -mountpoint "$volume" "$image" > "$state/attach.plist" 2> "$state/attach.log"; then
        rmdir "$volume"
        fail "cannot attach $image: $(cat "$state/attach.log")"
    fi
    local entities j
    entities=$(plutil -extract system-entities raw "$state/attach.plist")
    for ((j = 0; j < entities; j++)); do
        [ "$(plutil -extract "system-entities.$j.mount-point" raw "$state/attach.plist" 2>/dev/null)" = "$volume" ] || continue
        device=$(plutil -extract "system-entities.$j.dev-entry" raw "$state/attach.plist")
        printf '%s\t%s\n' "$device" "$volume" > "$record"
    done
    owns_mount || fail "cannot confirm that $volume holds $image. Nothing was written to it"
}

# Never forces. On any doubt the mount, the image and the record all stay for a later try.
unmount_image() {
    local mounts
    if [ ! -e "$record" ]; then
        # An interrupted start can attach the image before it writes the record.
        mounts=$(image_mounts) || fail "hdiutil cannot list the attached images"
        [ -z "$mounts" ] || fail "$image is still attached but this tool has no record of it. Eject it yourself: $mounts"
        return 0
    fi
    read_record || fail "cannot read $record. Nothing was detached"
    mounts=$(image_mounts) || fail "hdiutil cannot list the attached images. Nothing was detached"
    if [ -z "$mounts" ] && ! is_mount_point "$volume"; then
        : # Someone already ejected our image.
    elif owns_mount; then
        hdiutil detach "$device" > "$state/detach.log" 2>&1 ||
            fail "cannot detach $device at $volume, so it stays mounted. Close what uses it and run stop again. $(cat "$state/detach.log")"
    else
        fail "the volume at $volume is not the one this run attached as $device. Nothing was detached"
    fi
    if [ -d "$volume" ]; then rmdir "$volume" || fail "$volume is not empty, so it was left in place"; fi
    rm -f "$record" "$image"
}
