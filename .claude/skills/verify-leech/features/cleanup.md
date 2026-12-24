# Cleanup

Leech moves folders that tools can make again to the Trash, one at a time or several together. Each move needs a second press, and Leech checks the folder again before it moves it.

## Sub-features

- `cleanup-one` moves one folder after a confirmation.
- `cleanup-disarm` cancels the confirmation when the user does something else.
- `cleanup-changed` refuses a folder that changed after the scan.
- `cleanup-many` reviews and moves several folders.
- `cleanup-protected` never offers ordinary folders or caches that hold a Git checkout.

## How to get to it (user POV)

- Choose a folder in the `Cleanup` list, then `Move to Trash`, then `Confirm move to Trash`.
- Check several folders, choose `Review`, then confirm with `Move 2 folders to Trash`.

## Driving it with verify-leech.sh

Protected folders are absent from the list:

```sh
"$v" expect "1–3 of 3"
"$v" refute "photos"
"$v" refute "guarded"
```

A new search cancels the confirmation:

```sh
"$v" press "crate Rust builds"
"$v" press "Move to Trash"
"$v" expect "Confirm move to Trash"
"$v" type "shop"
"$v" refute "Confirm move to Trash"
"$v" type ""
```

Two folders move together:

```sh
"$v" check "shop node_modules"
"$v" check "old-shop node_modules"
"$v" expect "2 selected · 9 MB"
"$v" press "Review"
"$v" shot cleanup-review
test -d "$sample/shop/node_modules" && test -d "$sample/old-shop/node_modules"
"$v" press "Move 2 folders to Trash"
"$v" expect "9 MB moved to Trash."
test ! -e "$sample/shop/node_modules" && test ! -e "$sample/old-shop/node_modules"
ls "$sample/../.Trashes/$(id -u)" | grep node_modules
"$v" shot cleanup-done
```

A folder replaced after the scan stays where it is:

```sh
"$v" press "crate Rust builds"
"$v" press "Move to Trash"
mv "$sample/crate/target" "$sample/crate/original"
mkdir "$sample/crate/target"
"$v" press "Confirm move to Trash"
"$v" expect "Rescan before cleanup"
test -d "$sample/crate/target" && test -f "$sample/crate/original/unit.o"
```

One folder moves after a confirmation:

```sh
rmdir "$sample/crate/target"
mv "$sample/crate/original" "$sample/crate/target"
"$v" key rescan
"$v" expect "1 folder to review"
"$v" press "crate Rust builds"
"$v" press "Move to Trash"
"$v" press "Confirm move to Trash"
"$v" expect "is in the Trash"
test ! -e "$sample/crate/target"
```

## Gotchas

- Checkboxes have no accessible name. `check` presses the one before the named row.
- Run `stop` and `start` for a new sample after a move.
- A message in the window is half of the proof. Check the folder on disk too.
