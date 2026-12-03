---
name: ai-usage-review
description: Weekly retrospective of how the user and Claude worked together, read from the session transcripts of the last 7 days or since a given date. Gives evidence-backed suggestions for efficiency, better use of Claude, workflow gaps, the biggest drag and how to remove it, tools worth building or installing, and the strong points worth doubling down on.
when_to_use: the weekly Monday review of our collaboration, or when the user asks how to work better with Claude.
argument-hint: "[YYYY-MM-DD]"
---

# AI usage review

Arguments: $ARGUMENTS

## 0. Scope and sources

- Period: from the date in the argument; no argument → the last 7 days.
- Source: session transcripts of every Claude home (`~/.claude`, `~/.claude-work`, `~/.claude-work2`,
  any other `~/.claude*/projects`), modified within the period. Each home is a separate subscription;
  label every finding with its home. List per home with
  `find ~/.claude-work/projects -name '*.jsonl' -newermt <start-date>`.
- One-message sessions that start "Use only the Notion MCP tools" are `gen-task` fallbacks; count them, don't read them.
- Skip `/loop` re-prompts, image reads and subagent hand-backs when reading user messages.
- Read the transcripts, not only their names. For many or large files, use a scratchpad script.

Analyze the work we did in that period.

Every suggestion and every strong point cites its evidence: the project, the date, and the
moment in the session (a quote or a short description). No evidence → leave the point out.

## 1. Improve

Give suggestions on what I can improve:
- How to be more efficient myself and with using you.
- How to utilize your intelligence and ability better.

## 2. Workflow

Think how we can improve our mutual workflow and output:
- What are we missing?
- What is dragging us down the most, and how to overcome it?
- If we can build or install tools that would improve our cooperation, suggest them.

## 3. Strong points

Focus on what went well:
- What was joyous.
- What are my and our strong sides.
- Where should we hit the accelerator pedal even more.
