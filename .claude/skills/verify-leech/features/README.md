# Leech feature map

Each file covers one feature: what the user can do, every way to reach it, the commands that drive it and the traps.

## Before each file

- Run `build` once, then `start` for a new sample. The recipes assume an untouched sample.
- Set `v=.claude/skills/verify-leech/scripts/verify-leech.sh` and `sample=dist/verify/run/volume/sample`, and run from the repository root.
- Run the blocks in order. Every command exits with an error when its result is wrong.

## File contract

An H1, one paragraph on the behavior, then four H2s in this order: `Sub-features`, `How to get to it (user POV)`, `Driving it with verify-leech.sh`, `Gotchas`. Describe what the user sees, not the code.

When a path cannot be driven, report the command you tried and what it needs. Another path does not stand in for it.

## Features

- [Scan and map](./scan-and-map.md): totals, rescan, moving through folders.
- [Search and filters](./search-and-filters.md): search, size, age, categories, matches only.
- [Cleanup](./cleanup.md): one folder, several folders, and the guards before the Trash.
- [Worktrees](./worktrees.md): the list and the local Git check.
- [Largest files](./largest-files.md): the 3D view and file tracing.
