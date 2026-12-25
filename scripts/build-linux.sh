#!/usr/bin/env bash
# Build Leech natively on glibc Linux (Arch, Ubuntu, etc.) without Nix.
#
# Environment variables (overridden by flags):
#   BLOOD_BIN      Path or name of the Blood compiler (default: blood)
#   CLANG_BIN      Path or name of clang with C23 #embed support, 19+ (default: clang)
#   WGPU_PREFIX    Optional prefix with include/webgpu/ and lib/libwgpu_native.so
#   LEECH_OUT      Output binary path (default: ./leech)
#   LEECH_RPATH    Optional extra rpath (e.g. '$ORIGIN/../lib' for tarballs)
#   LEECH_OFFLINE  Set to 1 to pass --offline to `blood pkg fetch`
#
# Flags:
#   --blood PATH        Same as BLOOD_BIN
#   --wgpu-prefix PATH  Same as WGPU_PREFIX
#   -o, --out PATH      Same as LEECH_OUT
#   --rpath RPATH       Same as LEECH_RPATH
#   --offline           Same as LEECH_OFFLINE=1
#   --test              Also run `blood test` after building
#   --test-only         Run `blood test` without building the release binary
#   -h, --help          Show this help text
set -euo pipefail

usage() {
    sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
}

blood_bin="${BLOOD_BIN:-blood}"
clang_bin="${CLANG_BIN:-clang}"
wgpu_prefix="${WGPU_PREFIX:-}"
out_path="${LEECH_OUT:-./leech}"
rpath="${LEECH_RPATH:-}"
offline="${LEECH_OFFLINE:-0}"
run_tests=0
test_only=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --blood)
            [ "$#" -ge 2 ] || { echo "error: --blood requires a path" >&2; exit 2; }
            blood_bin="$2"
            shift 2
            ;;
        --wgpu-prefix)
            [ "$#" -ge 2 ] || { echo "error: --wgpu-prefix requires a path" >&2; exit 2; }
            wgpu_prefix="$2"
            shift 2
            ;;
        -o|--out)
            [ "$#" -ge 2 ] || { echo "error: $1 requires a path" >&2; exit 2; }
            out_path="$2"
            shift 2
            ;;
        --rpath)
            [ "$#" -ge 2 ] || { echo "error: --rpath requires a value" >&2; exit 2; }
            rpath="$2"
            shift 2
            ;;
        --offline)
            offline=1
            shift
            ;;
        --test)
            run_tests=1
            shift
            ;;
        --test-only)
            run_tests=1
            test_only=1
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

case "$offline" in
    0|1) ;;
    *) echo "error: LEECH_OFFLINE must be 0 or 1 (got '$offline')" >&2; exit 2 ;;
esac

abs_path() {
    case "$1" in
        /*) printf '%s\n' "$1" ;;
        *) printf '%s/%s\n' "$PWD" "$1" ;;
    esac
}

# Resolve caller-relative paths before changing into the repo root.
out_path="$(abs_path "$out_path")"
if [ -n "$wgpu_prefix" ]; then
    wgpu_prefix="$(abs_path "$wgpu_prefix")"
fi
case "$blood_bin" in
    */*) blood_bin="$(abs_path "$blood_bin")" ;;
esac
case "$clang_bin" in
    */*) clang_bin="$(abs_path "$clang_bin")" ;;
esac

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

require_cmd() {
    if ! command -v "$1" >/dev/null 2>&1; then
        echo "error: required command not found: $1" >&2
        exit 1
    fi
}

require_cmd "$blood_bin"
require_cmd "$clang_bin"
require_cmd pkg-config
require_cmd patch

blood_resolved="$(command -v "$blood_bin")"
blood_resolved="$(realpath "$blood_resolved")"
clang_resolved="$(command -v "$clang_bin")"
clang_resolved="$(realpath "$clang_resolved")"

# Blood UI embeds its shaders with #embed, which older Clang releases reject.
if ! printf '#ifndef __has_embed\n#error no #embed\n#endif\n' | "$clang_resolved" -E -x c - >/dev/null 2>&1; then
    echo "error: $("$clang_resolved" --version | head -n 1) does not support #embed; set CLANG_BIN to Clang 19 or later" >&2
    exit 1
fi
# Versioned packages install ld.lld beside Clang rather than on PATH.
require_cmd "$("$clang_resolved" -print-prog-name=ld.lld)"

# Blood names each dependency directory after its locked content hash.
ui_patch="$repo_root/tools/blood-ui-linux-materials.patch"
ui_hash="$(awk '$1 == "name:" { ui = ($2 == "\"ui\"") }
    ui && $1 == "hash:" { gsub(/"|blake3:/, "", $2); print $2; exit }' "$repo_root/package.lock")"
if ! [[ "$ui_hash" =~ ^[0-9a-f]{64}$ ]]; then
    echo "error: could not read the Blood UI hash from package.lock" >&2
    exit 1
fi
if [ ! -r "$ui_patch" ]; then
    echo "error: missing $ui_patch" >&2
    exit 1
fi

# Auto-detect the precompiled std-store next to official Blood release tarballs.
if [ -z "${BLOOD_STD_STORE:-}" ]; then
    blood_dir="$(dirname "$blood_resolved")"
    if [ -d "$blood_dir/std-store" ]; then
        export BLOOD_STD_STORE="$blood_dir/std-store"
    fi
fi

# Verify all required system pkg-config development libraries are present.
pc_modules=(
    wayland-client
    xkbcommon
    xcb
    xcb-randr
    harfbuzz
    fontconfig
    freetype2
    dbus-1
    vulkan
)
missing_pc=()
for mod in "${pc_modules[@]}"; do
    if ! pkg-config --exists "$mod"; then
        missing_pc+=("$mod")
    fi
done
if [ "${#missing_pc[@]}" -gt 0 ]; then
    echo "error: missing pkg-config development packages: ${missing_pc[*]}" >&2
    exit 1
fi

# Locate wgpu-native v29 headers and shared library.
wgpu_inc_dir=""
wgpu_lib_dir=""
if [ -n "$wgpu_prefix" ]; then
    wgpu_inc_dir="$wgpu_prefix/include"
    wgpu_lib_dir="$wgpu_prefix/lib"
    for req in "$wgpu_inc_dir/webgpu/webgpu.h" "$wgpu_inc_dir/webgpu/wgpu.h" "$wgpu_lib_dir/libwgpu_native.so"; do
        if [ ! -e "$req" ]; then
            echo "error: expected wgpu-native file not found: $req" >&2
            exit 1
        fi
    done
else
    for candidate in /usr /usr/local; do
        if [ -f "$candidate/include/webgpu/webgpu.h" ] && [ -f "$candidate/include/webgpu/wgpu.h" ]; then
            wgpu_inc_dir="$candidate/include"
            break
        fi
    done
    if [ -z "$wgpu_inc_dir" ]; then
        echo "error: could not find webgpu/webgpu.h and webgpu/wgpu.h; set WGPU_PREFIX or pass --wgpu-prefix" >&2
        exit 1
    fi
    if ! ldconfig -p 2>/dev/null | grep -q 'libwgpu_native\.so'; then
        found_lib=0
        for candidate in /usr/lib/libwgpu_native.so /usr/local/lib/libwgpu_native.so /usr/lib/*/libwgpu_native.so; do
            if [ -e "$candidate" ]; then
                wgpu_lib_dir="$(dirname "$candidate")"
                found_lib=1
                break
            fi
        done
        if [ "$found_lib" -eq 0 ]; then
            echo "error: could not find libwgpu_native.so; set WGPU_PREFIX or pass --wgpu-prefix" >&2
            exit 1
        fi
    fi
fi

stage="$(mktemp -d "${TMPDIR:-/tmp}/leech-blood-cc.XXXXXXXX")"
cleanup() {
    chmod -R u+w "$stage" 2>/dev/null || true
    rm -rf "$stage"
}
trap cleanup EXIT

mkdir -p "$stage/bin" "$stage/include"

# Blood recognizes headers only under the selected compiler's prefix.
# Copy rather than symlink them so canonical paths stay inside $stage.
isystem_dirs=()
seen_dirs=":"
add_dir_once() {
    local src="$1"
    local dst_name="$2"
    [ -d "$src" ] || return 0
    local real_src
    real_src="$(realpath "$src")"
    case "$seen_dirs" in
        *":$real_src:"*) return 0 ;;
    esac
    seen_dirs="${seen_dirs}${real_src}:"
    cp -RL "$src" "$stage/include/$dst_name"
    isystem_dirs+=("$stage/include/$dst_name")
}

clang_res_dir="$("$clang_resolved" -print-resource-dir)"
add_dir_once "$clang_res_dir/include" "clang"

# Stage standard C/POSIX and desktop headers from /usr/include without copying
# unrelated multi-hundred-MB C++/compiler header trees.
mkdir -p "$stage/include/sysroot"
while IFS= read -r -d '' hdr; do
    if [ -r "$hdr" ] && [ -f "$hdr" ]; then
        cp -L "$hdr" "$stage/include/sysroot/"
    fi
done < <(find /usr/include -maxdepth 1 \( -type f -o -type l \) -name '*.h' -print0)

for sub in sys bits gnu linux asm asm-generic xcb xkbcommon fontconfig; do
    if [ -d "/usr/include/$sub" ]; then
        cp -RL "/usr/include/$sub" "$stage/include/sysroot/$sub"
    fi
done
isystem_dirs+=("$stage/include/sysroot")

# Debian/Ubuntu multiarch headers (e.g. /usr/include/x86_64-linux-gnu).
multiarch="$(uname -m)-linux-gnu"
multiarch_real=""
if [ -d "/usr/include/$multiarch" ]; then
    multiarch_real="$(realpath "/usr/include/$multiarch")"
    add_dir_once "/usr/include/$multiarch" "multiarch"
fi

# Copy pkg-config include paths (freetype2, harfbuzz, dbus-1.0, arch dbus, etc.).
usr_include_real="$(realpath /usr/include)"
pc_idx=0
read -r -a pc_inc_flags < <(pkg-config --cflags-only-I "${pc_modules[@]}") || true
for flag in "${pc_inc_flags[@]}"; do
    case "$flag" in
        -I?*) dir="${flag#-I}" ;;
        *) continue ;;
    esac
    [ -d "$dir" ] || continue
    dir_real="$(realpath "$dir")"
    if [ "$dir_real" = "$usr_include_real" ] || { [ -n "$multiarch_real" ] && [ "$dir_real" = "$multiarch_real" ]; }; then
        continue
    fi
    pc_idx=$((pc_idx + 1))
    add_dir_once "$dir" "pc-${pc_idx}-$(basename "$dir")"
done

# Copy only the webgpu headers when staging from a shared system prefix.
mkdir -p "$stage/include/webgpu"
cp -RL "$wgpu_inc_dir/webgpu" "$stage/include/webgpu/webgpu"
isystem_dirs+=("$stage/include/webgpu")

# Avoid letting pkg/ui's default /usr/local/lib search or rpath shadow WGPU_PREFIX
# or leak into relocatable tarball binaries.
drop_local_lib=0
drop_local_rpath=0
if [ -n "$wgpu_prefix" ]; then
    drop_local_lib=1
    drop_local_rpath=1
fi
if [ -n "$rpath" ]; then
    drop_local_rpath=1
fi

write_wrapper() {
    local target="$1"
    local wrapper_rpath="$2"
    local wrapper_drop_rpath="$drop_local_rpath"
    if [ -n "$wrapper_rpath" ]; then
        wrapper_drop_rpath=1
    fi
    {
        printf '#!/usr/bin/env bash\n'
        printf 'set -euo pipefail\n'
        printf 'real_clang=%q\n' "$clang_resolved"
        printf 'ui_hash=%q\n' "$ui_hash"
        printf 'ui_patch=%q\n' "$ui_patch"
        printf 'base_flags=(-Qunused-arguments -nostdinc -DUI_LINUX_HAS_WGPU=1'
        for inc in "${isystem_dirs[@]}"; do
            printf ' -isystem %q' "$inc"
        done
        printf ')\n'
        printf 'link_flags=(-fuse-ld=lld'
        if [ -n "$wgpu_lib_dir" ]; then
            printf ' -L%q' "$wgpu_lib_dir"
        fi
        if [ -n "$wrapper_rpath" ]; then
            printf ' %q' "-Wl,-rpath,$wrapper_rpath"
        fi
        printf ')\n'
        printf 'link_libs=(-Wl,--push-state,--no-as-needed -lvulkan -Wl,--pop-state -lwayland-client -lxkbcommon -lxcb -lxcb-randr -lwgpu_native -lharfbuzz -lfontconfig -lfreetype -ldbus-1)\n'
        printf 'drop_local_lib=%q\n' "$drop_local_lib"
        printf 'drop_local_rpath=%q\n' "$wrapper_drop_rpath"
        cat <<'WRAPPER'
ui_flags=()
filtered_args=()
compiling_only=0
ui_patch_root=
for arg in "$@"; do
    case "$arg" in
        */"$ui_hash"/linux/shell_linux.c|*/"$ui_hash"/linux/wgpu_linux.c)
            ui_patch_root="$(realpath -- "$(dirname -- "$arg")/..")"
            ;;
    esac
    case "$arg" in
        -c|-S|-E|-M|-MM|-fsyntax-only)
            compiling_only=1
            ;;
        */linux/*.c)
            # The UI emits optional ELF library names with inline assembly;
            # use its portable branch and link explicitly.
            ui_flags=(-U__ELF__)
            ;;
        -I/usr/include/freetype2|-I/usr/include/harfbuzz|-I/usr/local/include)
            # Staged copies under the wrapper prefix take precedence via -isystem.
            continue
            ;;
        -L/usr/local/lib)
            if [ "$drop_local_lib" = "1" ]; then
                continue
            fi
            ;;
        -Wl,-rpath,/usr/local/lib)
            if [ "$drop_local_rpath" = "1" ]; then
                continue
            fi
            ;;
    esac
    filtered_args+=("$arg")
done
if [ "$compiling_only" = "1" ]; then
    link_flags=()
    link_libs=()
fi
run=(exec)
if [ -n "$ui_patch_root" ]; then
    # As in flake.nix, patch only Clang's view. Blood still verifies the original
    # pinned dependency; neither its mounted sources nor its cache are edited.
    overlay="$(mktemp -d)"
    trap 'rm -rf -- "$overlay"' EXIT
    run=()
    ui_files=(shell_linux.c ui_linux.h wgpu_linux.c)
    mkdir "$overlay/linux"
    for file in "${ui_files[@]}"; do
        cp "$ui_patch_root/linux/$file" "$overlay/linux/"
    done
    chmod u+w "$overlay"/linux/*
    patch --batch --forward --fuzz=0 --silent -d "$overlay" -p1 < "$ui_patch"
    json_string() {
        local s="${1//\\/\\\\}"
        printf '"%s"' "${s//\"/\\\"}"
    }
    {
        printf '{"version": 0, "use-external-names": false, "roots": [{"type": "directory", "name": '
        json_string "$ui_patch_root/linux"
        printf ', "contents": ['
        sep=
        for file in "${ui_files[@]}"; do
            printf '%s{"type": "file", "name": "%s", "external-contents": ' "$sep" "$file"
            json_string "$overlay/linux/$file"
            printf '}'
            sep=', '
        done
        printf ']}]}\n'
    } > "$overlay/overlay.json"
    ui_flags+=(-ivfsoverlay "$overlay/overlay.json")
fi
"${run[@]}" "$real_clang" "${base_flags[@]}" "${ui_flags[@]}" "${link_flags[@]}" "${filtered_args[@]}" "${link_libs[@]}"
WRAPPER
    } > "$target"
    chmod +x "$target"
}

wrapper="$stage/bin/clang"
write_wrapper "$wrapper" "$rpath"

export BLOOD_CC="$wrapper"

cd "$repo_root"
fetch_args=()
if [ "$offline" = "1" ]; then
    fetch_args+=(--offline)
fi
"$blood_resolved" pkg fetch "${fetch_args[@]}"

if [ "$test_only" -eq 0 ]; then
    mkdir -p "$(dirname "$out_path")"
    "$blood_resolved" build leech.main --release -o "$out_path"
fi

if [ "$run_tests" -eq 1 ]; then
    # Test cohort binaries live in a temp directory where a tarball rpath like
    # $ORIGIN/../lib cannot resolve wgpu_native; link tests against wgpu_lib_dir.
    if [ -n "$wgpu_lib_dir" ] && [ "$rpath" != "$wgpu_lib_dir" ]; then
        test_wrapper="$stage/bin/clang-test"
        write_wrapper "$test_wrapper" "$wgpu_lib_dir"
        BLOOD_CC="$test_wrapper" "$blood_resolved" test
    else
        "$blood_resolved" test
    fi
fi

if [ "$test_only" -eq 0 ]; then
    echo "Built $out_path"
fi
