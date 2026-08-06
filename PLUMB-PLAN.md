# Terminal AI Engineering Harness — Build Plan

*Renamed from HARNESS-PLAN.md to PLUMB-PLAN.md (2026-08). The tool named
`harness` in this document's history is `plumb` today — see
[Plumbline — Plan](PLUMBLINE-PLAN.md) §2 for the rename and its rationale.
Historical entries below (dated decisions, the original name choice) are left
as accurate history; mechanism references (env vars, file names) are updated
to match the tool as it exists now.*

**Working name:** TBD (suggestion: `forge` or `gate`)
**Owner:** Dane
**Date:** July 2026
**Status:** Approved design, pre-build

---

## 1. Vision

A thin terminal harness that drives systematic, well-executed software development by orchestrating existing agent CLIs (Claude Code, Copilot CLI, Kiro CLI) through mechanical quality gates, with aggressive token economy and bounded parallelism.

Plumb is a **convention plus a small CLI, not an application**. It enforces Karpathy's agentic-engineering discipline mechanically: spec design, plan validation, diff review, eval loops, and human oversight as the final gate.

**Anti-goals (learned from Atelier / Forgiven):**

- Do not own the agent runtime or IDE loop
- No workflow DSL or engine — dynamism lives in data (the plan), not in machinery
- No persona/role frameworks (BMAD, SuperClaude) — roles are prompts plus permissions
- v1 stays under ~1,500 lines total. If it grows past that, something is wrong.
  (Raised to ~1,700 for v2 — see §9.6; the discipline holds, the ceiling moved once, in the open.)

---

## 2. Core principles

1. **Gates, not virtue.** An agent cannot advance a phase; only a passing gate (exit 0) can.
2. **Token economy is enforced, not hoped for.** Agents never read whole files by default; they use symbol-aware retrieval.
3. **The plan is the workflow.** The human-approved plan declares tasks, file scopes, and fan-out. No separate workflow definition exists.
4. **Roles = prompt + permissions + pipeline position + fresh context.** Nothing more.
5. **Repos define their own quality bar.** Plumb discovers each repo's existing lint/type/test config and **refuses to run where none exists**. It never supplies a default toolchain.
6. **Human review is never automated.** G3 is always a person.
7. **Knowledge compounds.** Every merged task writes back a decision record.

---

## 3. Architecture layers

### Layer 1 — Session substrate: zmx

- One zmx session per agent task: `zmx attach px.taskname`
- Session prefix per feature (`ZMX_SESSION_PREFIX`), `zmx wait` as the join point
- Daemon-per-session isolation: one crashed agent doesn't take down the rest
- Window management stays with the OS (no tmux layer)

### Layer 2 — Isolation: containers + worktrees

- Git worktree per task; bind-mounted into a throwaway container (Apple `container` or Docker)
- Agents write only inside the sandbox; merges happen only through the gate layer
- Reviewer role gets a **read-only** mount

### Layer 3 — Context economy: `ctx` subcommand

Agents are steered to use these instead of reading files:

| Command | Purpose | Backed by |
|---|---|---|
| `ctx map` | Repo skeleton (files, symbols, signatures) | tree-sitter |
| `ctx sym <name>` | Single symbol + signature + docstring | tree-sitter / ast-grep |
| `ctx grep <pattern>` | Lexical search with line budgets | ripgrep |
| `ctx doc <topic>` | Knowledge retrieval | Obsidian vault |

Steering rule (one sentence, in AGENTS.md): *"Never read whole files; use ctx. Escalate to full source only when ctx is insufficient."*

fzf is used interactively by the human for context selection when composing specs.

### Layer 4 — Gates

Each gate is an executable that exits 0 or 1. Claude Code hooks invoke them natively; the orchestrator runs them for other CLIs.

| Gate | Name | Checks |
|---|---|---|
| **G0** | Spec gate | SPEC.md exists, has acceptance criteria, human-approved |
| **G1** | Plan gate | Plan references only real symbols/files (ast-grep/ctags check — cheap hallucination detection); task file scopes are disjoint if fan-out is declared |
| **G2** | Diff gate | Repo's own lint + typecheck + tests pass; diff-size budget respected; no files touched outside declared scope. **Refuses to run if the repo has no lint/type/test config.** |
| **G2.5** | Review gate | Fresh-context reviewer agent (different model than implementer), read-only, outputs structured verdict: blocking / concerns / pass |
| **G3** | Human gate | You read the diff. Never automated. |

### Layer 5 — Roles

Three files. That is the whole team.

```
roles/
  planner.md      (~40 lines: decompose spec into tasks with file scopes)
  implementer.md  (~40 lines: implement one task within scope, use ctx)
  reviewer.md     (~40 lines: what to look for, structured verdict format)
```

Mechanics per role:
- **Prompt:** the role file, appended as system prompt (`claude -p --append-system-prompt roles/reviewer.md`)
- **Permissions:** implementer = write in sandbox; reviewer = read-only, no write tools
- **Context:** always fresh. The reviewer never shares context with the implementer (self-review contamination)
- **Cross-model review:** reviewer runs on a different model/CLI than the implementer via the adapter layer

### Layer 6 — Adapter layer

One contract: `run(task_spec, workdir) → diff + report`

```
adapters/
  claude.sh    (claude -p, hooks for gates)
  copilot.sh
  kiro.sh
```

Plumb owns the spec format (`SPEC.md`, `PLAN.md`); adapters translate. Agents are interchangeable.

### Layer 7 — Steering files (layered, small, nothing else auto-loaded)

```
~/.plumb/PRINCIPLES.md    (~40 lines, global engineering principles)
repo/AGENTS.md             (~60 lines, repo conventions + the ctx rule)
task/SPEC.md               (per-task, the only task-specific context)
```

### Layer 8 — Knowledge writeback

On merge: append a one-page task record (spec link, key decisions, gate results) to `repo/decisions/` and optionally the Obsidian vault. ADR discipline, near-zero effort.

---

## 4. Pipeline (fixed shape)

```
SPEC ──G0──▶ PLAN ──G1──▶ IMPLEMENT ──G2──▶ REVIEW ──G2.5──▶ HUMAN ──G3──▶ MERGE ──▶ WRITEBACK
                              │
                              ├─ task A (worktree + container + zmx px.a)
                              ├─ task B (worktree + container + zmx px.b)
                              └─ zmx wait (join) before G2 runs across the set
```

- Fan-out happens **only** at implement, **only** when G1 has verified disjoint file scopes
- Concurrency cap: **2–3** (matches human judgment bandwidth — the real bottleneck)
- If a second pipeline shape is ever genuinely needed (e.g. docs-only, skip G2 tests), add it as a **second named pipeline behind a flag** — never a DSL

---

## 5. Per-repo configuration (~8 lines of TOML, optional)

```toml
# .plumb.toml
reviewer_model = "gpt-5"        # cross-model vs implementer
fanout_cap = 2
review_blocking = true
diff_budget_lines = 400
```

No other configuration exists.

---

## 6. Repo layout convention

```
myrepo/
  .plumb.toml            (optional)
  AGENTS.md
  decisions/             (writeback records)
  .tasks/
    feature-x/
      SPEC.md
      PLAN.md
      report/            (gate outputs, reviewer verdicts)
```

---

## 7. Build order

| Step | Deliverable | Proves |
|---|---|---|
| **1** | Repo layout + G0–G3 gate scripts + Claude adapter; single-task flow end to end on one real repo | The gate design meets reality |
| **2** | `ctx` tooling (map, sym, grep, doc) + steering rule | Token economy works in practice |
| **3** | Worktree + container isolation | Sandbox model |
| **4** | zmx fan-out + `zmx wait` join + G1 disjoint-scope check | Bounded parallelism |
| **5** | Second adapter (Copilot or Kiro) + cross-model review | The abstraction holds |
| **6** | Writeback to decisions/ and vault | Knowledge compounds |

Start with shell/just scripts. Promote hot paths to a small Rust or TypeScript binary **only when proven** by usage.

---

## 8. Tooling inventory

| Tool | Role |
|---|---|
| zmx (+ zsm) | Session persistence, orchestration join points |
| Apple `container` / Docker | Agent sandboxes |
| git worktree | Per-task isolation |
| tree-sitter / ast-grep | Symbol-aware retrieval, G1 hallucination check |
| ripgrep | Lexical search with budgets |
| fzf | Human context selection during spec writing |
| just / shell | v1 orchestrator |
| Claude Code / Copilot CLI / Kiro CLI | Interchangeable agent runtimes |
| Obsidian vault | Knowledge repository (`ctx doc`) |

---

## 9. Success criteria

- v1 under ~1,500 lines (met; v2 ceiling ~1,700 — §9.6; raised to ~2,300 for the Plumbline rename/build order — §9.7)
- A feature goes spec → merge with every gate exercised, on a real repo
- Token usage per task measurably lower than naive full-file agent runs (log and compare)
- A repo with no lint/test config is **refused**, not accommodated
- Reviewer catches at least one real issue the implementer missed (cross-model validation)
- You can hand the convention to another engineer with only PRINCIPLES.md and this plan

---

## 9.7 Budget: raised to ~2,300 (decided 2026-08-06)

`plumb loc` — the tool's own authoritative counter — reports **1,563** lines
of product code today, not the ~967 the Plumbline plan's §4.0 budget table
assumed across three review rounds. The error was a counting bug, not scope
creep: `find . -name "*.sh"` silently excludes `bin/harness`/`bin/plumb`
because it has no `.sh` extension, so 579 lines were never in the count. See
[PLUMBLINE-PLAN.md](PLUMBLINE-PLAN.md) §4.0 for the full correction.

Against the true 1,563-line baseline, the ~1,700 ceiling leaves ~137 lines of
headroom — not enough for the Now-phase build order Plumbline §4 lays out
(baseline ratchet, `plumb explain`, `plumb run`, `core_paths` classification,
earned sampling, the `loc`-as-gate check: ~725 lines budgeted there). Per the
same committed-bump-with-a-reason discipline §9.6 used, the ceiling rises
once, in the open, to **~2,300** — 1,563 actual + ~725 budgeted new work +
~12 lines slack. This is not scope creep on top of §9.6's list; it is §9.6's
list turning out to have always cost more than the tool was measuring, plus
the deliberate new scope the rename plan adds on top.

The next number to watch is the same one §9.6 named: if a future `plumb loc`
reading diverges from what a build order believes it's spending, verify
against `plumb loc` before trusting a budget table again — that check should
have caught this the first time.

## 9.6 Budget: raised to ~1,700 (decided 2026-07-15)

The v1 ~1,500 target was met and held through the whole v1 build. v2 added,
by deliberate choice, features that don't exist in v1: fan-out, worktree
isolation, six guards (split-brain, detached-HEAD, empty-diff, merged-task,
no-such-task, budget), `diff`, `adopt`, credits, DIRECTION, calibrate, stats.
Consolidation-to-Python does NOT reclaim lines (Python boilerplate is heavier
than dense shell — a tested finding), so the honest move is to raise the
ceiling once, in the open, with this list as the reason — the same
committed-bump-with-a-reason discipline the diff budget uses. This is the
budget doing its job: it forced a conscious decision instead of silent growth.
Isolation stays first prize (single-tree-by-default was rejected); `adopt` is
the bridge that lets exploration happen in main while delivery stays isolated.

## 9.5 Remaining roadmap (written 2026-07-12; ordered)

1. **Step 4 — fan-out** *(in progress, dogfooded through the tool itself)*:
   parallel implementers on multi-task plans, one worktree per subtask,
   portable `&`+`wait` join, `fanout_cap` respected; subtask branches combine
   into the feature worktree as uncommitted changes so G2→merge run unchanged.
   zmx session integration is a follow-up nicety, not a dependency.
2. **Core consolidation** *(trigger fired at 1,200)*: plan parsing (awk), the
   TOML reader (sed), verdict parsing, and the scattered Python converge into
   the Python core, shell shrinks to glue. Woven through, one slice per task
   (diff_adds was the first).
3. **Step 2 — `ctx` tooling: MEASURE FIRST, then build or retire.** The plan
   predates 2026 agent CLIs, whose transcripts already show ranged reads and
   grep-first retrieval — ctx's steering half may be ambient behavior now.
   Decision gate: gather 1–2 weeks of per-task credits/duration (kiro credits
   now parsed into events.jsonl) and inspect transcripts for whole-file-read
   waste on large files. Waste found → build ctx minimal (map + sym only).
   None found → strike step 2 as satisfied-by-ecosystem, record it in §10,
   and success criterion 3 is answered by the baseline itself.
4. **Containers** (step 3's second half): throwaway container per worktree.
   Kiro's regex command allowlists are containment, not confinement.
5. **Small debts**: TDD red-proof in G2 (build or strike); stats re-run signal
   ("task ran G2 six times") and 30–90-day turnover ratio from decision
   records; `plumb abandon <task>` for orphaned worktrees; exercise true
   cross-model review when claude credit exists (calibrate becomes a model
   comparison).
6. **The two non-code criteria**: plumb's own development flows through
   plumb (started with this roadmap's own task), and the second-engineer
   handoff test — PHILOSOPHY.md plus the repo, one colleague, watch where
   they stall.

## 10. Open decisions

- [x] Name (2026-07-08): `harness`
- [x] Language (decided 2026-07-09): **stays shell.** Simplicity, hackability, and
  zero-install are features; the black-box test suite is the conformance spec for
  any future port. Revisit ONLY when a trigger fires: (a) product code exceeds
  ~1,200 lines with build-order steps unbuilt, (b) step-4 fan-out needs process
  management shell+zmx can't express, or (c) the structured-data core (plan
  parsing, events, config) dominates — then port that core as one small binary
  and keep gates/adapters as scripts calling it.
- [ ] Diff-size budget default
- [ ] Reviewer verdict schema (JSON vs structured markdown)
- [x] Vault writeback (decided 2026-07-11): automatic when `PLUMB_VAULT` (env,
  machine-level — a vault is a fact about the machine, not the repo) points at a
  directory; the record is copied to `$PLUMB_VAULT/plumb/<repo>/` with
  Obsidian frontmatter. In-repo `decisions/` stays canonical. Unset = skipped.
- [x] Spec revision (decided 2026-07-09): agents never apply critique fixes to
  specs — revision converges to generation. The one sanctioned clerical form is
  `plumb split`: repartition the human's own words into staged drafts,
  `Status: draft` forced mechanically, human approves each. Nothing beyond that.
- [x] Observability (decided 2026-07-08): **plumb emits, it never serves.** Every agent run captures its full event stream to `report/<role>-transcript.jsonl`; gates and phases append usage/cost/duration to `report/events.jsonl`. Any dashboard/HTTP viewer is a separate external reader of those files — never a plumb subcommand. Live watching of running agents is Layer 1's job (`zmx attach`).
