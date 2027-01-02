#!/usr/bin/env bash
# Package Leech as a Linux AppImage with bundled libwgpu_native.so.
#
# Layout (Leech.AppDir):
#   AppRun
#   leech.desktop
#   leech.svg
#   .DirIcon -> leech.svg
#   usr/bin/leech
#   usr/lib/libwgpu_native.so
#   usr/share/applications/leech.desktop
#   usr/share/icons/hicolor/scalable/apps/leech.svg
#   usr/share/licenses/leech/LICENSE
#   usr/share/licenses/leech/THIRD-PARTY-NOTICES.md
#
# Flags:
#   --version VER        Release version without leading 'v' (or LEECH_VERSION / exact git tag)
#   --arch ARCH          x86_64 or arm64 (default: auto-detected from uname -m)
#   --binary PATH        Existing built leech binary (otherwise builds via scripts/build-linux.sh)
#   --blood PATH         Blood compiler binary (passed to build-linux.sh / used for license files)
#   --blood-dir DIR      Directory containing Blood LICENSE/THIRD-PARTY-NOTICES.md/UNICODE-LICENSE.txt
#   --wgpu-prefix DIR    Prefix containing include/webgpu/ and lib/libwgpu_native.so
#   --wgpu-lib PATH      Explicit path to libwgpu_native.so (overrides --wgpu-prefix/lib)
#   --wgpu-notices DIR   Optional directory containing wgpu-native LICENSE.MIT / LICENSE.APACHE
#   --appimagetool PATH  appimagetool binary (default: appimagetool on PATH)
#   --runtime-file PATH  type2 runtime file passed to appimagetool via --runtime-file (default: appimagetool's embedded runtime)
#   --out-dir DIR        Output directory (default: <repo>/dist)
#   --offline            Pass --offline when invoking build-linux.sh
#   -h, --help           Show this help text
set -euo pipefail

usage() {
    sed -n '2,29p' "$0" | sed 's/^# \{0,1\}//'
}

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

version="${LEECH_VERSION:-}"
arch=""
binary_path=""
blood_bin="${BLOOD_BIN:-blood}"
blood_dir=""
wgpu_prefix="${WGPU_PREFIX:-}"
wgpu_lib=""
wgpu_notices=""
appimagetool=""
runtime_file=""
out_dir="$repo_root/dist"
offline=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --version)
            [ "$#" -ge 2 ] || { echo "error: --version requires a value" >&2; exit 2; }
            version="$2"
            shift 2
            ;;
        --arch)
            [ "$#" -ge 2 ] || { echo "error: --arch requires a value" >&2; exit 2; }
            arch="$2"
            shift 2
            ;;
        --binary)
            [ "$#" -ge 2 ] || { echo "error: --binary requires a path" >&2; exit 2; }
            binary_path="$2"
            shift 2
            ;;
        --blood)
            [ "$#" -ge 2 ] || { echo "error: --blood requires a path" >&2; exit 2; }
            blood_bin="$2"
            shift 2
            ;;
        --blood-dir)
            [ "$#" -ge 2 ] || { echo "error: --blood-dir requires a path" >&2; exit 2; }
            blood_dir="$2"
            shift 2
            ;;
        --wgpu-prefix)
            [ "$#" -ge 2 ] || { echo "error: --wgpu-prefix requires a path" >&2; exit 2; }
            wgpu_prefix="$2"
            shift 2
            ;;
        --wgpu-lib)
            [ "$#" -ge 2 ] || { echo "error: --wgpu-lib requires a path" >&2; exit 2; }
            wgpu_lib="$2"
            shift 2
            ;;
        --wgpu-notices)
            [ "$#" -ge 2 ] || { echo "error: --wgpu-notices requires a path" >&2; exit 2; }
            wgpu_notices="$2"
            shift 2
            ;;
        --appimagetool)
            [ "$#" -ge 2 ] || { echo "error: --appimagetool requires a path" >&2; exit 2; }
            appimagetool="$2"
            shift 2
            ;;
        --runtime-file)
            [ "$#" -ge 2 ] || { echo "error: --runtime-file requires a path" >&2; exit 2; }
            runtime_file="$2"
            shift 2
            ;;
        --out-dir)
            [ "$#" -ge 2 ] || { echo "error: --out-dir requires a path" >&2; exit 2; }
            out_dir="$2"
            shift 2
            ;;
        --offline)
            offline=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "error: unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

abs_path() {
    case "$1" in
        /*) printf '%s\n' "$1" ;;
        *) printf '%s/%s\n' "$PWD" "$1" ;;
    esac
}

if [ -n "$binary_path" ]; then binary_path="$(abs_path "$binary_path")"; fi
if [ -n "$blood_dir" ]; then blood_dir="$(abs_path "$blood_dir")"; fi
if [ -n "$wgpu_prefix" ]; then wgpu_prefix="$(abs_path "$wgpu_prefix")"; fi
if [ -n "$wgpu_lib" ]; then wgpu_lib="$(abs_path "$wgpu_lib")"; fi
if [ -n "$wgpu_notices" ]; then wgpu_notices="$(abs_path "$wgpu_notices")"; fi
if [ -n "$appimagetool" ]; then appimagetool="$(abs_path "$appimagetool")"; fi
if [ -n "$runtime_file" ]; then runtime_file="$(abs_path "$runtime_file")"; fi
out_dir="$(abs_path "$out_dir")"
case "$blood_bin" in
    */*) blood_bin="$(abs_path "$blood_bin")" ;;
esac

if [ -z "$version" ]; then
    if tag="$(git -C "$repo_root" describe --tags --exact-match 2>/dev/null)"; then
        version="${tag#v}"
    else
        echo "error: --version is required when HEAD is not on an exact git tag" >&2
        exit 2
    fi
fi
version="${version#v}"
case "$version" in
    ""|*[!0-9A-Za-z._-]*)
        echo "error: invalid version '$version' (allowed: [0-9A-Za-z._-])" >&2
        exit 2
        ;;
esac

if [ -z "$arch" ]; then
    case "$(uname -m)" in
        x86_64|amd64) arch="x86_64" ;;
        aarch64|arm64) arch="arm64" ;;
        *)
            echo "error: unsupported architecture '$(uname -m)'; pass --arch x86_64|arm64" >&2
            exit 2
            ;;
    esac
fi
case "$arch" in
    x86_64) appimage_arch="x86_64" ;;
    arm64) appimage_arch="aarch64" ;;
    *)
        echo "error: invalid --arch '$arch' (expected x86_64 or arm64)" >&2
        exit 2
        ;;
esac

if [ -z "$appimagetool" ]; then
    if command -v appimagetool >/dev/null 2>&1; then
        appimagetool="$(command -v appimagetool)"
    else
        echo "error: appimagetool not found; pass --appimagetool or put it on PATH" >&2
        exit 1
    fi
fi
if [ ! -x "$appimagetool" ]; then
    echo "error: appimagetool is not executable: $appimagetool" >&2
    exit 1
fi

if [ -n "$runtime_file" ] && [ ! -f "$runtime_file" ]; then
    echo "error: runtime file not found: $runtime_file" >&2
    exit 1
fi

# Resolve libwgpu_native.so.
if [ -z "$wgpu_lib" ]; then
    if [ -n "$wgpu_prefix" ] && [ -f "$wgpu_prefix/lib/libwgpu_native.so" ]; then
        wgpu_lib="$wgpu_prefix/lib/libwgpu_native.so"
    else
        for candidate in /usr/lib/libwgpu_native.so /usr/local/lib/libwgpu_native.so /usr/lib/*/libwgpu_native.so; do
            if [ -f "$candidate" ]; then
                wgpu_lib="$candidate"
                break
            fi
        done
    fi
fi
if [ -z "$wgpu_lib" ] || [ ! -f "$wgpu_lib" ]; then
    echo "error: libwgpu_native.so not found; pass --wgpu-prefix or --wgpu-lib" >&2
    exit 1
fi

# Auto-detect Blood's distribution directory for third-party notices.
if [ -z "$blood_dir" ] && command -v "$blood_bin" >/dev/null 2>&1; then
    blood_resolved="$(realpath "$(command -v "$blood_bin")")"
    candidate_dir="$(dirname "$blood_resolved")"
    if [ -f "$candidate_dir/THIRD-PARTY-NOTICES.md" ] || [ -f "$candidate_dir/LICENSE" ]; then
        blood_dir="$candidate_dir"
    fi
fi

mkdir -p "$out_dir"
stage="$(mktemp -d "${TMPDIR:-/tmp}/leech-appimage.XXXXXXXX")"
cleanup() {
    chmod -R u+w "$stage" 2>/dev/null || true
    rm -rf "$stage"
}
trap cleanup EXIT

if [ -z "$binary_path" ]; then
    binary_path="$stage/leech"
    build_args=(--blood "$blood_bin" --rpath '$ORIGIN/../lib' --out "$binary_path")
    if [ -n "$wgpu_prefix" ]; then build_args+=(--wgpu-prefix "$wgpu_prefix"); fi
    if [ "$offline" = "1" ]; then build_args+=(--offline); fi
    "$repo_root/scripts/build-linux.sh" "${build_args[@]}"
elif [ ! -f "$binary_path" ]; then
    echo "error: binary not found: $binary_path" >&2
    exit 1
fi

appdir="$stage/Leech.AppDir"
install -d -m 0755 \
    "$appdir" \
    "$appdir/usr/bin" \
    "$appdir/usr/lib" \
    "$appdir/usr/share/applications" \
    "$appdir/usr/share/icons/hicolor/scalable/apps" \
    "$appdir/usr/share/licenses/leech"

cat > "$appdir/AppRun" <<'APPRUN'
#!/bin/sh
set -eu
HERE="$(dirname -- "$(readlink -f -- "$0")")"
exec "${HERE}/usr/bin/leech" "$@"
APPRUN
chmod 0755 "$appdir/AppRun"

install -m 0755 "$binary_path" "$appdir/usr/bin/leech"
install -m 0755 "$wgpu_lib" "$appdir/usr/lib/libwgpu_native.so"

# Ensure the packaged executable locates the bundled libwgpu_native.so via $ORIGIN/../lib.
if command -v readelf >/dev/null 2>&1; then
    dyn_info="$(readelf -d "$appdir/usr/bin/leech")"
    if ! printf '%s\n' "$dyn_info" | grep -q 'libwgpu_native\.so'; then
        echo "error: packaged binary does not list libwgpu_native.so in DT_NEEDED" >&2
        exit 1
    fi
    if ! printf '%s\n' "$dyn_info" | grep -E '\((RPATH|RUNPATH)\)' | grep -Eq '\[([^]]*:)?\$ORIGIN/\.\./lib(:[^]]*)?\]'; then
        if command -v patchelf >/dev/null 2>&1; then
            patchelf --set-rpath '$ORIGIN/../lib' "$appdir/usr/bin/leech"
        else
            echo "error: binary lacks \$ORIGIN/../lib RPATH/RUNPATH and patchelf is unavailable; rebuild with LEECH_RPATH='\$ORIGIN/../lib'" >&2
            exit 1
        fi
    fi
elif command -v patchelf >/dev/null 2>&1; then
    patchelf --set-rpath '$ORIGIN/../lib' "$appdir/usr/bin/leech"
fi

if [ ! -f "$repo_root/packaging/leech.desktop" ]; then
    echo "error: desktop entry not found: $repo_root/packaging/leech.desktop" >&2
    exit 1
fi
install -m 0644 "$repo_root/packaging/leech.desktop" "$appdir/usr/share/applications/leech.desktop"
install -m 0644 "$repo_root/packaging/leech.desktop" "$appdir/leech.desktop"

if [ -f "$repo_root/packaging/Leech.svg" ]; then
    icon_src="$repo_root/packaging/Leech.svg"
elif [ -f "$repo_root/packaging/leech.svg" ]; then
    icon_src="$repo_root/packaging/leech.svg"
else
    echo "error: icon SVG not found under packaging/" >&2
    exit 1
fi
install -m 0644 "$icon_src" "$appdir/usr/share/icons/hicolor/scalable/apps/leech.svg"
install -m 0644 "$icon_src" "$appdir/leech.svg"
ln -s leech.svg "$appdir/.DirIcon"

if command -v desktop-file-validate >/dev/null 2>&1; then
    desktop-file-validate "$appdir/leech.desktop"
fi

install -m 0644 "$repo_root/LICENSE" "$appdir/usr/share/licenses/leech/LICENSE"

# Assemble THIRD-PARTY-NOTICES.md from Blood and wgpu-native license files when provided.
{
    cat <<'HEADER'
# Third-Party Notices

This distribution of Leech links against and/or bundles the following third-party components.
HEADER

    if [ -n "$blood_dir" ] && { [ -f "$blood_dir/LICENSE" ] || [ -f "$blood_dir/THIRD-PARTY-NOTICES.md" ] || [ -f "$blood_dir/UNICODE-LICENSE.txt" ]; }; then
        printf '\n## Blood runtime and UI library\n\n'
        printf 'Source: https://github.com/anomalyco/blood\n'
        for notice in LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt; do
            if [ -f "$blood_dir/$notice" ]; then
                printf '\n### Blood: %s\n\n' "$notice"
                cat "$blood_dir/$notice"
                printf '\n'
            fi
        done
    fi

    printf '\n## Blood UI material patch\n\n'
    cat "$repo_root/tools/blood-ui.LICENSE"

    printf '\n## wgpu-native (bundled `usr/lib/libwgpu_native.so`)\n\n'
    printf 'Source: https://github.com/gfx-rs/wgpu-native\n'
    printf 'License: Dual-licensed under MIT OR Apache-2.0.\n'
    if [ -n "$wgpu_notices" ]; then
        for notice in LICENSE.MIT LICENSE.APACHE LICENSE NOTICE; do
            if [ -f "$wgpu_notices/$notice" ]; then
                printf '\n### wgpu-native: %s\n\n' "$notice"
                cat "$wgpu_notices/$notice"
                printf '\n'
            fi
        done
    fi
} > "$appdir/usr/share/licenses/leech/THIRD-PARTY-NOTICES.md"
chmod 0644 "$appdir/usr/share/licenses/leech/THIRD-PARTY-NOTICES.md"

appimage_name="leech-${version}-linux-${arch}.AppImage"
appimage_path="$out_dir/$appimage_name"

appimagetool_env=(
    "ARCH=$appimage_arch"
    "VERSION=$version"
    "APPIMAGE_EXTRACT_AND_RUN=1"
)
if [ -n "${SOURCE_DATE_EPOCH:-}" ]; then
    appimagetool_env+=("SOURCE_DATE_EPOCH=$SOURCE_DATE_EPOCH")
fi

appimagetool_args=()
if [ -n "$runtime_file" ]; then
    appimagetool_args+=(--runtime-file "$runtime_file")
fi
appimagetool_args+=("$appdir" "$appimage_path")

env "${appimagetool_env[@]}" "$appimagetool" "${appimagetool_args[@]}"
chmod 0755 "$appimage_path"

(
    cd "$out_dir"
    sha256sum "$appimage_name" > "${appimage_name}.sha256"
)

echo "Created $appimage_path"
echo "Created ${appimage_path}.sha256"
