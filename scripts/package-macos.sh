#!/bin/sh
# Build a standalone app for local use. Optionally wrap an existing release.
set -eu
if [ "$#" = 1 ]; then case "$1" in /*) ;; *) set -- "$PWD/$1" ;; esac; fi
cd "$(dirname "$0")/.."
if [ "$#" -gt 1 ]; then
    echo "Usage: $0 [release-binary]" >&2
    exit 2
fi
mkdir -p dist
stage=$(mktemp -d "$PWD/dist/.leech.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Leech.app"
mkdir -p "$app/Contents/MacOS"
exe="$app/Contents/MacOS/Leech"
if [ "$#" = 1 ]; then
    install -m 755 "$1" "$exe"
else
    export BLOOD_CPU=generic MACOSX_DEPLOYMENT_TARGET=15.0
    blood pkg fetch --frozen
    blood build leech.main --release --target macos-arm64 -o "$stage/arm64"
    # Full LTO resolves cross-module references before the Intel linker runs.
    LEECH_MACOS_CC="${BLOOD_CC:-/usr/bin/clang}" BLOOD_CC="$PWD/tools/clang-leech-intel" \
        blood build leech.main --release --target macos-x64 --lto full -o "$stage/x86_64"
    lipo -create "$stage/arm64" "$stage/x86_64" -output "$exe"
    lipo "$exe" -verify_arch arm64
    lipo "$exe" -verify_arch x86_64
fi
# Wrapping an existing single-architecture build is still supported.
architectures=$(lipo -archs "$exe")
for arch in $architectures; do
    case "$arch" in arm64|x86_64) ;; *) echo "Unsupported Mac architecture: $arch" >&2; exit 1 ;; esac
    test "$(xcrun vtool -arch "$arch" -show-build "$exe" | awk '/platform/ { print $2 }')" = MACOS
done
icons="$stage/Leech.iconset"
mkdir -p "$icons" "$app/Contents/Resources"
sips -s format png packaging/Leech.svg --out "$stage/master.png" >/dev/null
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        pixels=$((size * scale))
        suffix=""
        if [ "$scale" = 2 ]; then suffix="@2x"; fi
        sips -z "$pixels" "$pixels" "$stage/master.png" \
            --out "$icons/icon_${size}x${size}${suffix}.png" >/dev/null
    done
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/Leech.icns"
version=$(sed -n 's/^priv const VERSION: str = "\([0-9][0-9.]*\)"$/\1/p' updates.blood)
test -n "$version"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.github.cyriltovena.leech</string>
    <key>CFBundleIconFile</key><string>Leech.icns</string>
    <key>CFBundleName</key><string>Leech</string>
    <key>CFBundleDisplayName</key><string>Leech</string>
    <key>CFBundleExecutable</key><string>Leech</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>12</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
agents="$app/Contents/Library/LaunchAgents"
mkdir -p "$agents"
cp packaging/com.github.cyriltovena.leech.menu.plist "$agents/"
plutil -lint "$app/Contents/Info.plist" "$agents"/*.plist
codesign --force --sign - "$app"
codesign --verify --all-architectures --strict "$app"
if [ -e dist/Leech.app ]; then
    mv dist/Leech.app "$stage/previous.app"
fi
mv "$app" dist/Leech.app
echo "Created $PWD/dist/Leech.app"
