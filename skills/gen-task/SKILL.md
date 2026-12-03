---
name: gen-task
description: Find the Notion GEN task linked to the current work and return its requirements as a fixed block — id, URL, title, status, numbered asks. Runs forked on Sonnet. Looks for the id in the argument, the branch name, the PR title and body, or a notion.so link. Exact id match only, never a guessed task. Judges nothing; the caller decides what to do with the asks.
when_to_use: a skill or the user needs the requirements of the GEN task behind a branch or PR — code-review task conformance, implement context, pre-pr-design-pass contract. To create a new task use maintenance-task.
argument-hint: "[GEN-<n> | <notion.so url>] [fresh]"
context: fork
agent: general-purpose
model: sonnet
---

# GEN task lookup

Arguments: $ARGUMENTS

This runs forked on Sonnet and cannot see the caller's conversation, so a caller
that knows the id passes it as the argument.

One plain command per bash call. No pipes, `;`, `&&`, redirects or `$(...)`.

## 1. Find the id

Take the first hit, in this order:

1. The argument — `GEN-<n>` or a `notion.so` link.
2. The branch name — `git branch --show-current`.
3. The PR — `gh pr view --json title,body`: title, then body, then a `notion.so`
   link in the body. No PR → skip this source silently.

Match the id case-insensitively, with or without brackets: `GEN-9202`, `gen-9202`,
`[GEN-9202]`. Normalise it to `GEN-<n>`.

Two different ids across the sources → stop and ask which one is meant.

## 1b. Cache

Every account shares one cache under `$K/gen-tasks/`. Resolve `$K` in its own call:
`python3 -c 'import os; print(os.environ.get("K",""))'`. Empty `$K` → skip the cache.

- Skip the lookup when the argument has `fresh`, or the id is only known from a link.
- Otherwise run `find <K>/gen-tasks -name GEN-<n>.md -mmin -1440`. It prints a path →
  `Read` it and return its Output block as is. Skip steps 2 and 3.
- After a successful fetch (step 2 or its Fallback, then step 3), `Write` the Output
  block to `<K>/gen-tasks/GEN-<n>.md`. Never cache the no-task line.

## 2. Fetch the task

Load the tools with `ToolSearch` (`notion-search notion-fetch`).

- A `notion.so` link → `notion-fetch` it.
- An id → `notion-search` for `GEN-<n>`. Keep only the hit whose id property is
  exactly `GEN-<n>`, then `notion-fetch` it.

Never fall back to the closest-looking task.

### Fallback — the claude-work account

This account may lack Notion access, and Notion hides pages it cannot see. Fall back
when `ToolSearch` finds no `notion-search` / `notion-fetch` (only an `authenticate`
tool, or nothing), a Notion call fails on auth or permissions, a link fetches as not
found, or the search has no exact hit.

1. `Write` a prompt file to the scratchpad: "Use only the Notion MCP tools. Read
   `~/.claude/skills/gen-task/SKILL.md`, do its steps 2 and 3 for `<GEN-<n> | link>`
   without its Fallback section, and print only its Output block."
2. Run `~/.claude/scripts/notion-via-claude-work.sh <prompt-file>` with a 600000 ms
   timeout.
3. Return the `Task:` block from its stdout. No block, or the script fails → the
   no-task line, reason `Notion unavailable (claude-work: <one-line cause>)`.

## 3. Extract the asks

From the page, list each requirement and acceptance criterion as a numbered item,
quoted or tightly paraphrased. A vague task gives a short list. Do not invent
criteria to fill it.

## Output

Exactly this block, and nothing else:

```
Task: GEN-<n> — <title>
URL: <notion url>
Status: <status>
Asks:
1. <ask>
2. <ask>
```

No task → exactly one line:

```
Task: none — <reason: no id found | Notion unavailable | no exact hit for GEN-<n>>
```
