---
name: fix-answer-push
description: Shortcut for "/fix-review-findings all you recommend, decline rest; /answer-existing-review ; commit and push". Fixes the findings the last review table recommended fixing, declines the rest, commits, pushes the PR branch, then replies on every thread.
when_to_use: a review round (pr-review, pr-review-followup, code-review, coderabbit-review-check) just ended with a recommendation of which findings to fix and which to decline, and the user accepts that recommendation as-is.
argument-hint: "[extra selector tweaks, e.g. 'also fix #4']"
---

# Fix, answer, push

Arguments: $ARGUMENTS

Typing this command is the user's explicit instruction to commit and push in this session.

1. Run the `fix-review-findings` skill with selector `all you recommend, decline rest` plus any tweak in the arguments. Its verify, plan, baseline and report steps all apply.
2. If any fix ends `Blocked` or `DISPUTED`, or the checks are red, stop after step 1 and report. Do not commit, push or post.
3. Commit only the files the fixes touched. Message: the repo's subject style (e.g. `[GEN-1234] ...`) plus a short body with the why. No AI attribution.
4. Push the current branch to the PR's remote (`~/.claude/scripts/git-pr-info.sh` gives REMOTE).
5. Run the `answer-existing-review` skill with every fixed and declined finding and its thread id.
6. If the round came from `pr-review`, run its step 14 (`review-lesson`).
7. End with: the commit sha, the per-thread reply lines from step 5, then `PR: <url>`.
