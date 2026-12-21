---
name: delete-worktree
description: Retire the git worktree that holds a branch and switch the main checkout to that branch. Checks first, in one script — worktree locked, in use by a process, mid-rebase/merge, main checkout dirty, ignored files that removal would delete (build output like target/ or node_modules/ is fine). Fetches marinade and origin and reports the branch against its remote copy (in sync, unpushed, behind, diverged, local only); never pushes. Uncommitted and untracked work is carried over through a stash and popped in the main checkout. A branch only behind its remote is fast-forwarded. Never uses --force, never rebases.
when_to_use: the user is done working in a worktree and wants the branch back in the main checkout — "delete the worktree and switch to <branch>"
argument-hint: "[--drop-ignored] <branch>"
model: haiku
---

# Delete worktree

Arguments: $ARGUMENTS

Run from the repository's main checkout, as one bash call, passing the arguments through:

```
bash ~/.claude/skills/delete-worktree/delete.sh [--drop-ignored] <branch>
```

The script checks everything before it changes anything. Each output line is `STATUS<TAB>target<TAB>detail`:

- `FAIL` — stopped. Before `STASHED`, nothing was changed. Report the reason and stop.
- `WARN` — a fetch failed; the remote report may be stale.
- `REMOTE` — the branch against `marinade/<branch>` or `origin/<branch>` (its upstream first).
- `PRUNED` — the worktree folder was already gone; git's record of it was pruned.
- `STASHED` / `REMOVED` / `SWITCHED` / `FASTFORWARD` / `RESTORED` — the steps done.
- `CONFLICT` — the stash did not apply cleanly in the main checkout. It is kept; tell the user.
- `DONE` — finished.

Handling a `FAIL`:

- Ignored files listed: show them to the user. Rerun with `--drop-ignored` only after the user says they may go. Never copy or delete them yourself.
- Processes in the worktree, an operation in progress, a dirty main checkout, a locked worktree: the user's call. Never kill, abort, stash or unlock to get past one.
- Current folder inside the worktree: `cd` to the main checkout and rerun.

Never push, rebase or reset as part of this skill. A diverged or unpushed branch is reported, not fixed.

After changing `delete.sh`, run `bash ~/.claude/skills/delete-worktree/test.sh`; it must end with `all passed`.

## Output

1. One bold line: the outcome — switched to `<branch>`, worktree removed; or why it stopped.
2. The `REMOTE` state, and any `STASHED`/`RESTORED`/`FASTFORWARD`/`CONFLICT`/`WARN` line.
