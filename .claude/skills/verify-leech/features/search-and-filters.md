# Search and filters

Search, size, age and category narrow the list of cleanup folders. They combine, and `Matches only` resizes the map to the result.

## Sub-features

- `filter-search` matches paths and categories.
- `filter-size` and `filter-age` set a minimum size and time since the last change.
- `filter-category` selects one or more kinds.
- `filter-map` shows matches only on the map.
- `filter-reset` clears everything.

## How to get to it (user POV)

- Type in the search field at the top left.
- Choose a size, an age or a category in the side panel.
- Choose `Matches only`. Choose `Reset` to clear.

## Driving it with verify-leech.sh

Search, with a match and without one:

```sh
"$v" type "old-shop"
"$v" expect "1–1 of 1"
"$v" shot search
"$v" type "zzz"
"$v" expect "No matching folders here."
"$v" type ""
"$v" expect "1–3 of 3"
```

Size and age. Each group has its own `Any` button, size first:

```sh
"$v" press "10 MB"
"$v" expect "0 folders to review"
"$v" press "Any" 1
"$v" press "3 mo"
"$v" expect "1 folder to review"
"$v" expect "old-shop node_modules"
"$v" press "Any" 2
"$v" expect "3 folders to review"
```

Category, map and reset:

```sh
"$v" press "Rust builds"
"$v" expect "1 selected"
"$v" press "Matches only"
"$v" expect "Area shows matching folder sizes"
"$v" shot matches
"$v" press "Reset"
"$v" expect "3 folders to review"
```

## Gotchas

- `press "Rust builds"` matches the category. A cleanup row starts with its folder, such as `crate Rust builds`.
- The range such as `1–3 of 3` uses an en dash.
