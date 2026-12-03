---
name: code-review
description: Review this branch's changes against a base ref using git diff. Runs lean by default — your own analysis plus a parallel codex review, verified inline. When the PR or branch names a Notion task (GEN-<n>), checks the whole PR against the task's requirements and acceptance criteria, in both directions. A parallel agent states the whole PR's Problem / Core change / Goal (pr-description format), its design impact (design-impact skill) and an ASCII diagram (show-me skill); --summary drops the diagram. A second agent then judges from the base code whether the problem is real and whether a smaller fix would reach the same goal, reported as an `Approach fit` verdict. A third agent checks the code against the Goal, the PR body and the READMEs: does it do what they claim, safely, on every corner case. Heavier engines (an inline multi-agent review workflow, the topology-review skill) are opt-in via --deep / --topology / max. Assigns round-scoped IDs, persists the report through the save-plan skill, and ends with a summary table. Use when the user runs /code-review, or when the pr-review-followup skill needs a review scoped to new changes.
when_to_use: reviewing branch/uncommitted work against a base ref; for reviewer feedback on an open PR use pr-review instead
argument-hint: "[--base <ref>] [--deep] [--topology] [max] [--summary]"
---

# Code Review

Review the changes in this branch against a base ref using git diff.
Defaults to main/master if `--base` is not provided.

Determine the base ref as follows:
- If an argument `--base <ref>` is provided in this prompt, use that ref.
- Otherwise, try `git diff main` first; if that fails or returns nothing, try `git diff master`.

## Shell discipline

Every bash call this skill makes — and every one its subagents make — is a single
plain command: no `$(...)` or backticks, no `&&`/`;` chains, no redirects or
heredocs. Those shapes are classified as dangerous before allowlist matching and
stall the review on a permission prompt. When a command needs a computed value
(merge-base, branch name, PR number), resolve it in its own call and substitute the
literal result into the next one.

## Engine selection

**Default is lean: your own analysis + codex, verified inline. Nothing else.**
Extra engines cost real money and run only when explicitly asked for.

| Invocation | Engines |
|---|---|
| `/code-review` | your analysis + codex |
| `/code-review --deep` | + inline multi-agent review workflow |
| `/code-review --topology` | + topology-review skill |
| `/code-review max` | all of the above |

Never add an engine the invocation did not ask for. If the diff looks like it
would benefit from one — e.g. it merges processes or turns a `T` into a `Vec<T>` —
say so in one line at the end of the report and let the user re-run with the flag.
Do not escalate on your own initiative.

## When lean is not enough

Right after resolving the base ref, run `git diff --stat <ref>` and count the
changed files. Over ~10 changed files, or when one edit is repeated across many
call sites, a single-pass lean review does not cover the diff — one reader catches
the first instance of a repeated defect and misses the third.

Do not silently narrow the scope, and do not escalate on your own. Review the whole
diff as best you can and make the shortfall the **first line** of the chat summary:

`Lean coverage is insufficient for this diff (<N> files) — re-run with --deep.`

## Reading policy

Read the diff first. Then read **only** what you need to judge it:

- The enclosing function/module of each hunk, and direct callers of anything whose
  signature or behaviour changed.
- The full file only when the hunk's correctness genuinely depends on distant state
  in that file (invariants, init order, shared mutable state). Not by default.
- For declarative config, sibling files in the same directory and anything the diff
  transitively references.
- The source and sink of data a hunk handles — see "Beyond the hunk".

Do not read every changed file end to end. That habit is what makes this review
expensive, and it rarely changes a verdict.

## Objectives

1. **Logical flaws** — Bugs, incorrect assumptions, edge cases, off-by-one errors,
   race conditions, improper error handling, broken invariants.
2. **Regression risk** — Changes that could break existing behavior. Note whether
   tests cover the affected paths; if not, describe what scenarios need coverage.
3. **Data correctness** — Data corruption risks, SQL query issues (injection, wrong
   joins, missing transactions), race conditions on reads/writes/inserts.
4. **Dead code** — Unreachable code, unused exports/functions/variables. Propose removal.
5. **Code quality** — Violations of DRY, unnecessary complexity, poor naming,
   missed abstractions. Suggest a concrete fix, not just a flag.
6. **Simplification opportunities** — Code that could be meaningfully shortened or
   clarified without changing behavior: unnecessary abstractions, overly defensive
   checks, verbose constructs replaceable by a standard library call, or logic that
   can be collapsed. Provide the simplified version inline. Only flag if it reduces
   lines or cognitive complexity meaningfully — style and naming go to objective 11.
7. **Code reusability** — Check shared libraries before writing utility logic.
   For TS: use typescript-common (expected location $HOME/marinade/typescript-common/)
   if a package from that is present in package.json; if not, notify that it should
   be considered.
8. **Security awareness** — Avoid exposing secrets or credentials in code, validate
   and sanitize inputs, prefer well-maintained libraries over custom crypto/auth,
   and flag suspicious patterns (SQL injection, unsafe deserialization, overly
   permissive access controls).
9. **Configuration & manifest consistency** — Only when the diff touches K8s/Helm/
   Kustomize/Argo/Terraform/CI config: read `config-review.md` in this skill's
   directory and apply it. Skip entirely otherwise.
10. **Marinade conformance** — Only when the repo owner is `marinade-finance`: read
   `marinade-review.md` in this skill's directory and apply it, to the diff and to
   every suggested fix. Skip entirely otherwise.
11. **Code style** — Diff lines that break a convention the repo already follows
   (naming, formatting, idioms, file layout, error and log patterns) or a rule in
   CLAUDE.md (comments, docs). Always report it, always P3. Cite one existing line
   that follows the convention; a taste with no convention behind it is not a finding.

Only report problems. No praise, no neutral observations.

## Targeted checks

The objectives say what to look for; these say how to find it without re-reading the
repo. Each one is a grep over the diff's own symbols, not a file read — run it, then
judge the hits. This list is what keeps the lean path from being a shallow path.

- **Every caller of a changed signature.** For any function, method or type whose
  signature, return shape, nullability or error behaviour changed, grep its name
  repo-wide and check each call site. Never assume the diff updated them all.
- **Early returns and error paths.** A `return`/`throw`/`?`/`catch` added to or
  removed from a touched function — establish what now skips the code below it.
- **Missing `await`.** Grep the diff for async calls without `await`, and for
  `.map(async` / `forEach(async` with no awaited `Promise.all`.
- **Resource lifecycle.** Connections, locks, streams, subscriptions and intervals
  created in the diff: opened once, or once per call? Released on every path,
  including the error path?
- **Check-then-act.** For each value the diff reads and then acts on (a cap, a
  balance, an existence check), list every actor that can write it in between: the
  HTTP handler and the watcher on the same input, each replica of a periodic loop,
  redo replay. Name what serializes them — a unique key, a conditional
  `UPDATE … WHERE <old state> RETURNING`, a lock held from read to commit. None →
  finding. Rate it from the deployment (replica count, paths that fire on every
  request), never from how often a user repeats the action.
- **Two sources, one decision.** A decision combining inputs that update at different
  moments (chain and DB, two RPC reads, cache and source): name the event that moves
  each and check the decision in the gap. Re-run it when a diff or a fix changes
  where one input comes from.
- **Side effect before the record.** An on-chain mint/burn or external call before the
  DB write that records it: what does a second actor do in between, and what happens
  when the commit fails or its outcome is unknown? Claiming the row first is the safe
  order.
- **Locks against the pool.** A lock or transaction held across RPC or I/O: count the
  pooled connections each path holds while it waits against the pool size.
- **Beyond the hunk.** For data a hunk handles, check where it comes from, how large
  it can get, and where it goes — the defect often sits just outside the diff.
- **Money arithmetic.** Token amounts, rates and balances on JS `number` rather than
  `Decimal`/`bigint`; float equality; rounding direction on a value that leaves the
  process.
- **Test coverage of changed branches.** For each new conditional branch, grep the
  test files for the symbol. Name the uncovered scenario — do not just note absence.
- **Reuse before new utility code.** For every new helper in the diff, grep for an
  existing equivalent (and typescript-common for TS) before accepting it.

## Review lessons

Lessons are checks learned from past misses, one line each, approved by the user.
They live in `lessons/` in this skill's directory. Read them right after the
`gh pr view` call in Task conformance, as one Read per file that exists:

- `_global.txt` — always.
- `marinade.txt` — when the repo owner is `marinade-finance`.
- `<repo>.txt` — the repo name from the PR URL, or from `git remote -v` with no PR.

A plain line is a targeted check: run it whenever the diff touches its area, even
when the code it names sits outside the hunks. A finding a lesson produced names
it: `Lesson: <file>:<first words of the line>`. A line starting `skip:` names a
point the user declined before — drop a candidate it matches at verification.

Never edit these files from this skill. New lines come only through the
`review-lesson` skill, after the user approves them.

## Change description — always, in parallel

The report says what is wrong with the diff. The reader also needs to know what the
PR is for and what it does. A subagent writes that while you review, so it costs no
serial time.

The description is the PR block of the `pr-description` skill, steps 4-5: Problem,
Core change, Goal, then bullets. It always covers the whole PR — `PR_RANGE` is
`origin/<baseRefName>...HEAD` from the `gh pr view` call, or the base ref when there is
no PR — so a scoped run from pr-review-followup still states the PR's purpose. The
design-impact and diagram parts stay on `<BASE_REF>`, the slice under review.

The same agent also runs the `design-impact` and `show-me` skills. Resolve the absolute
`SKILL.md` paths of `pr-description`, `design-impact` and `show-me`, which sit next to
this skill's directory, and substitute them.

Kick it off right after the `gh pr view` call in Task conformance, alongside codex:

```
Agent({ subagent_type: "Explore",
        model: "sonnet",
        description: "Describe branch changes",
        prompt: "Read-only. Every bash call is one plain command. Read <PR_DESCRIPTION_SKILL_MD>,
                 steps 4 and 5 only. Run `git diff --stat <PR_RANGE>`, then `git diff
                 <PR_RANGE>`, and the PR body: <PR_BODY or 'none'>. Write the PR block those
                 steps define — Problem, Core change, Goal lines, then 3-6 bullets — for the
                 net effect of the whole PR. Problem says what is wrong or missing at base,
                 not what the PR adds. No findings, no verdicts, no praise. Then read
                 <DESIGN_IMPACT_SKILL_MD> and follow it with `--base <BASE_REF> --embedded`.
                 Then read <SHOW_ME_SKILL_MD> and follow it with `--base <BASE_REF>
                 --embedded`, drawing what the design-impact block names. Return three parts
                 in order: PR block, design-impact block, diagram block." })
```

This is the shape the PR block must come back in:

```
**Problem:** A failed export run is reported as done, so nobody re-runs it.
**Core change:** The report row is written from the run's outcome, not before the run.
**Goal:** The report lists only exports that finished.

- Record each export's result after it completes, failures included
- Exit non-zero when any export failed, so the scheduler retries it
```

**With `--summary`** drop the show-me step from the prompt and return two parts, PR
block and design-impact block.

If the agent is unavailable or errors, write its parts yourself from the diff you
already read, following the skills. They are never skipped, and never retried with a
second agent.

## Approach check — always, after the description

The other engines ask whether the code is right. This asks whether it is the right
code: is the Problem real at base, and would a smaller change reach the same Goal?
A cold agent judges it, so your own reading of the diff does not anchor the verdict.

Start it as soon as the description agent returns its PR block. The deep engine is
usually still running then, so it adds no serial time. Resolve the absolute path of
the `pre-pr-design-pass` skill's `SKILL.md` and substitute it.

```
Agent({ subagent_type: "general-purpose", model: "fable",
        description: "Judge the PR's approach",
        prompt: "Read-only: no edits, no git state changes, no GitHub writes. Every bash call
                 is one plain command. The PR states its purpose as:
                 <PR_BLOCK>
                 Its diff is `git diff <PR_RANGE>`. Read <PRE_PR_DESIGN_PASS_SKILL_MD>, sections
                 'Read the base, not the diff', 'Two constraints that bind harder than the
                 goal' and '4. Design lenses', and apply them as a reviewer. Read the base
                 version of each touched file with `git show <PR_BASE>:<path>`. Answer two
                 questions. 1: does the base code show the Problem — cite file:line? 2: does
                 a smaller change reach the same Goal — reusing a base mechanism, touching
                 fewer places, one mechanism instead of two? Everything the Goal names is a
                 fixed constraint; never trade it for a smaller diff. Return line 1 exactly:
                 `Approach fit: SOUND|SIMPLER EXISTS|PROBLEM UNCLEAR — <one sentence>`.
                 SIMPLER EXISTS adds: the alternative in 1-3 sentences, the base file:line it
                 reuses, the diff parts it replaces and a rough line count saved. PROBLEM
                 UNCLEAR adds: what in the base contradicts the Problem or fails to show it.
                 Answer SOUND unless the alternative is clearly smaller and equally correct." })
```

`<PR_BASE>` is `origin/<baseRefName>`, or the base ref when there is no PR.

The `Approach fit` line always goes into the report. `SIMPLER EXISTS` and `PROBLEM
UNCLEAR` also become a P2 candidate, engine `approach`, anchored at the core change's
`file:line`. Its failure scenario is the cost: the code and mechanisms the PR adds
that the alternative avoids, or the base evidence the Problem lacks. It goes through
the verification ladder like any other candidate.

If the agent is unavailable or errors, write `Approach fit: not judged (<reason>)` and
go on. Never fill the verdict in yourself — it would be anchored on your review.

### Design re-check — after verification

`Approach fit` judges the PR's design before any finding exists, so `SOUND` can sit
above a finding that undoes a design property. Once the ladder has run, send the
surviving findings back to the same approach agent with SendMessage — it already holds
the base, so this is one turn, not a new agent:

```
SendMessage({ to: "<approach agent id>", summary: "Classify findings by design level",
  message: "These findings survived verification, one per line: <ID> | <file:line> |
            <claim> | <failure scenario>. For each, against the base you read, rule:
            DESIGN — the PR removes a property the base guaranteed (self-healing,
            ordering, idempotency, a check on every path) or changes behaviour that
            callers or other services rely on; LOCAL — a fix inside the touched code
            restores it. Correct any claim in the finding the base contradicts. Return
            one line each: `<ID> | DESIGN|LOCAL | <base file:line> | <reason; correction
            if any>`, then the line `Approach fit: <verdict> — <sentence>` restated,
            adding `; <n> design regression(s): <IDs>` when any finding is DESIGN." })
```

Each finding carries its level into the report and table. A correction replaces the
claim or failure scenario it contradicts, everywhere the finding is written. The
restated `Approach fit` line replaces the first one. Agent unavailable → level
`not judged` on every finding.

## Goal check — always, after the description

The approach check asks whether this is the right code. This asks whether the code
does what the PR says it does: every claim met, on every input, without harm on the way.
It is judged against the stated intent, not against the diff's own logic, so a cold agent
runs it.

Start it together with the approach agent, as soon as the description agent returns its
PR block.

```
Agent({ subagent_type: "general-purpose", model: "fable",
        description: "Check code against goal",
        prompt: "Read-only: no edits, no git state changes, no GitHub writes. Every bash call
                 is one plain command. The PR's purpose, as a reviewer summarised it:
                 <PR_BLOCK>
                 The author's PR body: <PR_BODY or 'none'>
                 The diff is `git diff <PR_RANGE>`. Run `git diff --name-only <PR_RANGE>`, then
                 read README*.md at the repo root and in every directory of a changed file and
                 its parents. Collect the claims: the Goal, each PR-body statement of behaviour,
                 each README passage on the changed behaviour. Then judge the code, citing
                 file:line:
                 1. Coverage — each claim is done by the code, on the path that runs in production.
                 2. Corner cases — inputs and states where a claim stops holding: empty, zero,
                    max, null, duplicates, concurrent callers, retry or restart midway, partial
                    failure, first run with no stored state, data written by the old version.
                 3. Safety — harm the change can do on the way to its goal: lost or duplicated
                    data or funds, an action run twice, inconsistent state left on failure,
                    wider access.
                 4. Clarity — a reader cannot find where the goal is done: it is spread, named
                    for something else, or hidden behind a non-obvious invariant with no comment.
                 5. Drift — a README or PR-body statement the diff makes false, or a behaviour
                    change an operator needs that no README mentions.
                 Report only defects tied to a claim. Whether a smaller change exists is out of
                 scope. Every candidate needs a concrete scenario: the input or state, and the
                 wrong outcome. Return line 1 exactly: `Goal check: MET|GAPS — <n> candidates,
                 <one sentence>`. Then one line per candidate: `P<1-3> | <file:line> | <claim
                 broken> | <scenario> | <suggested fix>`. P1: the Goal fails on a path that
                 runs, or safety harm. P2: a corner case a real caller reaches. P3: clarity and
                 drift." })
```

The `Goal check` line always goes into the report. Each candidate line becomes a
candidate with engine `goal` and goes through the verification ladder like any other;
survivors then go through the design re-check.

If the agent is unavailable or errors, write `Goal check: not run (<reason>)` and go on.
Never fill it in yourself — it would be anchored on your review.

## Parallel codex review

Codex runs on a separate quota, so it is the cheapest second opinion available.
Always run it.

1. **Kick it off early.** Right after resolving the base ref and before reading
   files, run it as a background bash call:
   ```
   codex exec review --base <ref>
   ```
   Use `Bash` with `run_in_background=true`; the harness captures stdout/stderr of
   the background call, so no redirect is needed.
2. **Do your own review** meanwhile. Do not wait for codex — your analysis is
   independent and primary.
3. **When codex finishes**, read its captured output from the background task result.
4. **Integrate**: valid finding you missed → add it; duplicate of yours → keep
   yours; wrong or noise → drop it.

If `codex` is not installed (`which codex` fails) or the call errors, note the
reason in one line and continue.

## Task conformance — when the branch is linked to a Notion task

The other engines ask whether the code is correct. This asks whether it is the code
the task asked for. Cheap — one Notion fetch — so it runs on every invocation that
finds a task.

1. **Get the task.** Run `gh pr view --json url,number,title,body,baseRefName`
   right after resolving the base ref; keep the result for Reporting. Then invoke
   the `gen-task` skill, passing any `GEN-<n>` or `notion.so` link already known; it
   runs forked, so wait for its result. `Task: none` → print its line and skip this section.
   Otherwise its numbered `Asks` are the list judged below.
2. **Judge against the whole PR**, not the `--base` slice: `git diff
   origin/<baseRefName>...HEAD` (or the base ref when there is no PR). A scoped run
   from pr-review-followup would otherwise report done work as missing. Each ask gets:
   - **MET** — cite the `file:line` that does it.
   - **PARTIAL** — what is done, what is missing.
   - **MISSING** — nothing in the diff does it.
   - **DIVERGENT** — the diff does it differently from what the task says.
3. **Then the reverse direction:** changes in the diff that no ask explains. Flag
   only behaviour changes — not refactors or tests serving an ask.

PARTIAL, MISSING and DIVERGENT asks become findings, priority by the ask's weight
(a core requirement is P1). An unexplained change becomes a P3 finding — scope
creep or a task that is out of date; say which looks likelier. They go through the
verification ladder like any other candidate; the engine is `task`.

The extracted asks are the `--criteria` for the topology engine when it runs.

## Deep review engine — only with `--deep` or `max`

The heavy engine is a workflow this skill carries itself. **Claude Code ships no
workflow named `code-review`** — `Workflow({name: "code-review"})` fails with
`not found`. Pass the script below inline via `script`, so the engine travels with
the skill and cannot be silently absent.

```
Workflow({
  args: { base: "<BASE_REF>", level: "<LEVEL>", lessons: ["<abs path of each lesson file read>"] },
  script: "<the script below, verbatim>"
})
```

`lessons` lists the absolute paths of the lesson files Review lessons read; each
finder reads them itself, so no line is copied by hand. Pass `[]` when there are none. `extra` is a list of `{key, brief}` dimensions
appended to the four built-in ones — see the end of this section.

`LEVEL` is `high` for `--deep` and `xhigh` for `max`. It sets each agent's
reasoning effort and how many skeptics rule on each candidate — one for `--deep`,
three with a majority rule for `max`. Never run it below `high`: `--deep` is the
pre-merge verification pass, and a discounted run of the expensive engine is the
worst of both — you pay for it and still do not know what it missed.

Cost: one finder per dimension plus one verifier per pooled candidate (three under
`max`). Every candidate is verified; none is dropped for cost.

```js
export const meta = {
  name: 'code-review-deep',
  description: 'Fan out review dimensions over a diff, then adversarially verify each finding',
  phases: [
    { title: 'Review', detail: 'one finder per review dimension', model: 'sonnet' },
    { title: 'Verify', detail: 'skeptics try to refute each pooled candidate', model: 'fable' },
  ],
}

const FINDINGS = {
  type: 'object',
  properties: {
    findings: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          file: { type: 'string' },
          line: { type: 'number' },
          summary: { type: 'string' },
          failure_scenario: { type: 'string' },
          suggested_fix: { type: 'string' },
          priority: { type: 'number' },
        },
        required: ['file', 'summary', 'failure_scenario', 'priority'],
      },
    },
  },
  required: ['findings'],
}

const VERDICT = {
  type: 'object',
  properties: {
    verdict: { type: 'string', enum: ['CONFIRMED', 'PLAUSIBLE', 'REFUTED'] },
    evidence: { type: 'string' },
  },
  required: ['verdict', 'evidence'],
}

const DIMENSIONS = [
  { key: 'correctness', brief: 'Logical flaws, wrong assumptions, edge cases, off-by-one, race conditions, improper error handling, broken invariants. Trace every early return, throw and `?` the diff adds to or removes from a touched function, and establish what now skips the code below it. Async calls with no await, including `.map(async` and `forEach(async` with no awaited Promise.all. Connections, locks, streams, subscriptions and intervals created in the diff: opened once or once per call, and released on every path including the error path. For data a hunk handles, check where it comes from, how large it can get, and where it goes — the defect often sits just outside the diff.' },
  { key: 'regression', brief: 'Behaviour existing callers rely on that this diff changes. Grep repo-wide for every call site of anything whose signature, return shape, nullability or error behaviour changed — never assume the diff updated them all. For each new conditional branch, grep the test files for the symbol and name the uncovered scenario.' },
  { key: 'data-security', brief: 'Data corruption, SQL injection, wrong joins, missing transactions, races on read/write/insert. Token amounts, rates and balances on floating point instead of Decimal/bigint; float equality; rounding direction on a value that leaves the process. Secrets or credentials in code, unvalidated or unsanitized input, hand-rolled crypto or auth where a maintained library exists, unsafe deserialization, overly permissive access control.' },
  { key: 'quality-reuse', brief: 'Dead or unreachable code, unused exports, DRY violations, unnecessary complexity, overly defensive checks, verbose constructs a standard-library call replaces. Give the simplified version inline. Report only what meaningfully cuts lines or cognitive load. Code style: every diff line that breaks a convention the repo already follows (naming, formatting, idioms, error and log patterns) or a CLAUDE.md rule (comments, docs) — always priority 3, its failure scenario is the broken convention plus one existing line that follows it; a taste with no convention behind it is not a finding. New helper code that duplicates something the repository already provides: grep for an existing equivalent behind every new helper in the diff. For TypeScript, also judge whether the shared typescript-common package should own it instead.' },
  ...(args.extra || []),
]

const base = args.base
const effort = args.level === 'xhigh' ? 'xhigh' : 'high'
const skeptics = args.level === 'xhigh' ? 3 : 1
const lessons = args.lessons?.length
  ? `\n\nLessons from past misses: read ${args.lessons.join(', ')}. Ignore lines starting with \`skip:\`. Run every other line whose area the diff touches, even where the code it names lies outside the hunks.`
  : ''

const rounds = await parallel(DIMENSIONS.map(d => () => agent(
  `Review the changes of \`git diff ${base}\` in this repository. Your dimension, and nothing else: ${d.brief}${lessons}\n\n` +
  `Read the diff first. Then read only the enclosing function or module of each hunk, plus the direct callers of anything whose signature or behaviour changed. Read a whole file only when a hunk's correctness genuinely depends on distant state in it. Do not read every changed file end to end.\n\n` +
  `Report only defects — no praise, no neutral observations. Every finding needs a concrete failure scenario: the specific inputs or state, and the wrong output, crash or corruption they produce. Omit anything you cannot give such a scenario for, except code style where your dimension asks for it. priority: 1 high, 2 medium, 3 low.`,
  { label: `find:${d.key}`, phase: 'Review', schema: FINDINGS, effort, model: 'sonnet' }
)))

// No file:line dedup: one line can hold distinct defects; the ladder's Dedup step merges by mechanism.
const pooled = rounds.flatMap((round, index) =>
  round ? round.findings.map(f => ({ ...f, dimension: DIMENSIONS[index].key })) : [])

if (!pooled.length) {
  log('no candidates from any dimension — nothing to verify')
  return { findings: [] }
}

pooled.sort((a, b) => a.priority - b.priority)
log(`verifying all ${pooled.length} candidates`)

const ruled = await parallel(pooled.map(f => () =>
  parallel(Array.from({ length: skeptics }, (_, i) => () => agent(
    `Argue against this review finding, then rule on it.\n\n` +
    `File: ${f.file}${f.line ? ':' + f.line : ''}\n` +
    `Claim: ${f.summary}\n` +
    `Alleged failure: ${f.failure_scenario}\n\n` +
    `Read the code at current HEAD, locating it by symbol rather than by the line above. Hunt for what kills the claim: an upstream validation, a schema constraint, a type, a caller-side invariant that makes the scenario impossible — that is the commonest refutation. Then check that some caller can actually reach the failing input.\n\n` +
    `REFUTED if the reasoning does not survive contact with the code. CONFIRMED if the defect is real and the scenario holds. PLAUSIBLE only when the reasoning stands but the code at hand cannot settle it. Default to REFUTED when uncertain.`,
    { label: `verify:${f.dimension}#${i + 1}`, phase: 'Verify', schema: VERDICT, effort, model: i === 0 ? 'fable' : 'sonnet' }
  ))).then(votes => {
    const cast = votes.filter(Boolean)
    if (!cast.length) return null
    const refuted = cast.filter(v => v.verdict === 'REFUTED').length
    if (refuted * 2 > cast.length) return null
    const confirmed = cast.filter(v => v.verdict === 'CONFIRMED').length
    return {
      ...f,
      verdict: confirmed * 2 > cast.length ? 'CONFIRMED' : 'PLAUSIBLE',
      evidence: cast.map(v => v.evidence).join(' | '),
    }
  })
))

const survivors = ruled.filter(Boolean)
log(`${survivors.length} of ${pooled.length} candidates survived the adversarial pass`)
return { findings: survivors }
```

Passing `--deep` is itself the opt-in — do not ask for separate confirmation. The
call returns immediately with a run ID and notifies on completion, so continue with
your own analysis meanwhile.

It returns `{findings}`. Every entry already carries a `CONFIRMED` or `PLAUSIBLE`
verdict from the adversarial pass — carry that verdict through instead of
re-verifying, and fold them in on the same terms as codex. Candidates its skeptics
refuted never come back; that is what you paid for.

Its dimensions cover Objectives 1-8. **Objectives 9 and 10 are not among them** —
pass them through `extra` instead of assuming the engine looked:

- Diff touches K8s/Helm/Kustomize/Argo/Terraform/CI config →
  `{key: "config", brief: "Read <abs path of config-review.md> and apply it."}`
- Repo owner is `marinade-finance` →
  `{key: "marinade", brief: "Read <abs path of marinade-review.md> and apply it."}`

Each one adds a finder, so the cost line above grows by one agent per entry.

**If the `Workflow` tool is unavailable in this session, or the call errors, the
review the user asked for did not happen.** Do not bury it. Say so as the first line
of the chat summary, in these words:

`--deep requested but the deep engine did not run (<reason>) — this is a lean
review only.`

Then continue with the lean review. A degraded run must never read as a deep one.

**Iterating without resending the script.** Every invocation persists its script
under the session directory and returns the path. To adjust a dimension mid-round,
edit that file and re-invoke with `{scriptPath: "<path>", resumeFromRunId: "<runId>"}`
— unchanged `agent()` calls return cached results instantly and only the edited
stage onward re-runs.

## Topology engine — only with `--topology` or `max`

The engines above are **diff-anchored**: they read hunks and ask whether each hunk
is correct. A whole class of defect is invisible to that — where every hunk *is*
correct and the damage is to a property the old structure guaranteed for free. The
`topology-review` skill asks that different question.

It fans out six finder agents, so it runs only when explicitly requested.

```
Skill({ skill: "topology-review",
        args: "--base <BASE_REF> --embedded --thesis <one-line structural thesis> --criteria <acceptance criteria if known>" })
```

**Supply `--criteria` whenever you can get it** — the linked ticket, the PR body, or
what the user stated in conversation. Without it the acceptance-criteria lens returns
empty. Pass user-stated requirements verbatim.

Its findings arrive already adversarially verified — carry the verdict through, do
not re-verify. Two handling rules specific to this engine:

- A finding anchored to a line the diff did not touch is **expected**, not suspect.
  That is the signature of the class. Do not downgrade it for lacking a hunk.
- It distinguishes pre-existing defects whose blast radius this change multiplied
  from ones the change introduced. Preserve that distinction — it determines who
  owns the fix.

If the skill is unavailable or errors, report it the same way as a failed deep
engine: first line of the chat summary, naming the reason, stating that the
requested engine did not run.

## Reporting

- Check if there is an open PR for the current branch — reuse the `gh pr view` result from Task conformance (fall back to `gh pr list --head <branch>`).
- If a PR exists, store its URL and number. You will need these to construct permalink URLs.
- For every finding, include a clickable GitHub permalink to the relevant code (when the branch is pushed to github, otherwise construct nothing). Build the URL as:
  `https://github.com/<owner>/<repo>/blob/<branch>/<file>#L<start>-L<end>`
  If a PR exists, prefer the PR files-changed URL format:
  `<pr_url>/files#diff-<sha256-of-filepath>R<line>`

## Round detection and prior unaddressed findings

Before assembling the report, look up any prior saved review file so this run
can pick up where the last one left off.

1. Resolve `$SAVE_PLAN_PATH` (`python3 -c 'import os; print(os.environ.get("SAVE_PLAN_PATH",""))'`).
2. Scan for prior saved reviews of this PR: `<repo>--<branch>--pr-<N>*REVIEW*.md` when a
   PR exists — never the branch alone, since authors reuse a branch name for a new PR.
   With no PR, `<repo>--<branch>--*REVIEW*.md`.

**Delegate the scan and the extraction to the `locator` agent** — saved REVIEW
files reach 200KB+ and only the finding index is needed here. Give it this task:

> List the files in <resolved path> matching <glob>, newest by mtime first. From
> the newest one only, return verbatim, for every heading of any level that starts
> with `R<round>#<seq>-P<pri>`: the heading line, the section heading above it, the `file:line`
> reference, and the `Fix plan:` line. Never truncate a fix plan. Omit every other
> line. Also list the distinct `R<n>` values you saw. Lead with the ledger line.

Check the ledger before going on: headings found must equal headings returned.
Take `ROUND` from the highest `R<n>` it reports, plus one. Read the file inline
instead if the agent is unavailable or the ledger fails.
3. **Round detection:**
   - No matching file → `ROUND = 1`.
   - Matching file → parse findings for the highest `R<n>` ID and set `ROUND = highest + 1`.
4. **Prior re-verification:** use only the most recent matching file — it already
   carries forward everything still unaddressed from earlier rounds, so older files
   add context without adding findings. For each finding the agent returned from it,
   re-check against current code. Classify:
   - **ADDRESSED** — gone. Record ID in tally only.
   - **STILL_PRESENT** — carry forward, keep original ID.
   - **UNCERTAIN** — carry forward, keep original ID.

## Verify candidates (3-state ladder)

Pool the candidates from every engine that ran and put the unverified ones through
one verification pass. Candidates from the deep engine and the topology engine are
already verified — keep their verdict and skip them here.

1. **Dedup.** Collapse candidates pointing at the same line and the same mechanism,
   keeping the one with the most concrete failure scenario.
2. **Verify each remaining candidate inline, in this context** — re-read the
   relevant code and argue against the candidate. Do not spawn verifier subagents;
   you already have the files in context and a subagent would re-read them from
   cold. **The default path spawns no subagent except the change-description, approach and goal ones.**
   Only under `--deep` or
   `max`, and only when there are more than 8 unverified candidates, delegate to at
   most 4 parallel subagents.
   Each candidate returns exactly one of:
   - **CONFIRMED** — the defect is real and the failure scenario holds.
   - **PLAUSIBLE** — not confirmable from the code at hand, but the reasoning stands
     and it warrants a human look.
   - **REFUTED** — the reasoning does not survive contact with the code.
3. **Keep CONFIRMED and PLAUSIBLE. Drop REFUTED** — a refuted candidate reaches
   neither the report, the saved MD, nor the table.

A candidate with no concrete failure scenario is not a finding; drop it rather than
filing it as PLAUSIBLE. A code-style finding (objective 11) is the exception: its
scenario is the broken convention plus the cited line that follows it. It stays P3. Every surviving finding carries its verdict into the report.

Verification decides whether a candidate is real — it does not soften an objective.
Never downgrade a CONFIRMED finding to PLAUSIBLE to avoid reporting it.

## Finding IDs

Assign a unique ID to every current-run finding.

**Format:** `R<ROUND>#<seq>-P<priority>`

- `<ROUND>` — from the previous section.
- `<seq>` — 1-indexed within the round, unique across all priorities.
- `<priority>` — `1` (high) / `2` (medium) / `3` (low). Map from the severity
  you'd otherwise tag the finding with.

Carried-forward prior findings keep their original IDs.

## Output

The output happens in this strict order: **(1) summary in chat, (2)
save full report via the `save-plan` skill, (3) change description, then the final
table as the last step.**

Before producing any output, resolve the current date and time by running
`date '+%Y-%m-%d %H:%M %Z'` as its own bash call. Both the chat summary and
the saved REVIEW chapter must start with a line:
`Reviewed: <YYYY-MM-DD HH:MM TZ>`

### Step 1 — Chat summary

**Coverage banner first.** If any of these apply, they lead the summary, above the
prose, in this order — a requested engine that did not run, then a lean run that did
not cover the diff. Never demote one into a closing footnote; they change how much
the findings below are worth.

- Write a short prose summary.
- Task conformance in one line: `Task GEN-<n>: <m> of <k> asks met, <p> partial,
  <x> missing, <d> divergent, <u> unexplained changes` — or why it was skipped.
- The `Approach fit:` line, verbatim — the restated one from the design re-check.
- The `Goal check:` line, verbatim, with the count of its candidates that survived the ladder.
- If a PR exists, the summary MUST include the PR URL and clickable GitHub links (show directly in console whole link! with whole hash etc, no simplification via some md formatting) to all findings.
- If no PR exists, use blob permalinks against the branch instead.

### Step 2 — Persist the full report via the `save-plan` skill

Invoke the `save-plan` skill (pass `pr-<N>` as context if a PR exists; no
arg otherwise). Do not write any file directly.

The MD must contain **all detail useful for fixing**:
- File path + line range + clickable GitHub permalink for every finding
- Code snippets / current code
- Concrete suggested fix
- Verdict (`CONFIRMED` / `PLAUSIBLE`) and which engine surfaced it
- For carried-forward findings: original ID, round it came from, re-check notes.

Every finding's body uses its `<ID>` as the heading anchor (e.g. `### R1#1-P1 — ...`).

### Step 3 — Change description, then the final summary table (last step)

After `save-plan` reports the saved file path, print, in this order and nothing else:

1. The PR block from the parallel agent, under a `**Changes under review**` heading,
   in the shape shown in the section above. Trim any preamble the agent added.
   Directly under it, the `Approach fit:` and `Goal check:` lines.
2. The agent's design-impact block, verbatim.
3. The agent's diagram block, or its `Diagram: none` line, verbatim. Omitted under
   `--summary`.
4. The absolute saved-file path from step 2, on its own line.
5. The table. No prose after it.
6. If a PR exists, `PR: <full PR URL>` on its own line, as the **last** output.

The table rows, in this order:
1. Every carried-forward prior finding still unaddressed (STILL_PRESENT /
   UNCERTAIN), in original-ID order across all prior rounds.
2. Every current-run finding, `DESIGN` before `LOCAL`, then in ID order.

Table columns:

| ID | Level | Description | Recommendation | Decision |
|----|-------|-------------|----------------|----------|

- **ID** — e.g. `R1#1-P1`.
- **Level** — `DESIGN` / `LOCAL` from the design re-check; `—` for carried-forward items.
- **Description** — one-line summary (≤ 150 chars) of what / where.
- **Recommendation** — concise concrete fix (≤ 80 chars). Append ` (PLAUSIBLE)` for
  findings that verified as PLAUSIBLE rather than CONFIRMED. For carried-forward
  items append ` (STILL_PRESENT from Rn)` or ` (UNCERTAIN from Rn)`.
- **Decision** — your own call on every row, never blank: `Fix`, `Decline` or `Defer`,
  then a reason of ≤ 60 chars (`Decline — server deploys first, fallback is dead code`).
  A row only the user can decide says `Ask — <the question>`.

### REVIEW content structure

The chapter body is ordered as:

0. **Changes under review** — the agent's parts: PR block, then the `Approach fit:`
   line with any detail the approach agent returned, the `Goal check:` line, design-impact block, and the
   diagram unless `--summary`.
1. **Compound review** (first, primary) — your verified findings with the findings
   of whichever other engines ran folded in. Each finding uses its `<ID>` and
   carries its verdict and level. Note the engine that earned it (e.g. `codex`, `deep`,
   `topology/fan-out`).
2. **Task conformance** (when a task was found) — task id and link, then one line
   per ask: number, the ask, MET / PARTIAL / MISSING / DIVERGENT, `file:line` or the
   finding ID. Then the unexplained changes. When skipped, one line saying why.
3. **Carried-forward prior findings** (if any) — STILL_PRESENT / UNCERTAIN entries
   from prior rounds, original IDs preserved.
4. **Codex findings** — one line per codex finding, so the reader can audit what
   was done with each: `file:line` — the claim in ≤ 120 chars — `adopted as <ID>` |
   `duplicate of <ID>` | `dropped: <reason>`. Never paste codex's output verbatim;
   saved reviews are re-read by later sessions, and raw output is what made them
   hundreds of KB.

Do **not** paste the deep engine's or the topology engine's raw output into
the report — they are long and re-inflate context for little value. Instead, for
each engine that ran, record one line: how many candidates it produced, how many
survived, and for topology its thesis and which lenses fired. The thesis in
particular must appear — every
topology finding is conditional on it.

### Topology self-check (one line, always)

When the topology engine did not run, spend no agents and no file reads — just check
the diff you have already read against its triggers: one→many or many→one
(processes, queues, pods, databases, schedules; scalar ↔ collection); a new
discriminator on shared storage; a type gaining a collection variant; a per-instance
constructor now called per something else.

If a trigger fires, end the report with one line naming it:
`Topology trigger: <what> — re-run with --topology to cover it.`
If none fires, say `Topology triggers: none` and leave it there. Do not run the
engine on your own initiative either way.

End with one line naming which engines actually ran, the approach and goal checks among them,
and how many findings each contributed, then `Lessons: <n> loaded from <files>, <m> findings, <s> skipped`. A review that silently lost an engine must not read as a full-fanout
review. An engine that ran but returned nothing usable is **not** the same as an
engine that ran clean; state which happened. If a heavier engine was not requested,
say so plainly (e.g. `deep engine: not run (no --deep)`).
