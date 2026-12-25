#!/bin/sh
# A temporary HOME isolates the summary, but no longer limits the scan.
# Run the synthetic This Mac tests with blood test for a fixture-only check.
set -eu
test "$(uname -s)" = Darwin
if [ "${1:-}" != "--this-mac" ]; then
    echo "Usage: $0 --this-mac [binary] (reads the Mac data volume)" >&2
    exit 2
fi
exe=${2:-./leech}
HOME=$(mktemp -d "${TMPDIR:-/tmp}/leech-menu.XXXXXXXX")
export HOME
trap 'rm -rf "$HOME"' EXIT
state="$HOME/Library/Application Support/com.github.cyriltovena.leech"
mkdir -p "$state"
echo "old home scan" > "$state/summary.plist"
"$exe" --menu-scan
summary="$state/this-mac.plist"
plutil -lint "$summary"
test "$(plutil -extract cleanup raw "$summary")" -ge 0
test "$(plutil -extract trash raw "$summary")" -ge 0
test "$(plutil -extract free raw "$summary")" -ge 0
test "$(cat "$state/summary.plist")" = "old home scan"
