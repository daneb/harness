# Decision record — diff-shows-new-files

- Date: 2026-08-12
- Pipeline: fix
- Review: VERDICT: (no review)
- Approved: 2026-08-12 11:19:44 by danebalia
- Approved because: Basic fix for diff tracking
- Gates: g0 g1 g2.5 g2 g3 
- Diff: 2 files changed, 22 insertions(+), 2 deletions(-)
- Self-hosted: yes — gates ran from this repo's own plumb, not an independent copy
- Agent cost: $0
- Agent time: 0s

## Spec

## Problem

`plumb diff` listed untracked files by name and never showed their contents,
so the command you reach for to investigate a change showed strictly less than
the gate that judges it: gates/g3-human.sh already prints new files in full.

That gap is widest exactly where it hurts. `git diff HEAD` cannot see an
untracked file at all, and after a fan-out join, `reset --mixed` turns every
newly added file back into an untracked one — so for a multi-task implement
run, the entire output of both subtasks appeared as a list of paths with no
content anywhere. Investigating a G2 scope violation on 2026-08-11 produced
nothing usable: the offending file was named, and its contents were only
reachable by leaving plumb and reading the worktree by hand.

## Proposal

`plumb diff` prints each new file in full, under a per-file header, the same
way G3 does. A binary file is named with its byte count instead of having its
bytes written to the terminal — G3 does not do this, and should adopt it.

Not changed: the tracked-file diff, the delta/pager selection, or which tree
the diff is taken from.

## Acceptance Criteria

- [ ] `plumb diff` prints the content of an untracked new file, indented under
      a header naming it.
- [ ] A binary new file is named, with its size, and its bytes are not printed.
- [ ] The existing tracked-file diff output is unchanged.
- [ ] make lint and make test pass at or below their .plumb.toml baselines.

## Out of scope

- Teaching gates/g3-human.sh the same binary guard. It has the same defect and
  should get the same fix; it is a separate change to a gate.
- Anything about fan-out leaving joined work untracked, which is what made this
  defect load-bearing rather than cosmetic.
