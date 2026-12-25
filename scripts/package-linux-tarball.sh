#!/usr/bin/env bash
# Package Leech as a reproducible Linux tarball with bundled libwgpu_native.so.
#
# Layout:
#   leech-<version>-linux-<arch>/
#     bin/leech
#     lib/libwgpu_native.so
#     share/applications/leech.desktop               (if packaging/leech.desktop exists)
#     share/icons/hicolor/scalable/apps/leech.svg
#     LICENSE
#     THIRD-PARTY-NOTICES.md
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
#   --out-dir DIR        Output directory (default: <repo>/dist)
#   --offline            Pass --offline when invoking build-linux.sh
#   -h, --help           Show this help text
set -euo pipefail

usage() {
    sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'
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
    x86_64|arm64) ;;
    *)
        echo "error: invalid --arch '$arch' (expected x86_64 or arm64)" >&2
        exit 2
        ;;
esac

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
stage="$(mktemp -d "${TMPDIR:-/tmp}/leech-tarball.XXXXXXXX")"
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

pkg_name="leech-${version}-linux-${arch}"
pkg_dir="$stage/$pkg_name"
install -d -m 0755 \
    "$pkg_dir" \
    "$pkg_dir/bin" \
    "$pkg_dir/lib" \
    "$pkg_dir/share" \
    "$pkg_dir/share/icons" \
    "$pkg_dir/share/icons/hicolor" \
    "$pkg_dir/share/icons/hicolor/scalable" \
    "$pkg_dir/share/icons/hicolor/scalable/apps"

install -m 0755 "$binary_path" "$pkg_dir/bin/leech"
install -m 0755 "$wgpu_lib" "$pkg_dir/lib/libwgpu_native.so"

# Ensure the packaged executable locates the bundled libwgpu_native.so via $ORIGIN/../lib.
if command -v readelf >/dev/null 2>&1; then
    dyn_info="$(readelf -d "$pkg_dir/bin/leech")"
    if ! printf '%s\n' "$dyn_info" | grep -q 'libwgpu_native\.so'; then
        echo "error: packaged binary does not list libwgpu_native.so in DT_NEEDED" >&2
        exit 1
    fi
    if ! printf '%s\n' "$dyn_info" | grep -E '\((RPATH|RUNPATH)\)' | grep -Eq '\[([^]]*:)?\$ORIGIN/\.\./lib(:[^]]*)?\]'; then
        if command -v patchelf >/dev/null 2>&1; then
            patchelf --set-rpath '$ORIGIN/../lib' "$pkg_dir/bin/leech"
        else
            echo "error: binary lacks \$ORIGIN/../lib RPATH/RUNPATH and patchelf is unavailable; rebuild with LEECH_RPATH='\$ORIGIN/../lib'" >&2
            exit 1
        fi
    fi
elif command -v patchelf >/dev/null 2>&1; then
    patchelf --set-rpath '$ORIGIN/../lib' "$pkg_dir/bin/leech"
fi

if [ -f "$repo_root/packaging/leech.desktop" ]; then
    install -d -m 0755 "$pkg_dir/share/applications"
    install -m 0644 "$repo_root/packaging/leech.desktop" "$pkg_dir/share/applications/leech.desktop"
fi

if [ -f "$repo_root/packaging/Leech.svg" ]; then
    install -m 0644 "$repo_root/packaging/Leech.svg" "$pkg_dir/share/icons/hicolor/scalable/apps/leech.svg"
elif [ -f "$repo_root/packaging/leech.svg" ]; then
    install -m 0644 "$repo_root/packaging/leech.svg" "$pkg_dir/share/icons/hicolor/scalable/apps/leech.svg"
else
    echo "error: icon SVG not found under packaging/" >&2
    exit 1
fi

install -m 0644 "$repo_root/LICENSE" "$pkg_dir/LICENSE"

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

    printf '\n## wgpu-native (bundled `lib/libwgpu_native.so`)\n\n'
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
} > "$pkg_dir/THIRD-PARTY-NOTICES.md"
chmod 0644 "$pkg_dir/THIRD-PARTY-NOTICES.md"

epoch="${SOURCE_DATE_EPOCH:-}"
if [ -z "$epoch" ]; then
    epoch="$(git -C "$repo_root" log -1 --format=%ct 2>/dev/null || echo 0)"
fi

tarball="$out_dir/${pkg_name}.tar.gz"
tar \
    --sort=name \
    --mtime="@${epoch}" \
    --owner=0 \
    --group=0 \
    --numeric-owner \
    -C "$stage" \
    -cf - \
    "$pkg_name" | gzip -n > "$tarball"

(
    cd "$out_dir"
    sha256sum "${pkg_name}.tar.gz" > "${pkg_name}.tar.gz.sha256"
)

echo "Created $tarball"
echo "Created ${tarball}.sha256"
