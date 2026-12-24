---
name: verify-leech
description: Drive the real Leech window on macOS and capture proof. Use to verify a change to Leech's scan, map, filters, cleanup or worktree checks, or to reproduce a bug in the window.
---

# Verify Leech

`scripts/verify-leech.sh` builds this checkout, opens it on sample folders and drives the window through macOS accessibility. Run it from the repository root:

```sh
v=.claude/skills/verify-leech/scripts/verify-leech.sh
"$v" help
```

It needs an Apple silicon Mac, the Xcode Command Line Tools and Blood, which switches to the version that `package.blood` pins. Set `BLOOD` to the compiler's path when `blood` is not on `PATH`. The app that runs the shell needs Accessibility permission, and Screen Recording permission for pictures.

`blood test` covers the rules and the state changes. This skill covers what the user sees and what happens on disk. Run both.

## Launch

```sh
"$v" build
"$v" start
```

`start` is ready when it prints `ready`. By then the window shows a finished scan of a new sample. The sample lives on a small disk image, and macOS moves its folders to that image's own Trash. **Drive cleanup only through this script**, so the user's files and Trash stay out of reach.

| Sample folder | Leech should |
|---|---|
| `shop/node_modules`, 6 MB | offer it for cleanup |
| `crate/target`, 4 MB, beside `Cargo.toml` | offer it for cleanup |
| `old-shop/node_modules`, 3 MB, last changed in January 2024 | offer it for cleanup |
| `photos/target`, 2 MB, no project file | leave it alone |
| `guarded/.next`, 1 MB, holds a Git checkout | leave it alone |
| `side`, a worktree of `main` | list it under Worktrees only |

One checkout drives one window. For a second run at the same time, use a second Git worktree.

## Doctor

```sh
"$v" doctor
```

It prints `ok` when the window answers, the sample is mounted and no source file is newer than the build. Run it before the first drive and after any failed one.

## Drive

Read [the feature map](features/README.md), then follow the file for each feature the change touches. `"$v" tree` lists every name you can press or expect.

## Evidence

`"$v" shot NAME` saves the window as `dist/verify/evidence/NAME.png` with its text in `NAME.txt`. Git ignores `dist/`.

A proof has three parts:

- the action, made through the window with `press`, `check`, `type` or `key`
- the state it produced, from `expect`, `refute` or `shot`
- for cleanup, the folders on disk before and after

`frame` replays a scripted tour without a window. It proves that the map renders, not that a control works.

## Cleanup

```sh
"$v" stop
```

It closes the Leech it started, removes the sample and keeps the evidence. Run it after a failed drive too.

## Other systems

The driver is macOS only. On Linux, `leech FOLDER --time` and `--render` work without a window. On Windows, `tools/windows.ps1` runs the smoke tests.
