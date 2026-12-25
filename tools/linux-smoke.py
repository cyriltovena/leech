"""Exercise the packaged Linux executable without opening a desktop window."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile

WIDTH, HEIGHT = 2880, 1800


def run(*args, success=True):
    result = subprocess.run([sys.argv[1], *args], capture_output=True, timeout=60)
    if (result.returncode == 0) != success:
        raise RuntimeError(f"exit {result.returncode}: {result.stderr.decode(errors='replace')}")
    if "--render" in args and b"rendering flat tiles" in result.stderr:
        raise RuntimeError("Liquid materials fell back to flat tiles")
    return result.stdout


def frame(root, *args):
    pixels = run(root, "--render", *args)
    if len(pixels) != WIDTH * HEIGHT * 4:
        raise RuntimeError(f"Unexpected frame size: {len(pixels)} bytes")
    return pixels


def check(root):
    modules = root / "node_modules"
    modules.mkdir()
    (root / "package.json").write_text("{}")
    # Random content avoids misleading allocation totals on compressed filesystems.
    data = modules / "large file"
    data.write_bytes(os.urandom(2 * 1024**2))
    (modules / "second name").hardlink_to(data)
    (root / "loop").symlink_to(root, target_is_directory=True)
    with (root / "sparse").open("wb") as file:
        file.truncate(1024**3)

    summary = run(root, "--time").decode()
    print(summary, end="")
    if "0 private, 2 MB, 2 MB bloat in 1 items" not in summary or "\t1\tnode_modules" not in summary:
        raise RuntimeError("Expected one cleanup candidate and one allocation")
    run(root / "missing", "--time", success=False)

    # Exactly one BGRA frame; sample the map itself so sidebar text cannot
    # make a blank or unpainted map pass the check.
    pixels = frame(root, "1", "1.03", "100")
    red = 0
    for y in range(200, 1500, 20):
        for x in range(100, 1800, 20):
            offset = 4 * (y * WIDTH + x)
            b, g, r, a = pixels[offset:offset + 4]
            if a > 128 and r > 80 and r > 2 * max(b, g):
                red += 1
    if red < 100:
        raise RuntimeError(f"Missing red cleanup tile: {red} samples")
    print(f"Rendered {WIDTH}x{HEIGHT} with {red} red samples")


def check_flow(root):
    for name, blocks in [("project/assets/clip.mp4", 12), ("archive/backup.zip", 4)]:
        target = root / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(os.urandom(blocks * 1024**2))

    # Write only frame 135: 3D opens 55 frames after the scan and takes about
    # 50 more to unfold. The tiny scan plays back at 100x speed.
    pixels = frame(root, "2.25", "2.27", "100", "135", "flow")
    # The traced layers have several shades of deep red in the map interior.
    # Neither a flat view of this fixture nor the regular quad pipeline
    # drawing the flow material's data as colors can supply that shading.
    reds = set()
    for y in range(250, 1600, 8):
        for x in range(300, 1980, 8):
            offset = 4 * (y * WIDTH + x)
            b, g, r, a = pixels[offset:offset + 4]
            if a == 255 and 50 <= r <= 230 and r > 2 * max(g, b):
                reds.add(r)
    if len(reds) < 32:
        raise RuntimeError(f"Missing 3D cutaway shading (only {len(reds)} distinct red levels)")
    print(f"Rendered {WIDTH}x{HEIGHT} cutaway with {len(reds)} distinct red levels")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="leech smoke ") as directory:
        scratch = Path(directory)
        runtime = scratch / "runtime"
        runtime.mkdir(mode=0o700)
        os.environ["XDG_RUNTIME_DIR"] = str(runtime)
        os.environ.pop("DISPLAY", None)
        os.environ.pop("WAYLAND_DISPLAY", None)
        scan = scratch / "scan"
        scan.mkdir()
        check(scan)
        check_flow(scratch / "flow")
