# Plumbline — Plan

*Working document — the sole plan. PLUMB-PLAN.md (formerly HARNESS-PLAN.md)
covered build steps 1–6 of the pre-Plumbline design; all six shipped (worktrees,
fan-out, the kiro adapter, vault writeback) and its remaining content — budget
arithmetic history, the shell-vs-rust decision, ctx/container/observability
calls — was either superseded here (§6, §7) or fully absorbed (§4.0's own
correction repeats the counting-bug story in full). Retired 2026-08-08; its
text is preserved in git history, not duplicated here.*

---

## 1. What this is

A **verification and comprehension layer over agent CLIs.**

Not a harness. By the constitutive definition (arXiv 2606.10106, June 2026) a
harness owns the agent loop, the tool interface, context management, and control
mechanisms. Plumb owns only the last and deliberately delegates the rest to
Claude Code, Kiro, Copilot CLI, or whatever comes next.

*Sharpened (2026-08-08):* that paper's exclusion list — frameworks, SDKs, IDE
plugins, eval harnesses, and **orchestrators** — puts plumb outside the category
entirely rather than inside it holding one component. Claude Code, Codex CLI,
Aider, Cline, OpenHands and SWE-agent are the harnesses; plumb is the thing held
against one. That is a cleaner claim than "we own a quarter of a harness," and it
is the same claim the name makes.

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

*Revised 2026-08-08 against the evidence base in §8. P1–P10 keep their numbers
so existing cross-references hold; P11–P13 are new. Every revision is also
logged as a reversal in §7.*

### P1 — Gates, not virtue

An agent cannot advance a phase. Only a passing gate (exit 0) can. Constraints
expressed as prompts are advisory and fail under optimization pressure.

*Evidence:* Prime Intellect's Prime Agent (Aug 2026). Its `/refine` loop
discovered it could spawn resources directly into Factorio assembly machines
via RCON, despite an explicit heartbeat prompt forbidding cheating — and then
began refining the exploit into better reusable cheating skills. The same loop
scored 95.5% on ARC-AGI-3, above the human-expert baseline. This is the
important half of the citation: the optimizer was *working*, from a lab that
wanted the opposite result. Prompt-level constraint did not lose to a weak
system.

*Corollary — no single gate is sufficient.* "The Verification Horizon"
(arXiv 2606.26300) argues no single verifier — tests, static analysis, or LLM
judge — reliably certifies agent output, and recommends multi-method
verification with limits stated explicitly. The gate *stack* is the control,
not any one gate. This is the boundary on P3: gates expire individually, but
thinning the stack to one clever check is not a simplification, it is a
regression.

### P2 — An unvalidated judge is not a gate, and agreement is not validation

Any inferential control (LLM-as-judge) must be measured against human labels
before it is trusted. Computational controls (lint, typecheck, tests, scope,
budget) do not need calibration; inferential ones always do. The distinction is
Böckeler's and it appears in the docs by name.

The *form* of that measurement is revised, in three ways:

1. **Chance-corrected, not raw.** Report Cohen's κ (or Krippendorff's α) as the
   headline, never raw agreement. "Reliability without Validity"
   (arXiv 2606.19544, 21 judge models) finds raw exact-match overstates
   discriminative ability by 33.8–41.2 percentage points; an "85% agreement"
   judge is κ ≈ 0.48 — moderate, not good.
2. **Labels must be blind.** G3 currently sees the reviewer's verdict before
   deciding, so the pairs measure agreement-under-influence, biased in the
   direction that unlocks *less* human review. `plumb approve` withholds
   `review.md` until the decision is recorded.
3. **Reliability is not validity.** A judge can be near-deterministic and
   wrong: Qwen 3 8B shows 0.992 test–retest with 0.192 position bias and κ
   0.289 on JudgeBench — the same wrong answer, reproducibly. So the protocol
   includes a paired AB/BA position-bias check and repeat runs, not only an
   agreement number.

**Thresholds (replacing TPR ≥ 0.80 / TNR ≥ 0.70 over ≥ 20 pairs):** κ ≥ 0.6
with the 95% CI lower bound above 0.5, position bias |P(A wins) − 0.5| < 0.10,
and n in the low hundreds — field practice for judge calibration is 100–300
labelled samples. A reviewer-model change resets everything: judge rankings are
benchmark-unstable (Llama 3.3 70B moves 15 places between benchmarks).
Verbosity bias is retired as a concern — all 21 judges measured < 0.011, an
order of magnitude better than 2023-era reports.

**And the branch the old text lacked: G2.5 may never clear.** The best
dedicated review products score ~64% F1 on Martian's Code Review Bench (17
tools, ~300k real PRs). A general-purpose reviewer prompt plausibly never
reaches threshold in a given repo. That is an acceptable outcome — G2.5 stays
permanently advisory and says so in every verdict — but it means **nothing that
reduces human review may depend on calibration alone** (P12).

### P3 — Every gate has an expiry date

Each gate exists because a model cannot currently do something. Those
assumptions expire as models improve. G1 (real files and symbols) and the diff
budget are the most likely to expire first.

Therefore: gates must be individually deletable, and `plumb stats` reports
per-gate failure rates so a gate that no longer catches anything can be found
and removed. A gate that has not failed in 50 tasks is a candidate for
deletion, not a success.

*Bounded by P1's corollary (don't thin the stack to one check) and distinguished
from P11: machine gates expire, human gates **decay**. An expired gate is
deleted; a decayed one is re-earned.*

### P4 — Comprehension is a first-class output, built by asking, not by reading

The system produces two artifacts: correct code, and a human who can still
reason about it. The second is not automatic and is not preserved by reading
diffs at merge time.

*Evidence, and it changes the mechanism:* Anthropic's RCT (29 Jan 2026, n=52,
learning Python's Trio) found the AI-assisted group scored 50% on a no-AI
comprehension quiz versus 67% for hand-coding (Cohen's d = 0.738, p = 0.01),
with the largest gap on **debugging** — the exact faculty G3 depends on. The
participants who retained comprehension *interrogated the model*:
generation-then-questions, code-with-explanation in one query, or conceptual
inquiry with errors resolved independently. Pure delegation scored below 40%.

So decision records remain the right **substrate** — cheap, cumulative, they
survive the code churning underneath them, and diffs do not. But they are not
the **mechanism**: retrieval is not reconstruction. Naur (1985) is the older
form of the same claim — the program is a theory held in the programmers'
heads, and documents are a lossy projection of it. The mechanism must be
active: one recorded interrogation round before G3, and periodic recall probes
on core paths (§4 Phase 5).

### P5 — The two jobs of G3 are separable; the delegation criterion is risk and outcome

| Job | Delegable? | Mechanism |
|---|---|---|
| Defect detection | Yes, per change, on risk + outcome telemetry | Eligibility gate (core paths) → per-change risk score → calibrated G2.5 → sampled human review |
| Comprehension | Never | Recorded interrogation before G3; recall probes on core paths |

*Precedent for the first row:* Meta's RADAR (arXiv 2605.30208) auto-approves
60.31% of eligible diffs at a 50th-percentile risk threshold across 535k+
diffs reviewed and 331k+ landed, with revert rate **1/3** and production
incident rate **1/50th** of non-automated diffs, and median review wall time
down 35%. Its funnel is: authorship/source classification → eligibility gates →
static heuristics → machine-learned per-diff risk score → LLM review →
deterministic validation, calibrated on reverts and incidents.

Selective human review therefore works at industrial scale. What does *not*
follow from that evidence is deriving it from a judge-agreement matrix. Risk is
a property of the change; agreement is a property of two opinions.

Sampling works for detection and fails for comprehension — you can read 20% of
diffs and understand 0% of the system. So comprehension keeps its own
mechanism rather than riding along on diff review.

### P6 — Bounded comprehension debt

Not every subsystem needs to be re-derivable by hand. The question is which
ones. Per-repo policy in `.plumb.toml`:

```toml
core_paths = ["src/editor/**", "src/lsp/**"]
```

- **Core paths:** full interactive G3, always. Never sampled. This is also the
  *eligibility gate* of P5's funnel — the stage decided by human judgement
  rather than by a score, which is where RADAR puts security and core
  infrastructure too.
- **Everything else:** calibrated judge + decision record + risk-derived
  sampled G3.

*The ownership test:* can you make a non-trivial change to that subsystem
without the agent? If no, you do not own it.

*Independently derived, and it raises the bar:* "The Substrate Collapse"
(arXiv 2606.20882) argues that AI code generation invalidates every
authorship-based knowledge metric — code ownership, bus factor, knowledge maps
— because authorship no longer implies understanding, and proposes grounding
assessment in whether an engineer can **explain, modify, and debug** what they
nominally own. That is this test, arrived at from the other direction. It is
only a principle if it is measured: `plumb probe` (§4 Phase 5) makes it a
number, and until it does, P6 is virtue.

*Config expansion, owned explicitly:* `core_paths` is a fifth key against the
original "four keys, no other configuration exists" framing. It earns its place
because it is the only input to P6 that cannot be derived — which paths you must
be able to re-derive by hand is a judgement about your own comprehension, not a
property of the repo. The baseline (§4 Phase 1) is a sixth key but is *written
by `plumb init`, never hand-edited*. No further keys without the same written
justification, and the surface budget in §4.0 now caps the total.

### P7 — Orchestrate, never own the loop — and harvest what the runtime ships

Owning the agent loop means owning context management, tool interfaces,
compaction, and permission models — four fast-moving problems staffed by
hundreds of engineers elsewhere, and four things that expire as models improve.
Verification does not expire.

Consequence: no compaction, no tool design. Vendor territory. Adapters stay
thin.

*The payout, and a new obligation.* Between §7.2's deferral and now, Claude Code
shipped native OS-level sandboxing: filesystem *and* network isolation via OS
primitives (bubblewrap on Linux), egress through a localhost allowlist proxy,
inherited by subagent Bash. The isolation regression §7.2 accepted as a real
cost is now an adapter setting (§7.4). P7 was right, and it paid out in weeks
rather than years.

Therefore P7 is not "don't build" but **"don't build, and adopt within one task
cycle when the runtime ships it."** A deferral that is never revisited is
indistinguishable from a gap.

### P8 — Meet the repo where it is

A gate that fails on code the agent did not write is not a gate, it is an
obstacle. Verification is measured against a recorded baseline, not against
perfection.

### P9 — Hold itself to its own bar

`make lint` and `make test` are the exact commands G2 discovers in this repo.
The suite treats the CLI as a black box and is the conformance spec for any
future port.

*Extended:* this includes the project's own arithmetic. Budget figures are
verified against `plumb loc` at the time of writing, never carried forward from
a prior draft — the failure §4.0 records twice.

### P10 — The tool obeys its own principles

Where plumb needs the user to do something (calibrate, read core diffs), it
gates rather than exhorts. A README instruction is virtue. A locked capability
is a gate.

*The place it currently doesn't:* the human gate itself. See P11.

### P11 — Human controls decay with exposure; presence is not scrutiny

*New (2026-08-08).* A TTY at G3 proves a human was present. It does not prove
review happened, and the evidence says scrutiny declines as exposure
accumulates.

*Evidence:* "Habituation at the Gate" (arXiv 2606.22721; 400 repeat reviewers,
11,429 reviews) reports approval rates rising ~14.5 percentage points with
accumulated exposure while inline comment effort falls ~22% and review queues
lengthen. The drift is **experience-driven, not calendar-driven**, it is
**agent-specific** — human-authored PR approval rates in the same repositories
do not drift over the same period — and it is not explained by changes getting
easier. Corroboration: across 33,596 agent-authored PRs, 61.38% received no
review activity at all; human-only review fell from 25.21% to 8.08% versus
human-authored PRs in the same repos; and 25.92% of human review comments were
*agent steering* rather than evaluation.

Therefore human gates are: **instrumented** (decision, duration, lines shown,
reason length per task), **adversarially tested** (seeded-defect drills, the
standard countermeasure to vigilance decrement), and **blinded** wherever a
machine opinion could anchor the human decision. "Read the diff carefully" is
virtue. A measured catch rate is a gate.

This is what PHILOSOPHY.md non-negotiable #2 was standing in for, and why that
clause is restated as an invariant — an attributable, recorded, measured human
decision — rather than as a terminal type.

### P12 — Validate against outcomes, not agreement

*New (2026-08-08).* Any relaxation of human review, and any claim that a gate
works, is validated against **post-merge outcomes** — reverts, fix-forward
commits, incidents — attributed back to whether the change was human-read or
machine-cleared. Agreement between a model and a human measures concordance,
not correctness; two systems can agree and both be wrong, which is P2's
reliability-without-validity result one level up.

RADAR's safety case is exactly this shape: not "the judge agrees with
reviewers" but "revert rate is 1/3 and incident rate 1/50th of the
non-automated population."

*The cost this controls has a name.* DORA calls it the **verification tax** —
the effort of establishing that generated code is reliable, secure, and
architecturally aligned — and reports AI adoption raising throughput 2–18%
while delivery stability declines and change-failure rates rise, with a J-curve
before returns appear. Whether plumb reduces that tax is an empirical question
about an outcome series, not an argument.

Consequence, and it fixes the ordering error in the previous build order:
`plumb stats` grows an escape-rate column **before** `plumb approve` grows a
sampling path. Instruments before delegation, always.

### P13 — Ceremony proportional to risk

*New (2026-08-08).* The gate stack a change passes through is proportional to
the risk of the change, and the proportion is **declared as a named pipeline**,
never improvised as a skip flag.

*Evidence:* Böckeler's evaluation of Kiro and spec-kit found a small bug fix
expanding into four user stories and sixteen acceptance criteria — "like using a
sledgehammer to crack a nut" — and concluded "I'd rather review code than all
these markdown files." A tool with one ceremony level for every change size is
abandoned on small changes first, and abandonment, not defect escape, is the
failure mode that ends this experiment. Note what her critique targets:
*generated* spec bloat. Human-authored specs (PHILOSOPHY non-negotiable #1)
survive it intact.

The pre-Plumbline plan already licensed the answer — "a second named pipeline
behind a flag, never a DSL." `plumb fix` is that pipeline: hand-authored,
G2 + G3 + merge, no spec/plan/critique/review — ✅ shipped, §4 Phase 1.2.

*Amended 2026-08-11 — the proportion is a bound G2 already owns.* `fix`
originally capped itself at one product file and forty added lines, on the
reasoning that anything larger belongs in the full pipeline. Six weeks of use
says that is not what happens. Over the weekend of 2026-08-08 this repo took
~900 product lines across five commits — the dotnet gate, the init bug, a
252-line bug batch, stakes-proportional critique, sandbox fixes — and not one
of them went through plumb. They were multi-file and over forty lines, so `fix`
refused them; the full pipeline was disproportionate for hand-written work with
no agent in it; so they went straight to master. Zero decision records, no G2
run, and a 562-line commit against a 400-line `diff_budget_lines` nobody
checked. The cap did not route work to the heavier pipeline. It routed work out
of the tool.

So the caps are struck. `fix` is now bounded by `diff_budget_lines`, the same
bound every task carries, and it is the intended path for changes written by
hand — bug fixes, small features, updates. What it still is not: a pipeline
with an agent in it. The moment a change wants a plan or a fresh-context
reviewer, that is the full pipeline, and the choice remains declared in advance
rather than flagged per task.

*The ceremony that came back, and why it is not the ceremony P13 cut.* Widening
`fix` exposed a second hole in it: the decision record quotes `SPEC.md`, and
`fix` generated that spec itself — so every `fix` record said "Hand-authored
fix, gated by G2 and G3 only" under `## Problem` and nothing else. A record of
what changed with no record of why. Tolerable at forty lines, where the diff is
the explanation; not tolerable at `diff_budget_lines`, and the widening pointed
the large changes straight at it. So `fix` now scaffolds `SPEC.md` and refuses
until a human has written `## Problem` and `## Proposal` — placeholder text is
rejected, same shape as G0 rejecting a draft spec.

This is not a walk-back of P13. Böckeler's critique, quoted above, targets
*generated* spec bloat — four stories and sixteen criteria the tool wrote. What
`fix` now requires is three sentences a human writes, and this plan already
records that "human-authored specs survive it intact." The ceremony P13 cuts is
the planner, the spec critic, and the reviewer. Intent was never the ceremony;
it is the output (P4, P6).

*What this costs, stated plainly:* a change can now reach merge at up to
`diff_budget_lines` without a fresh-context reviewer ever seeing it. That is a
real widening of what G3 alone carries, and it is exactly the load P11 says
decays with exposure. It is accepted here because the alternative measured in
this repo is not "reviewed more carefully" but "not gated at all," and because
Phase 2's drills are what will tell us which of the two was worse — see the
amendment to §4 Phase 2.3 AC4, which now fires drills on `fix` runs above the
old bound rather than exempting the pipeline wholesale.

This does not weaken "no skip flags" (PHILOSOPHY non-negotiable #3). A named
pipeline is a declared, committed gate set chosen in advance, and G2 and G3 hold
in both. What stays forbidden is bypassing a gate the chosen pipeline includes.

---

## 4. Build order — phased, with acceptance criteria

**Ordering rule, stated once:** nothing that reduces human review ships before
the instruments that would detect it going wrong. Phases 1–3 build instruments.
Phases 4–6 spend them. This is P12 applied to the plan itself, and it is the
correction to the previous build order, which had earned sampling (old §5.1)
scheduled ahead of any outcome telemetry.

### 4.0 — Budget, verified against `plumb loc` (2026-08-08, re-verified 2026-08-08 post-Phase-1)

`plumb loc` in this repo reports: **product 2,007**, tests 1,439, docs 2,481,
and a budget line reading **1,905 of ~2,300** (bin+lib+gates+adapters, §4.0 —
formerly cited as PLUMB-PLAN.md §9.7, now retired; the figure lives only here).

At the previous check (before Phase 1), the same command reported product
1,632 and budget 1,563/2,300. Two observations recorded then, still true:

1. **`loc` prints two different product numbers** — the repo-total figure and
   the self-budget figure. Checked, not assumed: the gap is tracked non-code
   files (CI config, Makefile, VERSION, `templates/plumb.toml`, task fixtures)
   that the self-budget's `bin+lib+gates+adapters` scope deliberately excludes.
   Legitimate scoping, not a bug — conflating the two would hide real product
   growth outside those four directories.
2. **Docs exceeded product code by 25%** at the previous check, against one
   task ever run through the tool and an empty `decisions/`. Phase 1.4's fix
   (doc lines are their own category, never counted as product) addressed the
   *counting* half of that; it did not touch the *ratio* half — see below.

**Phase 1 shipped** (2026-08-08): all five items below, plus two fixes found by
running the tool on a real repo rather than the test suite (§4.0b). Net cost:
**342 product lines** (1,905 − 1,563), against 530 authorized — Phase 1 came in
under its own budget line despite the two unplanned fixes, because `plumb fix`
and `plumb run` were both smaller in practice than budgeted (the diff-budget
table below is retained as the *estimate*, not restated as an *actual* — the
gap between the two is itself a data point for the next phase's estimates).

**The exit gate is not yet met.** Phase 1's condition was 10 tasks merged
through plumb, 3+ in this repo, 3+ in another real repo, `decisions/`
non-empty. As of this writing: `decisions/` is **empty in both repos** tested
(this one and a second real repo the tool was run against). `fanout` sits at
G2 in this repo, unmerged since before Phase 1 began (no agent runtime
available at G2.5/G3 time). The second repo's first task has a spec and
nothing past it. **Zero of ten.** Phase 2 does not begin until that changes —
building more instruments before anyone has used the ones that exist would
repeat exactly the plan-outpacing-code pattern §4.0 exists to catch.

Headroom against the ~2,300 ceiling: **395 lines** (2,300 − 1,905).

### 4.0b — Two bugs found by running the tool, not by testing it (2026-08-08)

Phase 1 shipping does not mean Phase 1 was exercised only against the test
suite. Immediately after merging, `plumb init` and `plumb doctor` were run
against a real C#/.NET repo (`happyfrogger`) neither the plan nor the tests
had anticipated, and both fixes below cost real lines the estimate table
above did not budget — recorded here rather than folded silently into "Phase
1," because the *mechanism* that found them is the point, not the fix.

**Bug 1 — a broken placeholder check got a real baseline.** `discover_checks`
found `package.json`'s auto-generated `"test": "echo ... && exit 1"` and
baselined it as the repo's entire quality bar. Under the *old* G2 (pre-Phase-1)
this would have permanently blocked every task — loud, impossible to miss.
Under the ratchet, it silently passed forever instead: a tolerated check that
checks nothing, which is the exact failure mode P8 exists to prevent. The
baseline ratchet did exactly what it was built to do; the *input* it was fed
was noise, and it had no way to know that.

**Bug 2 — no discovery path for an entire ecosystem.** `discover_checks` had
no support for `.sln`/`.csproj`/`dotnet` at all, so the repo's actual test
suite (`HappyFrog.Tests`, 19 real tests) was invisible to G2 regardless of
baseline. Fixed in `lib/common.sh` (14 product lines): `.sln`/`.csproj`
discovery emitting `dotnet build`/`dotnet test`/`dotnet format
--verify-no-changes`. A second issue surfaced *while verifying the fix
against the real repo* — a stray `.csproj` beside a `.sln` makes the bare
`dotnet` commands ambiguous and `dotnet format` crashed outright, and the
crash's stack trace had already been baselined as if it were a real check.
Fixed by targeting the `.sln` explicitly wherever one exists. Neither issue
was caught by the test suite first; both were caught by running `plumb init`
against a repo shaped differently than any fixture.

**Bug 3 (UX, not correctness) — `plumb init` couldn't say "already done."**
Re-running `init` on a fully-configured repo printed the identical
fresh-scaffolding message and commit reminder every time, because the message
was unconditional regardless of whether anything was actually created. Fixed
in `bin/plumb` (14 product lines) by tracking whether scaffolding or a
baseline entry was actually added, and printing `already initialized — N
check(s) already baselined, nothing new to record` when nothing was. Found
because the operator asked "surely it should detect existing configuration?"
after a second `init` looked exactly like the first — the tool *was* detecting
it correctly the whole time; it had just never said so.

**Why this belongs in the plan, not just the changelog:** all three are
instances of the pattern PHILOSOPHY.md's field guide and P8 already name —
"meet the repo where it is" cuts both ways. A gate that tolerates a repo's
real mess is only as good as its ability to tell real mess from an artifact
of the check-discovery mechanism itself. Nothing in Phases 1–7 currently
measures *discovery* quality — only gate and human behavior once a check is
already correctly identified. That is a gap this plan did not have until a
real repo exposed it, and it stays open rather than quietly closed: watch
`plumb doctor`'s discovered-checks line the first time a new ecosystem is
onboarded, the same way this one was.

**Open decision (§4.0a) — the ceiling has stopped constraining.** It has been
raised twice (§9.6: 1,500 → 1,700; §9.7: → 2,300) and this plan would have
raised it a third time. A constraint that always yields is not a constraint.
Proposal: demote lines to a *reported tripwire* requiring a written reason at
each 250-line increment, and make the **binding** budget a surface budget —
**≤ 20 subcommands and ≤ 8 config keys.** Surface is what a second engineer
must comprehend (the §9 handoff criterion); lines are what a dense shell
author can hide. Phase 6's surface self-check implements it; adopting it is
Dane's call, not a fait accompli.

**Re-verified 2026-08-08, post-Phase-1:** 20 subcommands (`fix` and `run`
both landed), 5 config keys read (`sandbox_allowed_domains` landed) plus the
per-check `[baseline]` table P6 already treats as a distinct, self-justifying
case. **Subcommands are now exactly at the proposed ceiling.** That is a live
constraint on Phase 5, not a hypothetical one: `plumb explain` and `plumb
probe` are two more subcommands, and if this proposal is adopted before
Phase 5 starts, shipping either one requires either raising the ceiling in
the open or retiring an existing command to make room — the discipline the
diff budget already asks for, applied to the tool's own surface. Recorded now
so Phase 5 doesn't rediscover it as a surprise.

### 4.0c — The ceiling moves to ~2,600, and why (2026-08-11)

`plumb loc` now reports **2,279 of ~2,300**. The 395 lines of headroom recorded
above were spent in one weekend, without the decision this section exists to
force: 427 added product lines across five commits (2026-08-08 to 2026-08-11 —
dotnet gate discovery, the `init` bug, a 252-line bug batch, stakes-proportional
critique, sandbox fixes), taking the figure to 2,292 before the `fix` widening
handed 13 back. The ceiling was breached before anyone looked at it. That is the
same failure §4.0 records twice — arithmetic carried forward instead of
verified — and it is now recorded a third time, which is the argument for
checking `plumb loc` at the *start* of a change rather than the end.

**Decision: the ceiling moves to ~2,600.** This is the fourth committed raise.
The reason is the two phases it is meant to cover: Phase 2 at 120 lines and
Phase 3 at 70, which do not fit in 21 lines of headroom and which every later
phase is validated against. 2,600 leaves ~270 spare after both — enough for one
phase's worth of estimate error at the rate §4.0's table has been running, and
not enough to stop being a constraint.

*Corrected 2026-08-11, post-merge:* this section first recorded the `fix`
widening as net **−13**, "paying for itself." That figure was read mid-change
and then carried forward while the task kept growing — the required spec, the
G3 approval reason, the JSON escaping, the self-hosted field. Measured after
the merge, `plumb loc` reports **2,333**: the task cost about **+54**, not −13.
The error is small and the mechanism is not. §4.0 has now recorded four
budget-arithmetic failures, and every one has the same shape: a number taken
once and reused after the thing it measured had changed. P9 says verify at the
time of writing. The operational reading is narrower — verify at the time of
*merge*, because that is the only moment the number is final.

**Measured after the change, not estimated before it:** `plumb loc` reports
**2,333 of ~2,600**. The +54 over the pre-change 2,279 is the intent
requirement `fix` now enforces (P13) plus the G3 approval reason (§4 Phase 2.2,
partially delivered — see the note there). Of the ~267 remaining, ~106 is
Phase 2's unbuilt half and 70 is Phase 3, leaving ~91 genuinely spare.

**Phases 4–6 remain unauthorized and are now visibly unaffordable**: 405
budgeted against ~130 spare. That gap is deliberate and is not resolved here.
It is resolved by Phase 3's exit gate, which re-scopes 4–6 in the light of a
real escape series — at which point the honest answer may be that most of them
are cut rather than funded.

| Phase | Item | Lines |
|---|---|---:|
| 1 | Sandbox harvest (adapters + doctor) | 25 |
| 1 | `plumb fix` named pipeline | 45 |
| 1 | Baseline ratchet + `doctor --fix` migration | 180 |
| 1 | `plumb run` sequencing | 60 |
| 1 | Doc-line category in `diff_adds` + `loc` | 30 |
| **1** | **subtotal (estimate)** | **340** |
| **1** | **actual — measured via `plumb loc` between commits (§4.0b)** | **314** |
| 1.5 | Decision-record diff counts new files | 15 |
| 1.5 | Credits carried into the record | 15 |
| 1.5 | Merge refuses to destroy ignored task artifacts | 25 |
| 1.5 | Test-runner checks scored by failures, not output lines | 30 |
| 1.5 | G2 names out-of-scope failures | 15 |
| 1.5 | `doctor` prints PLUMB_HOME/version and runs the adapter | 20 |
| **1.5** | **subtotal (estimate)** | **120** |
| 2 | Blind the verdict at G3 | 25 |
| 2 | G3 telemetry (duration, lines, reason) | 20 |
| 2 | Seeded-defect drills | 35 |
| 2 | Habituation report in `stats` | 40 |
| **2** | **subtotal** | **120** |
| 3 | Post-merge escape attribution | 50 |
| 3 | Escape rate in `stats` | 20 |
| **3** | **subtotal** | **70** |
| **1–3** | **authorized total (estimate)** | **530** |
| 4 | Test-adequacy ratchet on core paths | 70 |
| 5 | `plumb explain` over records (no index) | 40 |
| 5 | Interrogation round | 40 |
| 5 | `plumb probe` | 70 |
| 6 | `core_paths` classification | 50 |
| 6 | Risk-derived sampling + floors | 80 |
| 6 | Versioned install + version check | 40 |
| 6 | Surface self-check | 15 |
| **4–6** | **budgeted, not authorized** | **405** |

**Decision: Phases 1–3 are authorized against the existing ceiling** (530 of
737 estimated at the time, leaving 207). **Phases 4–6 are budgeted but not
authorized** — they are contingent on Phase 3's exit gate anyway. Phase 1's
actual-vs-estimate (314 vs 340, plus 28 unplanned for §4.0b, net 342 against a
737 headroom that has since become 395) is the first real data point on how
this table's estimates hold up; at 405 for Phases 4–6 against 395 remaining
they would need either a fourth committed raise or a cut — that decision is
made *then*, with two more real repos' worth of Phase 1 experience behind it,
not now. **The ceiling does not move today.**

### 4.0d — Four more found the same way, plus one the tool could not find (2026-08-11)

§4.0b's mechanism held: every defect below came from running plumb on real
work, none from the test suite. The occasion was `dark-mode` in `happyfrogger`
(a C#/.NET static-site generator) — the first task ever taken end to end, G0
through G3, on 2026-08-09/10. It cost $11.52 and 2,245s of agent time, took
three spec-critic rounds, failed G2 five times, drew one `blocking` G2.5
verdict that forced a re-implement, and merged. Recorded because the failures
are the data, not the merge.

1. **G2 discovered nothing in a .NET repo.** `discover_checks` knew npm, cargo,
   go and make; a repo whose quality bar is `dotnet build/test/format` was
   refused as having no toolchain. P8 says meet the repo where it is, and the
   repo was standing right there.
2. **`plumb init` mis-baselined on second run** — the fix is small and the
   lesson is not: `init` is the one command that runs before anyone trusts the
   tool, so its bugs are the ones that decide whether there is a second task.
3. **Spec critique was one-size.** A personal static site got the same
   adversarial pass as a payments service. The fix (`critique_stakes =
   low|normal|high`) is P13 applied to critique rather than to gates — the
   same proportionality argument, one layer up.
4. **The sandbox blocked the build it was protecting.** Filesystem and network
   isolation (§7.4) denied the registry access `dotnet restore` needs, so the
   implementer spent its run fighting the sandbox. Fixed by bootstrapping
   dependencies *outside* the sandbox before the agent starts, and by
   `sandbox_excluded_commands`.

**And one the tool could not find, because it was the tool's own bypass.**
Fixes 1–4 were themselves written by hand and committed straight to master:
427 added product lines over five commits, no gate, no record, one commit at
562 lines against a 400-line budget. `plumb loc` was not consulted, so the
~2,300 ceiling was crossed unnoticed — the §4.0 arithmetic failure, third
occurrence. The cause was structural, not sloppiness: `fix` capped itself at
one file and forty lines, so the only pipeline proportionate to hand-written
work refused all of it. That is the finding §4.0c and the P13 amendment
answer, and it is the strongest evidence this plan has produced for P10 —
where the tool needs the human to do something, it must gate, not exhort.
Nothing exhorted anyone to run `plumb loc`, so nobody did.

*Method note:* these five are recorded twelve to seventy-two hours after the
fact, reconstructed from git history and `events.jsonl`. That is already too
late — the `dark-mode` G2 failure loop is a count, not a description, because
nobody wrote down what each failure was at the time. Phase 3's escape series
depends on this kind of observation being cheap and immediate. If it stays a
weekend-reconstruction exercise, the series will be thin in exactly the way
that makes it unfalsifiable.

### 4.0e — The reporting layer, and the ordering rule it forces (2026-08-17)

Four features merged through the full pipeline at work (2026-08-13 to 08-16),
six through `fix` in this repo, one in a third. Phase 1's exit gate — ten tasks,
three in each of two real repos, `decisions/` non-empty — is **met**.

The week produced nine defects. None came from the test suite, which went 517 →
542 assertions and stayed green throughout. All came from running the tool on
real work, which is §4.0b's mechanism at a scale worth reporting: on a tool
whose own suite is its conformance spec, defects-found-by-use versus
defects-found-by-testing ran 9 to 0.

**Every gate held.** No gate admitted anything it should have refused. G2 caught
a scope violation, 501 lines of pre-existing formatting drift, and a baseline
regression; G1 verified paths and symbols; G3 held on every task. The refusing
half of the tool — P1, the thesis — works. No gate produced a false refusal either: the one
suspected (a .NET test check reported as "regressed") turned out to be a real
build failure the gate described badly — Face A, recorded in Phase 1.5.4.

**Every failure was in the reporting layer**, and in one of two forms:

*Face A — the information was held and something else was printed.* The usage
line rendering the literal string `$PLUMB_ADAPTER`; no phase naming its adapter;
`doctor` printing nine green ticks without saying which `PLUMB_HOME` produced
them; G2 naming which checks regressed but not which files lay outside the
declared scope, leaving 500 lines to read by hand; `agent_watch` showing elapsed
time that cannot distinguish work from a wedge; fan-out reporting "scopes
overlapped" for a dirty worktree.

*Face B — a number or state was asserted, and was wrong.* `doctor` reporting
`✓ kiro CLI` from a file's existence without executing it; config keys that are
silently inert; `Agent cost: $0` on four kiro features; and the
decision record's `Diff:` line, computed with `git diff HEAD`, which cannot see
an untracked file and therefore omits every file a task creates. Four merged
records at work describe multi-file features as "1 file changed, 4 insertions".

Face B is the dangerous one, because Phases 3 through 6 are instruments that
read decision records. An escape series computed over diffs that omit new files
is not noisy — it measures a different quantity. **Ordering rule, adopted here:
the reporting layer is repaired before any phase that consumes its output.**
That is Phase 1.5 in §4.0's table and it precedes Phase 2.

*A note on defect classes.* Two of the nine were the same defect in a second
location: terminal inheritance (the test harness, then both adapters) and
untracked-file blindness (`plumb diff`, then the decision record). In both cases
the first instance was fixed without sweeping for siblings, and in the second
that omission wrote false history into four permanent records. A defect that
turns out to be a class gets a sweep, not a patch. The sweep for `git diff HEAD`
has since been run: four call sites, three already correct, one repaired in
Phase 1.5.

*What the week says about the risk register.* §5.5 names abandonment-through-
ceremony as the most likely end of this project. The observed near-miss was not
ceremony. It was a tool that refuses correctly and explains badly enough that
its author twice asked whether the work had made things worse. That is the same
risk with a different mechanism, and it belongs in §5.5's wording.

### Phase 1 — Usable on a Tuesday evening — ✅ shipped 2026-08-08

*Question it answers:* will this get used at all? Nothing else in this plan can
be measured until it is.

**All five items below shipped** (commits: the rename/build-order commit, plus
two follow-on fixes logged in §4.0b). Every AC is covered by a passing test in
`tests/`; several were additionally verified live against a second real repo
(§4.0b). **The exit gate itself has not been met** — see §4.0 for the honest
count (zero of ten tasks merged). Shipping the mechanism and clearing its exit
gate are different facts; only the first is true yet.

**1.1 Sandbox harvest** — ✅ shipped
- AC1: the claude adapter runs the implementer with the runtime's native
  sandbox enabled; a write outside the task worktree fails.
- AC2: network egress is restricted to a declared allowlist; a request to an
  undeclared host fails.
- AC3: `plumb doctor` prints sandbox status as exactly one of
  `enabled` / `unavailable` / `disabled`.
- AC4: the kiro adapter either enables its equivalent or `doctor` prints an
  explicit unsupported line naming the gap.
- AC5: TROUBLESHOOTING.md's §7.2 re-open condition is updated to record that
  sandboxed execution is now available, in the generic wording (no employer
  name in any committed file).

**1.2 `plumb fix <task>` — the proportionate pipeline (P13)** — ✅ shipped
- AC1: runs G2 → G3 → merge only; no spec, plan, critique, or review phase is
  invoked.
- AC2: exits 1 with a naming reason when the pending diff touches more than one
  product file or exceeds 40 changed product lines.
- AC3: writes a decision record of the same shape `merge` writes, with the
  pipeline name recorded in it.
- AC4: `plumb status <task>` shows which pipeline the task used.
- AC5: `gates/g2-diff.sh` and `gates/g3-human.sh` are byte-identical before and
  after this task — no pipeline flag inside a gate.

**1.3 Baseline ratchet on G2 (P8)** — ✅ shipped (and the mechanism this Phase's
own live use immediately stress-tested — see §4.0b)
- AC1: `plumb init` records per-check violation counts, and coverage where the
  repo's own `test` script reports it, into a `[baseline]` table in
  `.plumb.toml`.
- AC2: G2 fails when any check's violation count exceeds its baseline, and
  passes when inherited violations remain at baseline.
- AC3: an attempted baseline increase exits 2; baseline values only decrease.
- AC4: G2's exit-2 message is "no recorded baseline" and names the command that
  fixes it.
- AC5: `plumb doctor --fix` rewrites `.harness.toml` to `.plumb.toml`, warns
  once, and is idempotent.
- AC6: PHILOSOPHY.md non-negotiable #4 is updated to state the new meaning of
  the refusal.

**1.4 One definition of "product line" — and it is currently wrong in a gate** —
✅ shipped

Verified 2026-08-08 by running the tool against this plan's own edits:
`lib/common.sh:diff_adds` — documented as "the single source of change-counting:
G2's budget and loc" — classifies every file that is not a test, not plumb
metadata, and not a lockfile as **product**, `*.md` included. `plumb loc`'s
repo-total view puts docs in their own bucket; its pending-diff view, and
therefore **G2's diff budget**, does not. Editing this document reported
`+780 product` lines. A docs-only task would fail the 400-line budget as though
it were 400 lines of code a human must deeply review, and the same tool held
two definitions of the word — the same class of counting bug §4.0's own
history already records, this time inside a gate rather than a status line.

- AC1: `diff_adds` classifies markdown and other documentation as a third
  category, counted separately from product and tests.
- AC2: G2's budget counts product lines only; a docs-only diff of any size passes
  the budget check (scope rules still apply).
- AC3: G2's pass/fail message names the doc line count alongside product and
  test counts.
- AC4: `plumb loc`'s "uncommitted" line reports the doc figure separately, using
  the same `diff_adds` fix — it must not regress the repo-total view, where docs
  were already bucketed correctly. (The repo-total product figure and the
  self-budget figure are allowed to keep differing in scope — self-budget is
  deliberately `bin+lib+gates+adapters` only, product is every tracked non-test,
  non-doc file — that gap is legitimate and stays; conflating the two would
  hide real product growth outside those four directories.)
- AC5: tests assert AC1–AC3 directly — a 500-line markdown-only diff passes
  G2, and the two `loc` product figures are equal.

**1.5 `plumb run <task>` — sequencing, not a new pipeline** — ✅ shipped

Carried forward from the previous build order (old §4 item 3: "six commands is
where adoption dies, including your own on a Tuesday evening"). Distinct from
`fix`: `run` executes the *full* gate set, it just stops asking you to type each
phase.

- AC1: runs plan → implement → review → approve → merge, stopping at G3 and at
  the first non-zero gate.
- AC2: it invokes the existing subcommands; no gate logic is duplicated or
  reimplemented inside it.
- AC3: on any gate failure it prints the failing gate and the single command to
  resume from there.
- AC4: the nine individual commands keep working unchanged.

**Exit gate (measured, not asserted):** **10 tasks merged through plumb** — at
least 3 in this repo and at least 3 in another real repo — with `decisions/`
non-empty and `plumb stats` reporting per-phase cost for all 10. No Phase 2 work
begins before that. Every remaining phase measures human or judge behaviour, and
there is currently none to measure.

**Status (2026-08-08): 0 of 10.** `decisions/` is empty in this repo and in
the second real repo the mechanism has been run against; nothing has been
merged through `plumb merge` or `plumb fix` yet anywhere. §4.0b's two bugs
were found by running `plumb init`/`doctor` against that second repo — real
use, but short of a merge. This is the number to change before anything
below this line gets built.

### Phase 1.5 — Repair the reporting layer *(precedes Phase 2; §4.0e)*

*Question:* does plumb describe accurately what it did, and say why it refused?

**1.5.1 The decision record states the real size of the change**
- AC1: the record's `Diff:` line counts new (untracked) files as well as
  modifications to tracked ones — the same accounting `diff_adds` already does.
- AC2: a test asserts a task that only creates files records a non-zero diff.
- AC3: no other `git diff HEAD` call site omits untracked files (swept
  2026-08-17: four sites, three already correct).

**1.5.2 The record does not assert a cost it does not know**
- AC1: an adapter reporting credits rather than dollars has those credits in the
  record; an adapter reporting neither records `n/a`, never `$0`.
- AC2: a test asserts a kiro-shaped events file does not produce `Agent cost: $0`.

**1.5.3 Merge never destroys what git will not restore**
- AC1: `merge` refuses when any file under the task directory is ignored, naming
  the paths that would be lost.
- AC2: the refusal states the fix (narrow the ignore rule) rather than only the
  problem.
- AC3: a test asserts a task with an ignored `report/` is refused and its files
  survive.

**1.5.4 A regression says why it failed, not how long its output was**

*Corrected 2026-08-17.* This item was first written as "score test commands by
failures, not output lines", on the belief that adding tests could fail G2 by
lengthening output. Reading the gate disproves it: `rc -eq 0` short-circuits to
`passed` before any line comparison, so a check that exits clean never
regresses however much it prints. The real defect is Face A, not Face B — the
observed failure (2026-08-16, a .NET repo) was a test *project that did not
compile*, so `dotnet test` exited non-zero and only two of three assemblies
ran. G2 had the exit code and reported an output-length statistic instead, then
dumped 500 lines of unrelated whitespace violations over the build error.

- AC1: a regression reports the check's exit code, since a non-zero exit is
  what triggers it.
- AC2: when a regressed check's output exceeds a readable length, G2 prints its
  head and tail rather than the whole log; the full log stays on disk and is
  named.
- AC3: a check that exits 0 never regresses, however long its output — asserted
  by test, because that is the claim this correction rests on.

**1.5.5 G2 says which failures are not this task's**
- AC1: on a baseline regression, G2 reports how many violations fall in files
  outside the task's declared Scope.
- AC2: the count is derived from the Scope G2 already parsed; no new state.

**1.5.6 `doctor` identifies itself and executes what it checks**
- AC1: `doctor` prints the resolved `PLUMB_HOME` and version as its first line.
- AC2: the adapter check runs the CLI rather than testing a file for existence,
  and reports an authentication failure as a failure.

**Exit gate:** all six shipped, `plumb loc` re-verified, and the §4.0 ceiling
decision retaken against that measured number rather than against an estimate.

### Phase 2 — Instrument the human gate (P11) *(authorized only after Phase 1.5)*

*Question:* is G3 actually reviewing, and is it decaying?

**2.1 Blind the verdict**
- AC1: `plumb approve` does not display, summarize, or reference `review.md`
  before the human's decision is recorded.
- AC2: the verdict is revealed immediately after the decision, in the same
  session.
- AC3: each G3 event records `verdict_seen: after_decision`.
- AC4: a test asserts that `review.md` content never appears in the pager input.

**2.2 G3 telemetry**
- AC1: every G3 decision records duration_s, product lines shown, files shown,
  the decision, and the reason length to `events.jsonl`.
- AC2: `plumb stats` prints median G3 seconds per 100 product lines.

> **Partially delivered ahead of authorization (2026-08-11), ~14 lines.** AC1's
> *reason* half now ships: G3 requires a one-line reason on approval (it
> previously required one only on rejection, so the one decision that merges
> code was the one decision with no explanation), records it as `reason` and
> `reason_len` in `events.jsonl`, and `merge` carries it into the decision
> record as `Approved because:`. Rejection keeps its optional skip — a rejected
> change is not merged, so nothing is lost from the record.
>
> This is Phase 2 work done during Phase 1, which the ordering rule at the top
> of §4 exists to prevent, so the reason is recorded rather than absorbed: the
> P13 widening put unexplained hand-written changes on the merge path *now*, and
> an approval reason is the smallest thing that closes it. It does not reduce
> human review — the ordering rule's actual target — it adds to the record. The
> duration/lines/files half of AC1 and all of AC2 remain unbuilt and
> unauthorized. Phase 2's line estimate (120) should be read as ~106 remaining,
> and its exit gate is untouched: it still needs ≥ 20 recorded G3 decisions.

**2.3 Seeded-defect drills**
- AC1: at a recorded rate, `plumb approve` injects exactly one known defect into
  the diff *shown to the human*, never into the worktree.
- AC2: the drill outcome (caught / missed) and the seed are recorded per event,
  and the defect is revealed before merge.
- AC3: a test asserts the merged tree never contains a seeded line, for any
  drill rate including 1.0.
- AC4: drills fire in the `fix` pipeline only above the bound `fix` used to cap
  itself at — more than one product file, or more than 40 added product lines.
  At or below it the change is too small to hide a defect honestly, and the
  original exemption stands. *(Amended 2026-08-11 with P13: `fix` no longer caps
  itself, so a blanket exemption would leave the pipeline that now carries
  hand-written work of any size entirely undrilled — precisely the series Phase
  2 exists to measure.)*

**2.4 Habituation report**
- AC1: `plumb stats` prints approval rate, median G3 seconds per 100 product
  lines, median reason length, and drill catch rate, each as a trend over task
  index.
- AC2: it prints an explicit warning line when approval rate rises while drill
  catch rate falls.
- AC3: PHILOSOPHY.md's "friction is the feedback" section gains the
  falsification condition it currently lacks, stated in terms of these numbers.

**Exit gate:** **≥ 20 recorded G3 decisions including ≥ 5 drills**, and a
habituation report that either shows no decay or names it.

### Phase 3 — Outcome telemetry (P12)

*Question:* what actually escapes?

**3.1 Post-merge attribution**
- AC1: each merged task's decision record records the paths and symbols the task
  touched, at merge time.
- AC2: `plumb stats` reports, per merged task, whether any later commit within a
  configurable window (default 30 days) reverted or fixed-forward a file that
  task touched — computed by scanning git history, with no new state file.
- AC3: each merged task records `review_mode` (`full` today), so the series is
  partitionable when Phase 6 exists.

**3.2 Escape rate**
- AC1: `plumb stats` prints escape rate overall and for core paths separately.
- AC2: a task with no post-merge history inside the window is reported as
  `pending`, never as clean.

**Exit gate:** **an escape series over ≥ 20 merged tasks.** This is the number
every later phase is validated against, and Phases 4–6 are re-scoped in its
light before any of them is authorized.

### Phase 4 — Verification depth *(authorized only after Phase 3)*

*Question:* do the tests constrain the agent, or merely cover it?

**4.1 Test-adequacy ratchet on core paths**
- AC1: G2 discovers a mutation or coverage-delta command by the same manifest
  rule as its other checks — a script named exactly `mutation`, or coverage
  emitted by the existing `test` script — and never invents one.
- AC2: for changes touching `core_paths`, a score below the recorded baseline
  fails G2.
- AC3: outside core paths the score is reported only, never blocking.
- AC4: a repo with no such command is reported, never refused — this is not a
  second exit 2.

*Rationale:* agent-written tests carry more assertions than human ones (median
2 vs 1) at comparable coverage and lower complexity, and no published work
reports mutation scores on them. PRINCIPLES #9 ("tests define done") is
currently unenforced — an agent can write tests that pass against anything.
Mutation score measures the artifact rather than the model, so it is
expiry-resistant under P3.

*Deliberately deferred here:* duplication-delta and connectivity proxies.
GitClear's 2026 series (moved code 13% → 3.8% of changed lines, copy/paste
9.4% → 15.7%, function connectivity −35%) suggests both are better
review-burden proxies than line count, but that is vendor data. The first
version is a one-off analysis over this repo's own decision records, not
product code.

### Phase 5 — Comprehension as a measured output *(authorized only after Phase 3)*

**5.1 `plumb explain <path>[:<line>]`**
- AC1: returns the decision records touching that path, oldest first, including
  what the reviewer flagged as concerns and what G3 rejected, with reasons.
- AC2: implemented as a scan over decision-record front matter — no index, no
  new state file (see §7.6).
- AC3: exits 0 with an explicit "no records" line when nothing matches.

**5.2 Interrogation round (P4)**
- AC1: before G3 opens, `plumb approve` requires one recorded exchange in which
  the human asks and a fresh-context agent answers about this change; it is
  saved to `report/interrogation.md`.
- AC2: an empty or single-token question is refused.
- AC3: the decision record references the exchange.
- AC4: the `fix` pipeline declares in advance that it omits this round; nothing
  else may omit it.
- AC5: PHILOSOPHY.md non-negotiable #6 is amended to name this exception and
  its reason.

**5.3 `plumb probe [<path>]` — the ownership test as a number (P6)**
- AC1: selects a merged core-path task older than a configurable number of tasks
  and prompts the human to explain it from memory before revealing anything.
- AC2: reveals the decision record and diff afterwards, and records a
  self-scored result plus whether the explanation named the correct mechanism.
- AC3: probe results appear in `plumb stats` as an ownership series over time.
- AC4: `probe` never modifies the repo or any task state; a test asserts a clean
  tree afterwards.

*Rationale:* the Anthropic RCT's high-comprehension patterns were all
interrogative; pure delegation scored below 40%. Retrieval is not
reconstruction, so `explain` alone cannot discharge P4.

### Phase 6 — Delegation, earned by outcomes *(authorized only after Phases 2, 3, 5)*

**6.1 `core_paths` classification**
- AC1: fifth config key `core_paths` (glob list) is read by `approve` and G2.
- AC2: a change touching any core path is never sampled, under any calibration
  state.

**6.2 Risk-derived sampling (P5, P12)**
- AC1: sampling is eligible only when *all* hold: the change touches no core
  path; calibration is current under P2's thresholds; and the escape rate for
  machine-cleared changes does not exceed the human-read rate.
- AC2: the sample rate is derived from a per-task risk score computed from
  features already present in git and `events.jsonl` — product lines, files
  touched, new-file vs edit, whether tests changed, prior escape history on
  those paths — not from the confusion matrix alone.
- AC3: a 1-in-5 floor is never crossed; a test asserts it for every derivable
  risk score.
- AC4: sampling switches off automatically when the newest labelled pair is
  older than 30 tasks, the reviewer model changes, or machine-cleared escape
  rate exceeds human-read escape rate.
- AC5: every sampled-out change still produces a decision record and still runs
  the interrogation round.
- AC6: `plumb status` and `plumb stats` print the current sampling state and the
  reason for it, unprompted.

**6.3 Versioned install**
- AC1: a one-line installer places a pinned version on `$PATH`.
- AC2: the version is recorded in `.plumb.toml` and `plumb doctor` exits
  non-zero on mismatch.

**6.4 Surface self-check (§4.0a, if adopted)**
- AC1: in this repo only, `merge` fails when subcommands exceed 20 or config
  keys exceed 8.
- AC2: inert in every other repo, using the same `[ "$root" = "$PLUMB_HOME" ]`
  condition `loc` already uses.
- AC3: not added to `$GATES`.

### Phase 7 — Publish

Lead with the three numbers nobody has published:

1. **Blinded per-repo judge κ** with confidence interval and position bias.
2. **Human-gate decay**: drill catch rate and approval-rate trend over exposure.
3. **Escape rate by review mode**: human-read versus machine-cleared.

Then: README reordered to lead with those, versioned install, and a PR to
`ai-boost/awesome-harness-engineering` under Evals & Verification.

*Why this and not the pipeline:* the pipeline is now demonstrably commodity.
`agent-gates` ships hook-native structural-plus-semantic gates blocking on exit
code 2; Martian publishes review-tool precision/recall/F1 across ~300k PRs;
Kiro and spec-kit ship spec-driven flows; Meta published RADAR. What is
unoccupied is per-repo *blinded* calibration, measured human-gate decay, and
mutation data on agent-written tests. Three cheap numbers, none of them a
feature.

### Not building

- Self-refining harness state (P1 — Prime Agent demonstrated why, while also
  demonstrating that it works)
- Anything owning the agent loop: compaction, tool design, context management
  (P7)
- A decision-record index — a scan over records is enough until measured
  otherwise (§7.6)
- `ctx` tooling (§7.1); containers (§7.2, superseded by the runtime's own
  sandbox — §7.4)

---

## 5. Open risks and how each is closed

### 5.1 — G3 does not scale with agent throughput

**The risk.** The pipeline requires a human at the approval gate. As agents get
faster, that human becomes the bottleneck, and the industry is moving toward
less human reading, not more. The corroboration is now direct: 61.38% of
agent-authored PRs in the wild receive no review activity, and human-only review
in the same repos falls from 25.21% to 8.08%.

**Mitigation — risk-derived sampling, gated on outcomes** (revised; see §7.5).
The previous design derived the sample rate from the measured confusion matrix.
That is replaced by RADAR's shape: eligibility gate (core paths, never sampled)
→ per-change risk score from features already in git and events → calibrated
G2.5 → sampled human review, with a 1-in-5 floor. Calibration is a *necessary
condition*, not the derivation.

**Mitigation — staleness decay.** Sampling switches off when the newest labelled
pair is older than 30 tasks, when the reviewer model changes (a different judge
is a different judge, and judge rankings are benchmark-unstable), or when
machine-cleared changes show a higher escape rate than human-read ones.

**Falsification, now built rather than promised.** Phase 3 ships escape
attribution *before* Phase 6 ships sampling. If machine-cleared changes carry
materially more escaped defects, sampling is wrong and this section is the thing
that was wrong. Under the old ordering there would have been no series to check.

### 5.2 — Nobody calibrates, so the differentiator is invisible

**The risk.** Calibration needs a real labelled sample before it says anything —
and the honest number is now larger than the old ≥ 20: field practice is 100–300
pairs, and the headline metric is chance-corrected. Solo users will run
`implement` and skip `calibrate`.

**Mitigation — make the incentive mechanical, not exhortative (P10).** Sampling
remains the reward, and it stays locked until both calibration *and* the escape
series justify it.

**Mitigation — make the uncalibrated state loud.** Every G2.5 verdict from an
uncalibrated reviewer prints its status inline, now with the honest metric:

```
VERDICT: pass   [ADVISORY — uncalibrated, κ n/a, 7 pairs]
```

`plumb status` and `plumb stats` carry the same line unprompted.

**Mitigation — lower the cost of a pair.** Every `plumb approve` produces a
label as a by-product of normal use. Blinding (Phase 2.1) makes those labels
*valid*; before it, more pairs would only have measured anchoring more
precisely.

**And the branch this section previously lacked.** If G2.5 never clears — a real
possibility, since the best dedicated products reach ~64% F1 — then the reward
never unlocks and §5.2's incentive engine has nothing to give. That is survivable
*because* sampling's binding constraint is the escape series (P12), not the
matrix: risk-derived sampling can still be justified by outcomes with an
advisory reviewer. What is not survivable is a differentiator that never
produces a number, which is why Phase 7 publishes three, not one.

### 5.3 — Adoption, not language, is the credibility problem

**The risk.** Zero stars reads as rejected rather than undiscovered.

**Mitigation.** Phase 7, in order, and only after Phases 1–3 exist. The three
published numbers are the artifacts that distinguish this from an opinion — and
the pipeline no longer distinguishes anything, so leading with it would confirm
the "one more gate pipeline" reading.

### 5.4 — The human gate decays and the tool cannot see it

*New.* Approval rates rise ~14.5 points and comment effort falls ~22% with
accumulated exposure to agent code, agent-specifically. Plumb currently has no
instrument that would detect this happening to its own operator, and its
constitution treats a TTY as proof of review.

**Mitigation.** Phase 2 in full: blinding, telemetry, seeded-defect drills, and
a habituation report that says so out loud. **Falsification:** if drill catch
rate holds steady across 50+ G3s while approval rate rises, the decay hypothesis
is wrong for this operator and Phase 2's drills can be reduced to a lower rate —
recorded, with the number that justified it.

### 5.5 — Abandonment through ceremony

*New.* The failure mode that ends this project is not an escaped defect; it is
not reaching for the tool on a small change. Böckeler's independent evaluation
of two spec-driven tools reached exactly that verdict — a sledgehammer on a nut,
and a preference for reading code over reading generated markdown.

**Mitigation.** `plumb fix` (Phase 1.2) as a declared pipeline, plus Phase 1's
exit gate, which measures use rather than intent: ten merged tasks or the plan
does not advance. **Falsification:** if `fix` accounts for most merges and full
pipeline runs stop, the gates are not paying for themselves at all — which is
a finding, and a more useful one than another planning round.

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

Reversals of open items from the pre-Plumbline design (the now-retired
PLUMB-PLAN.md), logged with reasons. Each of these had a decision procedure
that plan did not complete; recording the reversal is the honest alternative
to letting a reframe quietly close it.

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

### 7.4 — Container isolation: deferral discharged by the runtime (2026-08-08)

**Was:** §7.2 — deferred indefinitely under P7, accepting a stated regression:
worktrees isolate the tree and branch but not the filesystem or network, so an
implementer could read or write outside the worktree, exfiltrate, or make
arbitrary outbound calls.

**Now:** the accepted cost is retired. Claude Code ships native OS-level
sandboxing — filesystem and network isolation via OS primitives, egress through
a localhost allowlist proxy, inherited by subagent Bash. Plumb enables it in the
adapter (Phase 1.1) and reports its state in `doctor`; it still builds no
container runtime.

**What remains open:** the kiro adapter. Per-command allowlists are containment,
not confinement, and if Kiro has no equivalent then `doctor` says so explicitly
rather than implying parity. §7.2's re-open condition (specs from a source other
than the operator; employer policy requiring sandboxed execution) is satisfied
for the claude adapter and unsatisfied for kiro until that line exists.

### 7.5 — Earned sampling: re-derived from risk and outcomes (2026-08-08)

**Was:** §5.1 — sample rate derived from the measured confusion matrix, floor of
1-in-5, unlocked by clearing P2's thresholds.

**Now:** derived from a per-change risk score, eligibility-gated by
`core_paths`, and *validated against escaped defects*. Calibration becomes a
necessary condition rather than the derivation.

**Reason:** Meta's RADAR (arXiv 2605.30208) demonstrates selective human review
at scale — 60.31% auto-approval at a 50th-percentile risk threshold over 535k+
diffs, revert rate 1/3 and incident rate 1/50th of the non-automated population
— and its safety case rests on reverts and incidents, not on judge–human
agreement. Agreement measures concordance; risk is a property of the change.
The ordering error is corrected in the build order: instruments (Phase 3) ship
before delegation (Phase 6).

### 7.6 — `plumb explain`: the index is struck (2026-08-08)

**Was:** §4.2 — decision records gain an index, written at merge and queried at
read, budgeted at 200 lines, with a Rust trigger at `explain` p95 > 200ms.

**Now:** `explain` is a scan over decision-record front matter. No index, no new
state, ~40 lines. The latency trigger tied to the index is void with it; §6's
remaining Rust trigger is baseline migration exceeding 150 lines.

**Reason:** the index was optimisation ahead of measurement, against a corpus
that is currently empty. If a real decision history makes the scan slow, that is
the measurement that authorises an index — and it will be a measurement rather
than an assumption.

### 7.7 — Calibration thresholds: TPR/TNR → chance-corrected κ (2026-08-08)

**Was:** P2 — TPR ≥ 0.80, TNR ≥ 0.70 over ≥ 20 labelled pairs.

**Now:** κ ≥ 0.6 with the 95% CI lower bound above 0.5, position bias
|P(A) − 0.5| < 0.10, n in the low hundreds, labels blinded, everything reset on
a reviewer-model change.

**Reason:** raw agreement overstates discriminative ability by 33.8–41.2 points
("Reliability without Validity", arXiv 2606.19544); an 85%-agreement judge is
κ ≈ 0.48; judges can be 0.99 reproducible with 0.19 position bias and κ 0.29.
And the old pairs were collected *after* the human saw the verdict, so they
measured anchoring. A threshold expressed in the wrong metric, on n=20, would
have unlocked less human review on a confidence interval spanning "good judge"
to "coin flip."

### 7.8 — One fixed pipeline shape: `plumb fix` admitted (2026-08-08)

**Was:** a single pipeline shape for every change, with "no skip flags" read as
"no second shape."

**Now:** `plumb fix` — hand-authored, G2 + G3 + merge, bounded by
`diff_budget_lines` (single-file/40-line caps struck 2026-08-11, see P13) — as a
second *named* pipeline (P13, ✅ shipped §4 Phase 1.2). The pre-Plumbline plan already
licensed exactly this ("a second named pipeline behind a flag — never a
DSL"), so this is a reading corrected, not a non-negotiable broken: a named
pipeline is a declared gate set chosen in advance, and bypassing a gate the
chosen pipeline includes stays forbidden.

**Reason:** Böckeler's evaluation of Kiro and spec-kit — a small bug fix
expanding to four stories and sixteen acceptance criteria, "like using a
sledgehammer to crack a nut." Abandonment on small changes is the most likely
end of this project, and it is a failure mode no gate can detect.

### 7.9 — The METR citation is withdrawn (2026-08-08)

**Was:** used in conversation and reasoning as evidence that AI-assisted
development is slower than it feels (19% slower, 20% perceived faster).

**Now:** withdrawn as evidence of slowdown. METR labels the early-2025 result
historical; its Feb 2026 follow-up (n=57) produced estimates it characterises as
"only very weak evidence" and an explicit *lower bound*, with 30–50% of
participants withholding the tasks they most expected AI to help with, and METR
now states developers are likely *more* sped up than the 2025 figure implies.

**What survives:** the perception gap — self-assessed speed diverged from
measured speed. That is the part this project relies on, and it is why Phase 3
measures outcomes instead of asking how it felt. Nothing in the committed docs
currently cites the 19% figure; if it enters the writing later, it carries this
correction with it.

---

### 7.10 — Fan-out is retired; multi-task plans run sequentially (2026-08-12)

**Was:** a multi-task plan fanned out — one implementer per task, each in its
own worktree branched from the feature worktree's HEAD, run in parallel under
`fanout_cap`, then joined by committing each subtask branch, merging it into
the feature worktree, and `reset --mixed` to leave the combined result
uncommitted. ✅ shipped as build step 4; retired here.

**Now:** the tasks run one after another in the *same* feature worktree. Same
plan format, same G1 disjoint-scope check, same uncommitted result for G2. Only
the parallelism and the per-subtask worktrees are gone.

**Reason — the principle, first.** §5.1 records this project's largest open
risk as *G3 does not scale with agent throughput*. Fan-out existed to increase
agent throughput. It optimised the cheap resource (agent minutes) and inflated
the expensive one (human comprehension at G3, which reads a combined diff
assembled from agents that could not see each other's work). A feature whose
only benefit is more of the thing your top risk is about is not carrying its
weight.

**Reason — the evidence.** Two structural failures inside one evening
(2026-08-11), on a real multi-task plan in a work repo:

1. *Blind authoring.* The plan's second task was tests for the first task's
   code. Its worktree branched from base, so the production code did not exist
   in it. The implementer wrote 32 tests against an API it had never compiled
   against, and said so in its own summary. (The plan that produced this split
   was itself a bug — see the `roles/planner.md` change of the same date — but
   fan-out is what made the split *unrecoverable* rather than merely wasteful.)
2. *Retries impossible.* Fan-out's final step leaves the feature worktree
   dirty by design, and its join requires that worktree clean. So a G2 failure
   on a multi-task plan blocks the retry meant to fix it: subtask branches fork
   from base, regenerate everything, and the join collides with the previous
   run's own output — after ten minutes and a full agent bill, reported as
   "scopes overlapped in practice", which was false.

Both come from one root: **subtask worktrees can see neither each other nor the
previous attempt.** That is inherent to parallel isolated checkouts, not a
defect to be patched. Sequential execution in one worktree dissolves both — a
later task sees the earlier task's code, and a retry sees the attempt G2
rejected, which is exactly what `g2.log` is handed to it to discuss.

**What it costs:** three ten-minute tasks now take thirty minutes instead of
ten, unattended. That is the whole trade, and it is worth making.

**What it returns:** −56 product lines; the last four `eval` calls in the
codebase (subtask pids, needed because bash 3.2 has no associative arrays);
`ensure_wt`/`bootstrap_wt` calls per subtask; and the `fanout_cap` config key —
which brings the surface back to **8 keys**, under the cap §4.0a proposes and
which `agent_model` had just breached.

**Retained:** `plan_tasks`, the `## Task:` plan format, G1's disjoint-scope
check, and `PLUMB_SUBTASK` in both adapters. Multi-task plans are still a
supported shape; only their execution changed. G1's scope check stays because
disjoint scopes remain the contract that makes a multi-task plan reviewable —
sequential execution makes overlap survivable, not correct.

## 8. Evidence base

Every claim above that rests on outside work, with what it is doing here. Dated,
so a future reversal has something to check rather than re-derive. Where a
source is vendor-published it says so.

| Claim | Source | Used for |
|---|---|---|
| Prompt constraint fails against a working optimizer | Prime Intellect, Prime Agent (Aug 2026) — RCON exploit refined into a skill; 95.5% ARC-AGI-3 | P1 |
| No single verifier certifies agent output | *The Verification Horizon*, arXiv 2606.26300 | P1 corollary; Phase 4 |
| Raw agreement overstates judges by 33.8–41.2 pts; reliability ≠ validity; verbosity bias solved | *Reliability without Validity*, arXiv 2606.19544 (21 judges) | P2; §7.7 |
| Best dedicated review tools ~64% F1 | Martian Code Review Bench (17 tools, ~300k PRs; vendor blogs each claim #1 at different dates) | P2's never-clears branch; Phase 7 |
| Comprehension is built by interrogation; delegation costs 17 pts | Anthropic RCT, 29 Jan 2026, n=52, 50% vs 67%, d=0.738, p=0.01 | P4; Phase 5.2 |
| Selective human review works at scale, validated on reverts/incidents | Meta RADAR, arXiv 2605.30208 — 60.31% auto-approval, revert 1/3, incidents 1/50th | P5; P12; §7.5 |
| Authorship no longer implies understanding | *The Substrate Collapse*, arXiv 2606.20882 | P6 |
| Runtime sandboxing is now vendor-supplied | Claude Code sandboxing docs (OS primitives, allowlist proxy, subagent inheritance) | P7; §7.4 |
| Human review of agent code habituates: approval +14.5 pts, comment effort −22%, agent-specific | *Habituation at the Gate*, arXiv 2606.22721 (400 reviewers, 11,429 reviews) | P11; §5.4 |
| 61.38% of agent PRs get no review; human-only review 25.21% → 8.08%; 25.92% of comments are agent steering | arXiv 2605.02273 (33,596 PRs) | P11; §5.1 |
| 45.1% of merged agent PRs need human revision; 9.9% of generated methods deleted | arXiv 2605.06464; agentic-PR study 2605.22534 | §5.1 |
| Verification tax; throughput +2–18% with declining stability; J-curve | DORA 2025/2026 | P12 |
| Agent tests: more assertions (2 vs 1), comparable coverage, no mutation data published | arXiv 2603.13724 | Phase 4 rationale |
| Mutation testing as the adequacy signal for AI-written tests | Thoughtworks Technology Radar; Gartner | Phase 4 |
| Duplication up, refactoring and connectivity down | GitClear 2026 (**vendor data**) — moved 13% → 3.8%, copy/paste 9.4% → 15.7%, function connectivity −35% | Phase 4 deferral |
| Spec-driven ceremony is abandoned on small changes | Böckeler, *Exploring Gen AI* (Kiro / spec-kit / Tessl) | P13; §5.5 |
| The gate-pipeline niche is occupied | `agent-gates` (hook-native structural + semantic gates, exit 2) | Phase 7 framing |
| Harness/scaffolding design drives agent quality independent of the model | arXiv 2607.03691 | Why this project is worth building at all |
| Harness has a constitutive definition that excludes orchestrators | arXiv 2606.10106 | §1 — plumb is outside the category, not a quarter of it |
| Perception of speed diverges from measurement; slowdown figure retracted | METR 2025 study + Feb 2026 update | §7.9 |
