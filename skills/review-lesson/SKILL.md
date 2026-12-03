---
name: review-lesson
description: Learn from reviews that did better than mine. Proposes at most three review lessons — what another reviewer (human or bot) caught that my own code-review missed or underrated, a defect a later fix PR exposed (--retro), findings an earlier round missed — as detailed checks of what to look at more closely, asks the user which to keep, and appends only the ticked lines to the code-review skill's lessons files. A candidate that duplicates an existing line is merged into it when it adds concrete points, else skipped — both without asking. Never proposes skip lines, never adds a new line the user did not approve, never commits.
when_to_use: at the end of pr-review, pr-review-followup and coderabbit-review-check, which call it; code-review-marinade-all calls it only with --retro; or by hand when a review missed something. To run a review use code-review
argument-hint: "[<pr-url>] [--retro <prior-pr-url>] [<free-text lesson>]"
---

# Review lesson

Arguments: $ARGUMENTS

Lessons are one-line checks that `code-review` reads on every run. Each one costs
tokens on every review, so a line earns its place only if it will fire again. This
skill proposes; the user decides.

Lessons only ever add checks — what to look at more closely. Never propose a `skip:`
line: whether a point is a defect depends on the repo and the situation.

Every bash call is one plain command: no pipes, `;`, `&&`, redirects or `$(...)`.

## 1. Resolve the files

- Lessons dir: `lessons/` in the `code-review` skill's directory, next to this one.
  Resolve its absolute path.
- Repo owner and name: from the PR URL in the arguments or the conversation, else
  from `git remote -v`.
- Read each file that exists: `_global.txt`, `marinade.txt` when the owner is
  `marinade-finance`, `<repo>.txt`.

## Steps 2-4 run on Fable

Each lesson is read by every future review, so one Fable agent does steps 2, 3 and 4.
Write `<scratch>/lesson-input.md`: the PR URL and any `--retro` URL, the free-text
lesson, the other reviewers' findings from this conversation whose premise held,
findings marked `pre-existing`, the findings the user declined this round, the
resolved `$SAVE_PLAN_PATH` and the lessons file paths from step 1. Resolve the
absolute path of this `SKILL.md`. Then:

```
Agent({ subagent_type: "general-purpose", model: "fable",
        description: "Propose review lessons",
        prompt: "Read-only: no edits, no git state changes, no GitHub writes. Every bash call
                 is one plain command. Read <scratch>/lesson-input.md. Read <SKILL_MD> and do
                 its steps 2, 3 and 4. Return at most three lines, each
                 `<target file> | <lesson line>` for a new lesson or
                 `<target file> | adjust <existing line, verbatim> | <merged line>`, plus one
                 line per dropped candidate and its reason, or `none`." })
```

Agent unavailable or errored → do steps 2-4 inline and say so in one line.

## 2. Collect candidates

Take them from these sources, in this order:

1. **Free text** in the arguments — the user's own lesson.
2. **`--retro <prior-pr-url>`** — the current PR fixes code that a PR the user
   reviewed earlier touched. Read the prior PR's saved review under `$SAVE_PLAN_PATH`
   (finding headings only) and this PR's diff. Decide: which defect this PR fixes,
   whether it was inside the prior diff or one step from it, and whether the prior
   review had a finding for it. A miss becomes a candidate: the check that would
   have caught it. Name the defect class too (e.g. memory exhaustion from an
   unbounded read), so the check also catches its siblings, not only this instance.
3. **Caught by others** — a finding another reviewer (human or bot) raised in this
   conversation's pr-review, pr-review-followup or coderabbit-review-check round,
   whose premise held against the code. Compare it with my own review of the same
   branch: the saved REVIEW docs under `$SAVE_PLAN_PATH` matching
   `*--<branch>--*REVIEW*.md` (finding headings only) and my own threads on the PR.
   - `missed` — no matching finding. The candidate is the check that would have
     caught it.
   - `underrated` — a matching finding rated P3, deferred or declined, where the
     other reviewer showed a real impact. The candidate is the check that would have
     rated it right, e.g. sizing a race from the deployment, not from user habits.
4. **Earlier-round misses** — findings in this conversation marked `pre-existing`
   by pr-review-followup.

Findings the user declines in this round are never candidates. No saved review of my
own for the branch → source 3 has nothing to compare against; say so in one line.

## 3. Filter

First compare each candidate with every line in the lessons files from step 1.
One that overlaps an existing line is never a new line:

- it adds a concrete trigger, example or check the line lacks → `adjust`: rewrite
  that line to carry both, keep its URL and append the new one, stay under 300
  characters;
- it adds nothing concrete → drop it as a duplicate.

Then drop a candidate when:

- a `code-review` objective or targeted check already covers it — the review
  applied a known check badly, which is not a new lesson; say that in one line
  instead;
- it is a one-off fact no future diff would trigger;
- it restates a lint rule or a style preference.

Keep at most three, the most likely to fire again first.

## 4. Write each line

- **Scope.** `_global.txt` when it holds for any repo, `marinade.txt` when it is a
  Marinade convention, `<repo>.txt` when it names this repo's facts.
- **Shape.** The trigger, then the check in detail, then the source:
  `<when a diff …>, <what to trace or measure, and what proves it safe> (<PR URL>)`.
  One line, under 300 characters. Generic enough to fire again, concrete enough to
  act on. Example: `When a diff reads a request/response body or file, find where its
  size is bounded before it is buffered; unbounded → flag memory exhaustion, and ask
  for a test far over the bound that asserts peak memory (<PR URL>)`.

## 5. Ask

Adjusts and duplicates are never asked about; step 6 applies adjusts directly.

No new candidate survived → print `No lesson candidates this round.`, apply any
adjusts in step 6 and stop. Do not ask.

Otherwise one `AskUserQuestion`, `multiSelect: true`. One option per new candidate:
label is a short name, description is the full line and its target file. Wait.

## 6. Append

Replace each adjusted line in place with its merged line. Touch no other existing
line.

For each ticked option, append its line to the end of its target file; create the
file when it does not exist.

A file past 40 lines does not grow. Show the user its lines with the new one and
propose which to merge or drop; write only what they approve.

Report one line per appended lesson: `<file> — <line>`, one per adjusted line:
`<file> — adjusted: <merged line>`, and one per duplicate skipped:
`<file> — skipped, duplicate of: <first words of the line>`. Nothing changed →
`No lessons added.` Never commit.
