---
name: maintain-verification-skill
description: "Audit the verify-leech skill and its feature map against Leech: read every feature from source, drive every feature live, ship at most one PR of proven corrections."
disable-model-invocation: true
---

# Maintain a verification skill

Adapted for Leech from pstack's `maintain-verification-skill` (cursor/plugins pstack v0.15.51, MIT,
see `LICENSE`).

A feature map **drifts** as the app changes. This pass finds the drift in [`verify-leech`](../verify-leech/SKILL.md) and ships proven corrections. The unit of rigor is the feature: every feature file is read from source and every feature is driven live, without proving every bullet.

## Outcomes

End on one, and say which:

- **clean:** every feature got source and live coverage, and nothing needs shipping. No branch, no PR.
- **changed:** one PR ships proven corrections to the docs, the harness or the map.
- **blocked:** coverage could not finish, or a proven fix could not ship safely. Say exactly what blocked it.

## Edit scope

Edit only the verification skill's own folder: its `SKILL.md`, `features/` and the scripts it owns. Product code stays as it is. When the app no longer does what the map says, decide which it is: **doc drift** (fix the map) or a **product regression** (report it, and keep the map describing the intended behavior).

## Pass

1. **Index hygiene.** Read `features/README.md` and list its sibling files. Fix missing, extra, duplicate or dead entries.

2. **Source wave.** Launch one subagent per feature file, all in one message: `subagent_type: "Explore"`, `model: "sonnet"`, and a brief that says "do not edit files and do not start the app". Each returns: feature summary / source entry points / likely drift, with file citations, or none / one live recipe. Run `git status` after they finish.

3. **Reconcile.** Done when every feature file has a returned summary. Merge overlapping recipes into as few app states as you can. Spot-check the cited drift and leave clean claims alone. Then sweep recent commits for user-facing features missing from the map; call one missing only with a concrete source path.

4. **Live pass.** Run it even when the source wave found nothing. You drive; subagents never do. Follow the skill's own Launch section, with a new sample (`stop`, then `start`) for each feature file. Done when every feature has been driven at least once. Hold three invariants the whole pass:
   - **Doctored:** run doctor before the first drive, on each fresh session, and after any failed drive. When doctor cannot see the problem (a stuck UI on a healthy process), reset to a known state or relaunch.
   - **Evidence survives:** after every cleanup, check the evidence at its named location.
   - **No residue:** run `stop` after the last drive and after any drive that failed.

   A doctor failure caused by drift in the skill is drift: fix it within edit scope, restart only what the fix invalidated, and retry once before calling the pass blocked. A feature is `verified-unreachable` only with the concrete prerequisite (auth, entitlement, OS, outside state) and the route you tried; a prerequisite the map leaves out is drift. Tear everything down after the last drive, re-proofs included, and keep the evidence.

5. **Triage.** Each finding is one of three:
   - **Doc drift:** the user-facing description is wrong or missing. Fix it.
   - **Harness gap:** working behavior the harness cannot drive. Fix it: the script is executable, the skill body shows how to call it, and you drive the fix live before it ships.
   - **Product gap:** the app is broken. Record it for the user and keep it out of this PR.

6. **Ship or stop.** For **changed**: re-read every changed file, then commit in a fresh worktree off the latest upstream `main` and open one PR. For **clean** or **blocked**: no PR. Report the outcome and the coverage, feature by feature.

Keep short run notes (features covered, unreachable prerequisites, confirmed drift, outcome) in `dist/verify/`, out of the commit.
