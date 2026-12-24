# Worktrees

Leech lists linked Git worktrees apart from cleanup folders and checks one on request. It never moves a worktree.

## Sub-features

- `tree-list` shows linked worktrees and their sizes.
- `tree-local` reads the branch state with local Git.
- `tree-github` also looks up the commit and its pull requests with `gh`.

## How to get to it (user POV)

- Choose `Worktrees` in the side panel, then a worktree.
- Choose `Check local Git` or `Check Git + GitHub PR`.

## Driving it with verify-leech.sh

The list and a clean worktree:

```sh
"$v" press "Worktrees"
"$v" expect "1 worktree to review"
"$v" press "side Git worktrees"
"$v" expect "Review only · no files will move"
"$v" refute "Move to Trash"
"$v" press "Check local Git"
"$v" expect "Clean"
"$v" expect "No cached remote contains HEAD"
"$v" shot worktree
```

An untracked file changes the verdict:

```sh
echo draft > "$sample/side/draft.txt"
"$v" press "Check local Git"
"$v" expect "Local changes or untracked files"
"$v" expect "Keep · inspect local files"
test -f "$sample/side/draft.txt"
```

## Gotchas

- The sample has no GitHub remote, so `tree-github` can only show `No GitHub origin`. A real result needs a repository on GitHub and a signed-in `gh`. Report it as not driven.
