# Contributing to Leech

Search existing issues and pull requests before starting work. If someone has reported the same problem, add a small reproduction to that issue instead of opening another. The issue templates are optional; use a blank issue when neither fits.

Keep each pull request focused on one change. For triage, reuse existing labels such as `bug`, `enhancement`, `documentation` or `question`.

See [Development](README.md#development) for `blood test`, `blood check` and `blood lint`. Report the checks you actually ran and any affected platform you couldn't test.

## Examples

- Issue title: name the symptom or need, e.g. `Windows: incomplete caches appear in the review list`.
- PR or commit title: `fix(windows): report skipped folders`, `feat(cleanup): preview selected caches`, or `docs: explain cache labels`. Scopes are optional.
- Branch: a short name like `fix/windows-cache-eligibility` is enough; no particular format is required.
- In the PR description, use `Fixes #123` for a complete fix or `Related to #123` for a partial change.
- Show motion with a GIF or a static change with a screenshot. Use `N/A` when the change isn't visual.
- For performance claims, compare the same workload before and after. For file operations, use disposable samples and say which files changed or stayed intact.
