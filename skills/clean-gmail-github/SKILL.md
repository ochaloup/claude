---
name: clean-gmail-github
description: Clean the GitHub notification label in Gmail through the claude.ai Gmail connector. Trashes CI "run failed" notifications and solana-improvement-documents "Request Access" issues, and marks unread PR and issue threads as read once closed or merged (state checked with `gh`). Sweeps one day at a time because Gmail search does not page reliably. Never touches Discussion threads, open PRs or issues, or mail outside the label. Trash is recoverable for 30 days.
when_to_use: the user wants the GitHub notification mail in Gmail cleaned up — CI failure noise removed, finished PR threads marked read
argument-hint: "[trash|read|all] [--label <name>] [--since YYYY-MM-DD] [--cancelled]"
---

# Clean Gmail GitHub label

Arguments: $ARGUMENTS

Defaults: action `all`, label `+github.com`, since 30 days ago. `--cancelled` also trashes "Run cancelled" threads.

## Setup

- Gmail tools missing (only `authenticate`) → stop. Tell the user to run `/mcp` and pick claude.ai Gmail. The `authenticate` tool cannot sign in from the session.
- Confirm the label name with `list_labels`. Search uses the display name: `label:+github.com`.
- Gmail web links (`#label/.../FMfcgz…`) are UI ids the API cannot resolve. Match on subject or sender instead.

## Sweeping

`search_threads` returns no page token, and repeated searches return different sets. Never trust one big search.

- Sweep one-day windows: `after:YYYY/MM/DD before:YYYY/MM/DD+1`, newest day first, back to `--since`.
- A window with 50 hits may be truncated: repeat it until a search returns nothing new.
- `resultCountEstimate` is not a count: it said 599 unread when the real number was about 140.
- Use `THREAD_VIEW_IDS_ONLY` when the query alone decides. Use `THREAD_VIEW_SUMMARY` when the subject is needed.
- Keep only `threadId repo number` in a scratchpad file, never whole results. This keeps context small.
- No batch calls exist. One `trash_thread` or `unlabel_thread` call per thread; send them in parallel.

## Action `trash`: CI failures

Query: `label:<label> subject:"run failed" cc:ci_activity@noreply.github.com`. Add `OR subject:"run cancelled"` only with `--cancelled`.

- The `cc:` filter guarantees only GitHub Actions mail matches, never a human thread that mentions "run failed".
- Catches "PR run failed: …", "Run failed: …" and "Attempt #2" re-runs.
- `trash_thread` each hit. Finish with one more search per window that must return nothing.

Also trash every SIMD access-request thread, read or unread, open or closed. It is the one Issue exception:
`label:<label> subject:"solana-improvement-documents" subject:"Request Access"`.

## Action `read`: finished PRs and issues

Query: `label:<label> is:unread (subject:PR OR subject:Issue)`.

1. Parse each subject: `[owner/repo] Title (PR #N)` or `(Issue #N)`. Skip `(Discussion #N)` and anything that doesn't match.
2. Write rows `threadId owner/repo N` to a scratchpad file.
3. Run `python3 ~/.claude/skills/clean-gmail-github/pr_state.py <file>`. Each line out is `threadId STATE repo#N`. It looks up each number once; the issues API serves PRs too.
4. `CLOSED` → `unlabel_thread` with `labelIds: ["UNREAD"]`. `OPEN` stays unread. `ERR:` is reported, not touched.

One PR or issue can have several threads: a title change starts a new one. Mark every thread of a closed one.

## Output

1. One bold line: `<t> trashed, <r> marked read, <o> left unread (open)`, plus the label and the date range.
2. Open PRs and issues left unread, grouped by repo, as counts.
3. `ERR:` rows and days not fully swept, if any.

Filters and the real fix are outside the connector. To stop CI mail at the source, point the user to GitHub Settings → Notifications → Actions. Gmail filters need the web UI.
