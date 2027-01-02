#!/bin/sh
# Package the Homebrew app and the standalone command from the same executable.
set -eu
cd "$(dirname "$0")/.."
export COPYFILE_DISABLE=1
./scripts/package-macos.sh "$@"
app=dist/Leech.app/Contents
version=$(plutil -extract CFBundleShortVersionString raw "$app/Info.plist")
name="leech-$version-macos-universal"
compiler=${BLOOD_ROOT:-"$HOME/.blood/toolchains/v0.0.30"}
stage=$(mktemp -d "$PWD/dist/.release.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/$name/third-party"
cp "$app/MacOS/Leech" "$stage/$name/leech"
# The app signature seals Info.plist, which the standalone CLI does not ship.
codesign --force --sign - "$stage/$name/leech"
codesign --verify --strict --all-architectures "$stage/$name/leech"
cp LICENSE "$stage/$name/"
cp "$compiler/LICENSE" "$compiler/THIRD-PARTY-NOTICES.md" "$compiler/UNICODE-LICENSE.txt" "$stage/$name/third-party/"
# Keep the signed app intact and ship it separately from the CLI.
mkdir "$stage/$name-app"
cp -R dist/Leech.app "$stage/$name/third-party" "$stage/$name/LICENSE" "$stage/$name-app/"
codesign --verify --deep --strict --all-architectures "$stage/$name-app/Leech.app"
for arch in arm64 x86_64; do
    lipo "$app/MacOS/Leech" -verify_arch "$arch"
done
cd dist
for archive in "$name" "$name-app"; do
    tar -czf "$archive.tar.gz" --no-mac-metadata --no-xattrs --no-acls --no-fflags \
        --uid 0 --gid 0 --uname root --gname wheel -C "$stage" "$archive"
    shasum -a 256 "$archive.tar.gz" > "$archive.tar.gz.sha256"
done
