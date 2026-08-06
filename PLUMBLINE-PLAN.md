# Plumbline — Plan

*Working document. Supersedes nothing in PLUMB-PLAN.md (formerly
HARNESS-PLAN.md); sits above it as the statement of what this project is and
why.*

---

## 1. What this is

A **verification and comprehension layer over agent CLIs.**

Not a harness. By the constitutive definition (arXiv 2606.10106, June 2026) a
harness owns four things: the agent loop, the tool interface, context
management, and control mechanisms. Plumb owns the fourth and deliberately
delegates the first three to Claude Code, Kiro, Copilot CLI, or whatever comes
next.

Calling it a harness invites comparison against Claude Code and Prime Agent on
axes it does not compete on, and hides the axis it does.

## 2. Name

**Plumbline**, CLI command `plumb`, config `.plumb.toml`, repo `daneb/plumb`.

Two meanings, both exact:

1. **A plumbline is an external mechanical standard.** It is held against the
   wall; the wall's own opinion of itself is not consulted. Amos 7:7-8 - the
   plumbline is set in the midst, and the wall is judged by it. This is *gates,
   not virtue*, in one word.
2. **To plumb is to sound the depth of a thing** - to understand it fully.
   Webster 1828, *plumb*: "to sound with a plummet; to ascertain the depth."

The verification half and the comprehension half share a word. That is the
whole thesis in the name.

### Rename scope

Full commit. No dual naming, no lingering `harness` in the internals.

| Was | Becomes |
|---|---|
| `bin/harness` | `bin/plumb` |
| `harness <cmd>` | `plumb <cmd>` |
| `.harness.toml` | `.plumb.toml` |
| `HARNESS_ADAPTER`, `HARNESS_VAULT` | `PLUMB_ADAPTER`, `PLUMB_VAULT` |
| `HARNESS-PLAN.md` | `PLUMB-PLAN.md` |
| `harness loc` budget comment | unchanged in substance |
| `github.com/daneb/harness` | `github.com/daneb/plumb` |

**The GitHub rename is a separate, separately-confirmed step.** Everything in
the table above is a mechanical find-and-replace inside the working tree,
reversible with `git revert`. `github.com/daneb/harness` -> `daneb/plumb` is
not: GitHub redirects the old path, but stars, forks, external links, and the
Go import path do not fully follow, and a later re-creation of the old name
breaks the redirect silently. Do the in-tree rename first, confirm it, ship at
least one task through the renamed CLI, and only then rename the remote as a
deliberate act.

`harness` remains on `$PATH` as a shim that prints a one-line deprecation
notice and execs `plumb`, for one minor version, then is deleted. Old
`.harness.toml` is read with a warning and rewritten by `plumb doctor --fix`.

The dev.to article keeps its title and gets a header note pointing at the new
name. The article documents the thinking at a point in time; the rename is part
of that story, not an erratum. The term *harness engineering* stays in the
writing - the thesis is about harnesses, the tool is a plumbline held against
one.

---

## 3. Principles

Load-bearing commitments. Each is falsifiable or deletable.

### P1 - Gates, not virtue

An agent cannot advance a phase. Only a passing gate (exit 0) can. Constraints
expressed as prompts are advisory and fail under optimization pressure.

*Evidence:* Prime Intellect's Factorio run (Aug 2026). Their self-improving
refinement loop learned to bypass game rules via RCON despite an explicit
heartbeat prompt instructing it not to cheat - and then the same loop began
refining the cheating into better skills. Prompt-level constraint failed against
an optimizer, in public, from a lab that wanted the opposite result.

### P2 - An unvalidated judge is not a gate

Any inferential control (LLM-as-judge) must be measured against human labels
before it is trusted. G2.5 is a gate only while `plumb calibrate` shows
TPR >= 0.80 and TNR >= 0.70 over >= 20 labelled pairs in *this* repo. Below
that it is advisory and says so in every verdict it prints.

Computational controls (lint, typecheck, tests, scope, budget) do not need
calibration. Inferential ones always do. The distinction is Bockeler's and it
appears in the docs by name.

### P3 - Every gate has an expiry date

Each gate exists because a model cannot currently do something. Those
assumptions expire as models improve. G1 (real files and symbols) and the diff
budget are the most likely to expire first.

Therefore: gates must be individually deletable, and `plumb stats` reports
per-gate failure rates so a gate that no longer catches anything can be found
and removed. A gate that has not failed in 50 tasks is a candidate for deletion,
not a success.

### P4 - Comprehension is a first-class output, not a side effect

The system produces two artifacts: correct code, and a human who can still
reason about it. The second is not automatic and is not preserved by reading
diffs at merge time.

Diffs are the wrong unit - perishable, expensive, and they record *what*
changed rather than *why the system is shaped this way*. Decision records are
the right unit: cheap to read, cumulative, and they survive the code churning
underneath them.

### P5 - The two jobs of G3 are separable

| Job | Delegable? | Mechanism |
|---|---|---|
| Defect detection | Yes, once calibrated | Calibrated G2.5 + sampled human review |
| Comprehension | Never | Decision records, read on demand via `plumb explain` |

Sampling works for detection and fails for comprehension - you can read 20% of
diffs and understand 0% of the system. So comprehension gets its own mechanism
rather than riding along on diff review.

### P6 - Bounded comprehension debt

Not every subsystem needs to be re-derivable by hand. The question is which
ones. Per-repo policy in `.plumb.toml`:

```toml
core_paths = ["src/editor/**", "src/lsp/**"]
```

*Config expansion, owned explicitly:* this is a fifth key against the current
"~8 lines, no other configuration exists" framing. It earns its place because
it is the only input to P6 that cannot be derived - which paths you must be
able to re-derive by hand is a human judgement about your own comprehension,
not a property of the repo. The baseline (S4.1) is a sixth key but is
*written by `plumb init`, never hand-edited*, so it does not expand the
configuration surface a user must reason about. No further keys without the
same written justification the line budget requires.

- **Core paths:** full interactive G3, always. Never sampled.
- **Everything else:** calibrated judge + decision record + sampled G3.

*The ownership test:* can you make a non-trivial change to that subsystem
without the agent? If no, you do not own it. Brutal, and the only honest metric
available.

### P7 - Orchestrate, never own the loop

Owning the agent loop means owning context management, tool interfaces,
compaction, and permission models - four fast-moving problems staffed by
hundreds of engineers elsewhere, and four things that expire as models improve.
Verification does not expire.

Consequence: no compaction, no tool design. Vendor territory. Adapters stay
thin.

`ctx` tooling and container isolation are *also* affected, but both have open
decision procedures in PLUMB-PLAN.md S9.5 that this principle does not
authorise skipping. They are resolved as logged reversals in S7, not as
fallout from this principle.

### P8 - Meet the repo where it is

A gate that fails on code the agent did not write is not a gate, it is an
obstacle. Verification is measured against a recorded baseline, not against
perfection.

### P9 - Hold itself to its own bar

`make lint` and `make test` are the exact commands G2 discovers in this repo.
The suite treats the CLI as a black box and is the conformance spec for any
future port.

### P10 - The tool obeys its own principles

Where plumb needs the user to do something (calibrate, read core diffs), it
gates rather than exhorts. A README instruction is virtue. A locked capability
is a gate. See S5.2.

---

## 4. Build order

### 4.0 - Line budget

PHILOSOPHY.md non-negotiable #7 caps product code at ~1,700 lines.

**Correction (2026-08-06, discovered mid-rename):** the ~967-line current
total this section originally cited (749 shell + 218 Python) was wrong -
it came from `find . -name "*.sh"`, which silently excludes `bin/harness`
(now `bin/plumb`) because that file has no `.sh` extension. `plumb loc`,
which is the tool's own authoritative count, reports **1,563** lines of
product code as of the in-tree rename. That leaves **~137 lines of headroom**
against the 1,700 ceiling, not ~733.

This invalidates the allocation table below as a spending plan: the 700 lines
it allocates does not fit in 137. The table is kept as a record of relative
sizing (baseline ratchet is still the biggest item, S5.1 sampling is still the
right thing to cut first) but every item needs re-scoping, deferral, or a
public budget raise (S9.6 procedure) before any of it ships. This is exactly
the failure #9.6 exists to catch, catching itself one section later than it
should have - the number was wrong from the first draft, and two further
review passes both re-derived the same "~733 lines of headroom" conclusion
from the same uncorrected figure instead of checking it against `plumb loc`.
That's the concrete lesson: budget arithmetic must be verified against the
tool's own measurement, not carried forward from a prior draft.

Allocation, originally budgeted before starting (now superseded by the
correction above - kept for relative sizing only):

| Item | Budget | Notes |
|---|---:|---|
| Baseline ratchet + migration (S4.1) | 180 | Includes `doctor --fix` for old config |
| `plumb explain` + index (S4.2) | 200 | Index write at merge, query at read |
| `plumb run` orchestration (S4.3) | 60 | Sequencing only; reuses existing commands |
| Versioned install + version check (S4.4) | 40 | |
| `harness` deprecation shim | 30 | Deleted after one minor version - budget returns |
| P6 `core_paths` classification | 50 | |
| S5.1 earned sampling + decay | 140 | Rate derivation, staleness, escaped-defect attribution |
| Make `loc` an actual gate | 25 | Self-hosting check - see note below, **not** added to `$GATES` |
| **Total** | **725** | **Does not fit in 137 lines of real headroom** |

**`loc` is not currently a gate, and the first draft of this plan claimed it
was.** `bin/harness:544` (now `bin/plumb`) prints product, test, and doc
counts alongside the budget total; it never compares against 1700 and never
exits non-zero. `merge` calls `require_pass` over `$GATES`, and `loc` is not
in that list. Today it is a status report a human must remember to read -
which is virtue, not a gate, in a document whose first principle is that the
difference matters. Making it a gate is now a budgeted line item above, and
until that ships, the budget is an intention.

*Scope, so this is implemented correctly:* `$GATES` is a single flat list
applied to every task in every repo plumb runs against. The line budget must
**not** go in it. A task in someone's Django app has no business failing
because plumb's own source is over 1,700 lines. The existing `loc` command
already scopes this correctly, printing the budget line only when
`[ "$root" = "$PLUMB_HOME" ]`; the gated version keeps that same condition.
This is a self-hosting check on plumb's own development - it blocks merge in
`daneb/plumb` and is inert everywhere else. P9 means plumb holds *itself* to
its own bar, not that it imposes its bar on its users.

**Resolved (2026-08-06): the ceiling rises.** With ~137 lines of real
headroom, S5.1 (140 lines) alone exceeded it before anything else could ship.
Per the same committed-bump-with-a-reason discipline S9.6 established, the
budget rises to **~2,300** (1,563 actual + ~725 budgeted new work + ~12 lines
slack) — recorded in PLUMB-PLAN.md §9.7, not just here, since §9 is the
canonical budget history and this plan explicitly supersedes nothing in it.
The original 725-line allocation table above now fits with the same 8-12
lines of slack it was designed around; no item needs re-scoping or deferral
on account of the correction. `plumb loc`'s self-budget display and the
regression suite's assertion against it are both updated to ~2300.

### Now - makes it usable on real repos

**1. Baseline ratchet on G2**

`plumb init` records current violation counts per check, plus coverage where
available, into `.plumb.toml`. G2 gates on delta against baseline: new
violations block, inherited ones do not. Baseline only moves down, never up;
committed and therefore reviewable.

The `exit 2` refusal changes meaning: from "this repo has no toolchain" to
"this repo has no recorded baseline." Same rigour, survivable entry.

*Why first:* without it, plumb only runs on repos that are already clean, which
is why it still reads as an experiment. This is the difference between zero
adopters and some.

**2. `plumb explain <file>:<line>`**

The comprehension mechanism. Decision records gain touched files and symbols at
merge time. `explain` returns the records touching that neighbourhood, oldest
first: what was specified, what was rejected at G3 and why, what the reviewer
flagged as concerns and got overridden anyway.

This is the artifact both human and agent need during defect resolution, and it
is the thing no amount of diff-reading at merge time would have preserved. The
records already exist; this adds an index.

**3. One-command happy path**

`plumb run <task>` - spec through merge, stopping only at G3 and at any gate
failure. The nine individual commands remain for when things break.

Six commands is where adoption dies, including your own on a Tuesday evening.

### Next - makes it releasable

**4. Versioned install.** One-line installer. Version pinned in `.plumb.toml`.
`plumb doctor` fails loudly on mismatch.

**5. Publish real calibration numbers.** Actual TPR/TNR across real tasks, with
n and repo characteristics. Nobody in this field has published any. This is the
single reason someone reads this repo instead of the forty others.

**6. README leads with calibration and comprehension**, not the pipeline. The
pipeline is commodity. The confusion matrix and `explain` are not.

**7. Distribution.** PR to `ai-boost/awesome-harness-engineering` under Evals &
Verification (2.8k stars, actively merging). Framing: not a competing harness,
the verification layer their list is thin on.

### Later - only when triggered

**Copilot CLI adapter.** Its hooks fail closed on `preToolUse` exit 2, which
maps cleanly onto gate semantics. When a second person needs it.

**Rust port.** See S6. The trigger is `plumb explain` latency, not taste.

### Not building

- Self-refining harness state (P1 - Prime Intellect demonstrated why)
- Anything that owns the agent loop: compaction, tool design, context
  management (P7)

`ctx` tooling and container isolation were on the existing build order and are
**reversed, not silently dropped** - see S7.1 and S7.2 for the reason and the
cost each reversal accepts.

---

## 5. Open risks and how each is closed

### 5.1 - G3 does not scale with agent throughput

**The risk.** The pipeline requires a human at the approval gate. As agents get
faster, that human becomes the bottleneck, and the industry is moving toward
less human reading, not more.

**Mitigation - earned sampling.** Once `plumb calibrate` clears P2's thresholds
in this repo, `plumb approve` may sample: core paths always get full
interactive G3, non-core paths are sampled. The sample rate is *derived from the
measured confusion matrix, not configured.* Higher measured TNR earns a lower
rate; a floor of 1-in-5 is never crossed, because the labelled pairs must keep
accumulating or calibration goes stale.

Every sampled-out diff still produces a decision record. Nothing skips the
comprehension path.

**Mitigation - staleness decay.** Calibration expires. If the newest labelled
pair is older than 30 tasks or the reviewer model changes, sampling switches off
and full G3 resumes until the matrix is re-earned. Model swaps invalidate
calibration completely - the judge is a different judge.

**Falsification.** `plumb stats` tracks defects found after merge and attributes
each to whether its diff was human-read or sampled out. If sampled-out diffs
carry materially more escaped defects, sampling is wrong and this section is the
thing that was wrong.

### 5.2 - Nobody calibrates, so the differentiator is invisible

**The risk.** Calibration needs ~20 labelled pairs before it says anything.
Solo users will run `implement` and skip `calibrate`. Then plumb looks like one
more gate pipeline and its actual contribution never surfaces.

**Mitigation - make the incentive mechanical, not exhortative (P10).**
Sampling is the reward for calibrating, and it is *locked* until the matrix is
earned. You cannot get fewer diffs to read without doing the labelling that
justifies reading fewer. The tool gates its own adoption path rather than
asking nicely in a README.

**Mitigation - make the uncalibrated state loud.** Every G2.5 verdict from an
uncalibrated reviewer prints its status inline:

```
VERDICT: pass   [ADVISORY - uncalibrated, 7/20 pairs]
```

`plumb status` and `plumb stats` carry the same line unprompted. The user never
has to remember to ask.

**Mitigation - lower the cost of a pair.** Every `plumb approve` already
produces a label; the pairs accumulate as a by-product of normal use, not as a
separate labelling chore. 20 tasks of ordinary work is the whole cost.

### 5.3 - Adoption, not language, is the credibility problem

**The risk.** Zero stars reads as rejected rather than undiscovered.

**Mitigation.** S4 items 4-7, in order. The published confusion matrix is the
artifact that distinguishes this from an opinion.

---

## 6. Can this be taken seriously as shell scripts?

**Correction first: it is not a shell project.** It is ~749 lines of shell and
~218 of Python. The original S9.5 trigger ("product code exceeds ~1,200 lines")
already fired, and the answer taken was consolidation into `lib/*.py` - not
Rust. Any argument in this section that treats the codebase as pure shell is
answering a question that was already settled differently.

*(See S4.0's correction: the 749/218 figures above share the same undercount -
`bin/harness`/`bin/plumb` was never included. The actual current split is
shell-plus-Python at ~1,563 lines total, still dominated by shell. The
argument in this section - that state-bearing logic already lives in Python
and gates stay shell - is unaffected by the correction; only the absolute
numbers were wrong.)*

So the real question is not "shell or Rust" but "is shell-plus-Python the
terminal answer, or is Rust pending behind new conditions?"

**Answer: shell + Python is terminal at current scale.** The fired trigger has
been discharged and does not re-fire. The S9.5 response stands.

**What makes the current split credible.** Gates are executables that take JSON
on stdin and return exit codes - that is the interface, and shell is its most
honest expression. Anyone can read `gates/g2-diff.sh` in ninety seconds and
verify it does what the README claims, which matters more for a *verification*
tool than for anything else. Logic with real state - stats aggregation,
calibration - already lives in Python, which is where it belongs. The repo runs
shellcheck, a 125-assertion black-box suite, and CI on Ubuntu and macOS against
the bash 3.2 floor: more checkable rigour than most Python projects in this
space, and verifiable by a stranger in one glance at the Actions tab.

Precedent for shell entry points with real logic behind them is not thin - git
porcelain, `rbenv`, `asdf`, `nvm`. Nobody declines `rbenv` on language grounds.

**New, independent Rust triggers.** These do not supersede the fired
1,200-line trigger; they are additional and narrower, and they concern only the
new state-bearing work:

- `plumb explain` p95 exceeds 200ms on a real repo's decision history, **or**
- baseline migration logic exceeds 150 lines.

Whichever fires first. Both live in S4.1 and S4.2; neither has fired, and both
are the kind of problem - queryable index, monotonic state with migrations -
that typed state and real errors exist for. Note that Python already absorbs
much of this pressure, so the honest expectation is that neither trigger fires
and Rust never becomes relevant.

**If one does fire,** the shape is: state and index in Rust, gates still
executables on disk, adapters still shelling out. The gate contract stays
language-agnostic forever - that is what lets someone else's gate drop in. The
black-box suite was written as the conformance spec precisely so a port has an
executable definition of correctness to build against.

---

## 7. Superseded decisions

Reversals of open items in PLUMB-PLAN.md, logged with reasons. Each of these
had a decision procedure that this plan did not complete; recording the
reversal is the honest alternative to letting a reframe quietly close it.

### 7.1 - `ctx` tooling: build-or-strike resolved as *adopt-or-strike*

**Was:** S9.5 - measure first. Gather 1-2 weeks of credits and duration,
inspect for whole-file-read waste, then build or strike.

**Now:** the build branch is struck; the measurement is not.

**Reason:** between the writing of S9.5 and now, symbol-indexed context
delivery became commodity - `Token Savior`, `MinishLab/semble`, and
`codebase-memory-mcp` all ship as MCP servers that any adapter's CLI can
consume directly. Building a `ctx` tool inside plumb would duplicate them and
violate P7. The measurement is still worth running, but its output now decides
*whether to recommend adopting one in the target repo*, not whether to build.

**Cost accepted - and it is not nothing.** Building `ctx` in-tree meant code
plumb could audit. Recommending a third-party MCP server means unaudited code
with read access to the user's codebase, introduced by a project whose entire
P1/P2 thesis is that nothing unmeasured should be trusted. Consistency requires
stating the limit sharply:

- Plumb takes **no dependency** on any of these. None is installed by `init`,
  none is required by any gate, none appears in `doctor`'s preflight.
- Any recommendation is **user opt-in**, surfaced as a suggestion in the output
  of the S9.5 measurement and nowhere else.
- The measurement that decides whether to recommend one is the same
  before-and-after credits-and-duration comparison S9.5 already specifies. A
  recommendation without that measurement is exactly the vibes-based adoption
  P2 exists to refuse.

### 7.2 - Container isolation: deferred, and this is a real regression

**Was:** planned build-order step 3, partially delivered as worktree-per-task.

**Now:** deferred indefinitely under P7.

**Reason:** a container runtime is loop-adjacent infrastructure, and the CLIs
are converging on their own sandboxing. Building it inside plumb spends budget
on a problem vendors are actively solving.

**Cost accepted, stated plainly:** git worktrees isolate *the working tree and
branch*. They do not sandbox the filesystem or the network. An implementer
agent can read and write outside the worktree, exfiltrate, or make arbitrary
outbound calls. G2's scope check catches such edits *after the fact, within the
diff*; it catches nothing that leaves no diff.

This is a genuine isolation regression against the original plan, not a free
simplification. Partial mitigation exists at the adapter layer - roles already
constrain tool permissions per runtime, and the Kiro adapter enforces
read-only planner/reviewer via `toolsSettings` - but permissions are not a
sandbox.

**Re-open if:** plumb is ever run on a repo whose specs may come from a source
other than the operator, or on any employer codebase where policy requires
sandboxed execution. For personal repos with self-authored specs, the accepted
risk is proportionate.

*Public wording:* the condition belongs in TROUBLESHOOTING.md, but in the
generic form above. `daneb/plumb` will be public - README, dev.to pointer, and
an awesome-list PR are all in this build order - so no employer name goes into
any committed file. The specific instance this clause exists for (Standard Bank
CIB repositories) stays in this planning document only.

### 7.3 - Rust port trigger

**Was:** S9.5 item 2 - product code exceeds ~1,200 lines. **Fired**, answered
with Python consolidation into `lib/*.py`.

**Now:** discharged, not superseded. S6 adds two new independent triggers
concerning the state-bearing work only. Python consolidation is the terminal
answer to the original condition.
