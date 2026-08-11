# Decision record — fix-keeps-intent

- Date: 2026-08-11
- Pipeline: fix
- Review: VERDICT: (no review)
- Approved: 2026-08-11 09:27:22 by danebalia
- Approved because: Intent tracks with decision and code is simple
- Gates: g0 g1 g2.5 g2 g3 
- Diff: 8 files changed, 296 insertions(+), 61 deletions(-)
- Self-hosted: yes — gates ran from this repo's own plumb, not an independent copy
- Agent cost: $0
- Agent time: 0s

## Spec

## Problem

Hand-written changes had no route through plumb. `fix` capped itself at one
file and forty lines, so anything larger fell out of the tool entirely rather
than into the full pipeline — 427 product lines went to master over the
weekend of 2026-08-08 with no gate, no record, and one commit at 562 lines
against a 400-line budget nobody checked. Widening `fix` then exposed a
second hole: it generated its own SPEC, so its decision records quoted
boilerplate instead of intent, and G3 captured a reason only on rejection —
the approval that merges code was the one decision with no explanation.

## Proposal

`fix` loses its file and line caps and is bounded by `diff_budget_lines` like
every other task. It scaffolds SPEC.md and refuses until a human writes
Problem and Proposal, placeholders rejected. G3 requires a one-line reason to
approve, recorded as reason/reason_len in events.jsonl and quoted in the
decision record. The record flags a self-hosted merge. The test suite no
longer inherits the caller's stdin, which made G3 tests hang in a terminal
and pass in CI. Not changed: the gate set, the agent phases fix omits, or
G3's refusal to run without a TTY.

## Acceptance Criteria

- [ ] G2 passes (repo's own lint/typecheck/tests; scope; diff_budget_lines)
- [ ] G3 approved
