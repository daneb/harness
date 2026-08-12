# Decision record — retire-fanout

- Date: 2026-08-12
- Pipeline: fix
- Review: VERDICT: (no review)
- Approved: 2026-08-12 12:01:05 by danebalia
- Approved because: It might not be. I will confirm and test. Its a critical change, but fanout is costly at present
- Gates: g0 g1 g2.5 g2 g3 
- Diff: 11 files changed, 119 insertions(+), 83 deletions(-)
- Self-hosted: yes — gates ran from this repo's own plumb, not an independent copy
- Agent cost: $0
- Agent time: 0s

## Spec

## Problem

Fan-out ran the tasks of a multi-task plan in parallel, one implementer per
task, each in its own worktree branched from the same base, joined afterwards
by merging each subtask branch into the feature worktree and resetting to leave
the result uncommitted. It shipped in July as build step 4 and never completed
a real multi-task plan until 2026-08-11, when it failed twice in one evening.

Both failures had one root: a subtask worktree can see neither its siblings nor
the previous attempt. A task that wrote tests for a sibling's code never had
that code in its tree, so the implementer wrote 32 tests against an API it had
never compiled against. And because fan-out's last step leaves the feature
worktree dirty while its join requires it clean, a G2 failure blocked the retry
meant to fix it — ten minutes and a full agent bill, reported as "scopes
overlapped in practice", which was untrue.

That is inherent to parallel isolated checkouts, not a bug within them. And the
feature it bought — more agent throughput — makes worse the risk §5.1 names as
this project's largest: G3 does not scale with agent throughput.

## Proposal

A multi-task plan runs its tasks sequentially in the one feature worktree. Each
implementer sees what the previous one wrote; a retry sees the attempt G2
rejected, which is what g2.log is handed to it to discuss. The plan format, G1's
disjoint-scope check, PLUMB_SUBTASK and the uncommitted-result contract for G2
are all unchanged — only execution changes.

fanout_cap is removed, taking the config surface back to eight keys. The
adapters' subtask prompt no longer tells the implementer its siblings are
running in parallel elsewhere. PLUMBLINE-PLAN.md §7.10 records the decision,
its evidence and its cost.

Not changed: single-task plans, worktree-per-task isolation, or any gate.

## Acceptance Criteria

- [ ] A multi-task plan runs its tasks in order in the feature worktree, and no
      per-subtask worktree is created.
- [ ] A test proves a later task sees an earlier task's work.
- [ ] A test proves a second `implement` run succeeds against the dirty
      worktree the first one left.
- [ ] A failing task names itself, stops the run, and later tasks do not run.
- [ ] G1 still refuses overlapping scopes in a multi-task plan.
- [ ] `fanout_cap` is absent from templates/plumb.toml and from doctor's known
      keys; `plumb doctor` reports it as a key plumb does not read.
- [ ] PLUMBLINE-PLAN.md carries §7.10 with the reason and the accepted cost.
- [ ] make lint and make test pass at or below their .plumb.toml baselines.

## Out of scope

- Restoring parallelism in any other form.
- Whether the July decision to build fan-out should have been authorised before
  a single task had run end to end. That is a question about the plan's own
  sequencing, not about this change.
