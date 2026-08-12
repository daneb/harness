# plumb

A thin terminal tool that drives systematic software development by
orchestrating agent CLIs through **mechanical quality gates**. A convention
plus a small CLI, not an application. See [PLUMBLINE-PLAN.md](PLUMBLINE-PLAN.md)
for the full design — principles, phased build order, and the evidence behind
each — and read **[PHILOSOPHY.md](PHILOSOPHY.md)** before your first task: it
explains why plumb will refuse you and how to respond effectively when it
does. **[TROUBLESHOOTING.md](TROUBLESHOOTING.md)** is the symptom → fix
reference for when something goes wrong.

> **Gates, not virtue.** An agent cannot advance a phase; only a passing gate
> (exit 0) can.

## Pipeline

```
SPEC ──G0──▶ PLAN ──G1──▶ IMPLEMENT ──G2──▶ REVIEW ──G2.5──▶ HUMAN ──G3──▶ MERGE ──▶ WRITEBACK
```

| Gate | Checks |
|---|---|
| pre-G0 | *(optional)* `plumb critique`: fresh-context, read-only agent attacks the draft spec — untestable criteria, ambiguity, conflicts with the repo. Advisory; never a gate |
| G0 | SPEC.md exists, has acceptance criteria, human set `Status: approved` |
| G1 | Plan references only real files/symbols; multi-task scopes disjoint |
| G2 | Repo's **own** lint/typecheck/tests don't regress past their recorded baseline; diff budget; scope respected. Refuses (exit 2) repos with no toolchain, or with checks that have no recorded baseline |
| G2.5 | Fresh-context, read-only reviewer verdict: `pass` / `concerns` / `blocking` |
| G3 | A human reads the diff. Interactive only — never automated |

### Logical flow

The one-liner above is the happy path. The real shape includes the failure
loops — every fail routes back to a phase, never past a gate:

```mermaid
flowchart TD
    spec["You write SPEC.md"] --> crit["plumb critique — optional<br>fresh-context attack, advisory"]
    crit -->|"Must-fix items: edit the spec"| spec
    spec -->|"you set Status: approved"| G0{"G0<br>approved spec with<br>acceptance criteria"}
    G0 -->|fail| spec
    G0 -->|pass| plan["Planner agent writes PLAN.md"]
    plan --> G1{"G1<br>real files and symbols,<br>disjoint scopes"}
    G1 -->|"fail: re-plan or fix PLAN.md by hand"| plan
    G1 -->|pass| impl["Implementer agent edits the task<br>worktree, branch task/name"]
    impl --> G2{"G2<br>repo's own checks vs. baseline,<br>diff budget, scope"}
    G2 -->|"exit 2: no quality bar, or no recorded baseline"| ref["Refused — add lint/test config,<br>or run plumb init to baseline, then retry"]
    ref -.-> G2
    G2 -->|fail| impl
    G2 -->|pass| rev["Fresh-context reviewer<br>writes review.md"]
    rev --> G25{"G2.5<br>pass / concerns / blocking"}
    G25 -->|"blocking — or concerns while review_blocking"| impl
    G25 -->|pass| G3{"G3<br>you read the diff —<br>interactive, never automated"}
    G3 -->|"reject: reason fed to next implement"| impl
    G3 -->|approve| merge["plumb merge<br>commit task branch, merge --no-ff,<br>decision record"]
    merge --> wb["Writeback: decisions/ —<br>plus Obsidian vault if PLUMB_VAULT"]
```

### One task, end to end

Who does what — you, the CLI, the gates, the agent runtime, and the task's
sandbox worktree. Every gate answers with an exit code (0 pass, 1 fail,
2 refused); a non-zero stops the command right there:

```mermaid
sequenceDiagram
    actor You
    participant H as plumb
    participant G as gates
    participant A as agent CLI (claude / kiro)
    participant W as task worktree

    You->>H: plumb spec add-retry
    H-->>You: SPEC.md scaffold — you write it
    You->>H: plumb critique add-retry (optional)
    H->>A: spec-critic, fresh context, read-only
    A-->>You: critique — fix, then set Status: approved
    You->>H: plumb plan add-retry
    H->>G: G0 — spec approved?
    H->>A: planner, read-only
    A-->>H: PLAN.md
    H->>G: G1 — real paths, disjoint scopes?
    You->>H: plumb implement add-retry
    H->>W: create worktree, branch task/add-retry
    H->>A: implementer — edits allowed, commits not
    A->>W: code + tests
    H->>G: G2 — repo's lint/typecheck/tests, budget, scope
    You->>H: plumb review add-retry
    H->>A: fresh-context reviewer, gets diff.patch + g2.log
    A-->>H: review.md with VERDICT line
    H->>G: G2.5 — verdict gate
    You->>H: plumb approve add-retry
    H-->>You: pager session — full diff + new-file contents
    You-->>H: approve, or reject with a one-line reason
    You->>H: plumb merge add-retry
    H->>W: commit on task/add-retry
    H->>H: merge --no-ff into your branch, write decisions/ record
    H-->>You: merged — worktree and task branch removed
```

## Quickstart

```sh
export PATH="$PATH:/path/to/plumb/bin"
cp templates/PRINCIPLES.md ~/.plumb/PRINCIPLES.md   # once, globally

cd yourrepo                    # must be git, must have its own lint/test config
plumb init                   # .tasks/, decisions/, AGENTS.md, .plumb.toml + a recorded baseline
git add -A && git commit -m "plumb init"   # commit the baseline — G2 reads it from HEAD
plumb spec add-retry         # scaffold .tasks/add-retry/SPEC.md
$EDITOR .tasks/add-retry/SPEC.md   # write it — the spec stays yours
plumb critique add-retry     # optional: fresh-context agent attacks the draft
$EDITOR .tasks/add-retry/SPEC.md   # fix what it caught; set "Status: approved"

plumb plan add-retry         # G0 → planner agent → PLAN.md → G1
plumb implement add-retry    # implementer agent → G2 (lint/tests vs. baseline, scope/budget)
plumb review add-retry       # fresh-context reviewer → review.md → G2.5
plumb approve add-retry      # G3: you read the diff
plumb merge add-retry        # commit + decisions/ record
```

## Commands

Pipeline, in order:

| Command | What it does |
|---|---|
| `plumb init [dir]` | set up `.tasks/`, `decisions/`, AGENTS.md, `.plumb.toml` — and record a baseline for any discovered check plumb hasn't already baselined |
| `plumb spec <task>` | scaffold `.tasks/<task>/SPEC.md` — then you write it and approve it |
| `plumb critique <task>` | fresh-context agent attacks your draft spec (advisory, pre-G0) |
| `plumb split <task>` | stage a bundled spec as N draft specs (clerical; you approve each) |
| `plumb plan <task>` | G0 → planner agent writes PLAN.md → G1 |
| `plumb implement <task>` | implementer agent edits the task worktree → G2 |
| `plumb review <task>` | fresh-context reviewer writes review.md → G2.5 |
| `plumb approve <task>` | G3 — you read the diff (interactive, never automated) |
| `plumb merge <task>` | commit + decision record + writeback (requires G3 approval) |

`plumb fix <task>` is a second, smaller named pipeline for a change you wrote
by hand: `G2 → G3 → merge` only — no spec, plan, critique, or review phase, and
no agent cost. Its size bound is `diff_budget_lines`, the same one G2 applies to
every task; it sets no separate cap of its own. This is the path for the bug
fixes and small updates you would otherwise commit straight to your branch —
they still run the repo's checks, still get read, and still leave a decision
record. The first run scaffolds `SPEC.md` and stops: write the Problem and
Proposal — three sentences is enough — then re-run. That text is what the
decision record quotes, and this pipeline has no reviewer, so it is the only
account of why the change exists. Not a skip flag: it's a declared gate set chosen
in advance (PLUMBLINE-PLAN.md P13), and G2/G3 hold in it exactly as they do
in the full pipeline. `plumb status` marks the gates it doesn't include as
`exempt`, never as a fabricated pass.

### Authoring a fix

```sh
# 1. make the change first — edit files, leave them uncommitted
vim src/thing.ts

# 2. scaffolds .tasks/quick-fix/SPEC.md, then stops
plumb fix quick-fix

# 3. write ## Problem and ## Proposal in that file
vim .tasks/quick-fix/SPEC.md

# 4. same command again: G2 → G3 → commit + decision record
plumb fix quick-fix
```

The order matters. `fix` gates what is uncommitted in your checkout, so a clean
tree gives you "nothing uncommitted to gate" — the change comes first, the task
second. Everything else uncommitted rides into the same commit and the same
record, so land or stash unrelated work before you start: one task, one intent.

Four things that catch people:

- **Don't run `plumb spec` or `plumb gate g0` on a fix task.** Both mark it as a
  full-pipeline task, and `fix` then refuses the name rather than silently
  downgrading a task that may already have been planned and critiqued. Starting
  over means `rm -rf .tasks/<name>` first.
- **Don't touch `Status:`.** G0 is not in this pipeline's gate set, so a fix
  spec is never approved or draft — it is `n/a`, and the scaffold says so.
- **Placeholders are refused.** The scaffolded Problem and Proposal must be
  replaced with real text. There is no reviewer in this pipeline, so that text
  is the only surviving account of why the change was made.
- **G2 goes quiet while your tests run.** It prints the command and nothing
  else until the command finishes — on a slow suite that reads as a hang. It
  isn't one.

At G3 you are asked to approve *and* to say why in one line. The reason is
recorded and quoted in the decision record; its length is one of the signals
`plumb stats` watches for habituation (PLUMBLINE-PLAN.md P11).

Around the pipeline:

| Command | What it does |
|---|---|
| `plumb status <task>` | show gate progress |
| `plumb gate <g> <task>` | run one gate manually (`g0`, `g1`, `g2`, `g2.5`, `g3`) |
| `plumb diff <task>` | show the task's changes from its own tree (no branch checkout) |
| `plumb adopt <task>` | move work done in main into the task's worktree — explore in main, deliver isolated |
| `plumb run <task>` | plan → implement → review → approve → merge, one command (stops at any gate failure or G3) |
| `plumb calibrate` | reviewer verdicts vs your G3 decisions (TPR/TNR confusion matrix) |
| `plumb stats` | cost, duration, gate failure rates across tasks |
| `plumb doctor` | preflight: git, toolchain, adapter, dependencies |
| `plumb loc` | current repo's product/test/doc line counts vs the budget |
| `plumb version` | version + commit |

Re-running a phase invalidates its gate and everything downstream.

## Adapters

`PLUMB_ADAPTER` selects the agent CLI (default `claude`; also `kiro`).
Roles keep their permissions on every runtime: the Kiro adapter generates
custom agents in `~/.kiro/agents/` whose `tools`/`toolsSettings` enforce
read-only planner/reviewer and a no-commit implementer.

```sh
PLUMB_ADAPTER=kiro plumb implement add-retry
```

Cross-CLI review is one config line — `reviewer_model = "adapter/model"`
(e.g. `"claude/claude-opus-4-8"` while implementing with Kiro) routes G2.5's
reviewer through a different CLI and model than the implementer.

## Reviewer calibration

An LLM judge is trusted only once validated against human labels. Every G2.5
verdict and every G3 decision is logged to the task's `events.jsonl`, and

```sh
plumb calibrate
```

pairs them chronologically and prints the confusion matrix with TPR (≥ 0.80)
and TNR (≥ 0.70) targets. If the reviewer isn't clearing those after ~20
labeled pairs, fix `roles/reviewer.md` or change `reviewer_model` — don't
trust the gate.

`plumb stats` aggregates every task's `events.jsonl`: agent cost and time,
and gate failure rates by gate — the tool's own UX health metric.

When `plumb critique` flags a bundled spec, `plumb split <task>` stages
the partition as **draft** specs (your words reorganized, never authored;
`Status: draft` forced mechanically) — you edit and approve each before
anything proceeds.

Every critique round is archived to `report/critiques/NN-spec-review.md` and
its `ASSESSMENT:` recorded in `events.jsonl`, so a spec's approval argument
survives the next round; `plumb status` shows the count and the latest verdict.

### Critique proportionality

A spec is attacked as hard as the repo asks for. `critique_stakes` in
`.plumb.toml` (`low|normal|high`, default `normal`) sets it, because stakes
belong to the repo — a personal site is low throughout, a payments service
isn't. At `low`, the critic reports only what the gates cannot catch: G2 runs
the repo's checks and you read the diff at G3, so ambiguity whose wrong guess
is *visible* isn't worth a round-trip, and the advisory sections are dropped
entirely. A `Stakes: high` line in a SPEC.md overrides the repo default for
that one spec.

## Layout

```
bin/plumb          CLI dispatcher + pipeline sequencing
lib/common.sh      config, plan parsing helpers
gates/             one executable per gate, exit 0/1 (2 = refused)
adapters/          run(role, task_dir, workdir); claude.sh for now
roles/             planner / implementer / reviewer — prompt + permissions, nothing more
templates/         SPEC.md, AGENTS.md, PRINCIPLES.md, .plumb.toml
```

Per-repo config is [templates/plumb.toml](templates/plumb.toml) — 5 fixed
keys, plus a `[baseline]` table `plumb init` writes and maintains, never
hand-edited. No other configuration exists (PLUMBLINE-PLAN.md §4.0a tracks
this as a surface budget, alongside the subcommand count, now the more
binding constraint than raw line count). `plumb loc` checks the ~2,300-line
budget (raised twice, in the open, each time with the reason recorded —
PLUMBLINE-PLAN.md §4.0).

## Development

Plumb holds itself to its own bar: `make lint` (shellcheck) and
`make test` (a black-box regression suite in `tests/`, stub adapters, no
network — `plumb loc` in this repo shows the current test-line count) — the
exact commands G2 discovers in this repo. CI runs both on Ubuntu and macOS
(bash 3.2, the compatibility floor). Run `plumb doctor` to preflight a
machine. The suite treats the CLI as a black box on purpose: it is the
conformance spec for any future port (PLUMBLINE-PLAN.md §6 — the language
stays shell until a written trigger fires).

## Build order status

Tracked in one place, not two: [PLUMBLINE-PLAN.md §4](PLUMBLINE-PLAN.md) is
the authoritative phased build order (principles, acceptance criteria,
measured exit gates), so it doesn't drift against a second copy here. As of
2026-08-08: Phase 1 (sandboxed implementer, `plumb fix`, `plumb run`, the
baseline ratchet, the doc-line counting fix) has shipped; its own exit gate —
10 tasks merged through plumb across two real repos — has not (0 of 10).
Everything past Phase 1 waits on that number, not on more building.
