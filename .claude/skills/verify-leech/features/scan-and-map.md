# Scan and map

Leech scans a folder, draws it as tiles sized by space used and marks in red the folders that tools can make again. The same totals print in a terminal with `--time`.

## Sub-features

- `scan-window` shows the totals when the scan ends.
- `scan-terminal` prints the totals without a window.
- `scan-rescan` picks up changes on disk.
- `map-locate` opens the folder around an item, and Escape goes back up.
- `map-render` draws the map without a window.

## How to get to it (user POV)

- Run `leech FOLDER`, or `leech FOLDER --time` for totals only.
- Choose `Rescan` or press Command-R.
- Click a tile, or choose an item and then `Locate`. Go up with Escape or the path at the top.

## Driving it with verify-leech.sh

Totals in the window and the terminal agree:

```sh
"$v" expect "3 folders to review"
"$v" expect "16 MB in sample"
"$v" scan | grep "16 MB, 13 MB bloat in 3 items"
"$v" shot scan
```

Locate a folder on the map, then go back up:

```sh
"$v" press "crate Rust builds"
"$v" press "Locate"
"$v" expect "›"
"$v" key escape
"$v" refute "Move to Trash"
"$v" expect "›"
"$v" key escape
"$v" refute "›"
```

Rescan finds a new folder:

```sh
mkdir -p "$sample/new/node_modules"
echo '{}' > "$sample/new/package.json"
head -c 1000000 /dev/zero > "$sample/new/node_modules/index.js"
"$v" key rescan
"$v" expect "4 folders to review"
```

Render the map:

```sh
"$v" frame map
```

## Gotchas

- The first Escape closes the open folder card. The next one goes up a folder.
- Tiles have no accessible name, so the driver cannot click one. Check tiles in the picture.
- The file count depends on the Git version that made the sample. Assert sizes and folder counts.
