# Largest files

The 3D view lists the largest files and traces a chosen file through its parent folders. It is for inspection only.

## Sub-features

- `files-open` opens the 3D view with the largest file traced.
- `files-trace` traces another file.
- `files-back` returns to the flat map and the cleanup list.

## How to get to it (user POV)

- Choose `3D` at the top, then a file under `Largest files`.
- Choose `Flat` to return.

## Driving it with verify-leech.sh

```sh
"$v" press "3D"
"$v" expect "Largest files"
"$v" expect "index.js · 6 MB"
"$v" press "photo.raw"
"$v" expect "photo.raw · 2 MB"
"$v" shot largest-files
"$v" press "Flat"
"$v" refute "Largest files"
"$v" expect "1–3 of 3"
```

## Gotchas

- The view needs Metal, so it exists only on macOS.
- The trace is animated. The text changes first, so look at the picture when the drawing matters.
- Rotating the view needs a pointer drag, which the driver does not do.
