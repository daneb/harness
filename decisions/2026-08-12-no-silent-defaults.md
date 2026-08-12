# Decision record — no-silent-defaults

- Date: 2026-08-12
- Pipeline: fix
- Review: VERDICT: (no review)
- Approved: 2026-08-12 10:17:44 by danebalia
- Approved because: Simple fix to just improve visibility on model use
- Gates: g0 g1 g2.5 g2 g3 
- Diff: 4 files changed, 56 insertions(+), 3 deletions(-)
- Self-hosted: yes — gates ran from this repo's own plumb, not an independent copy
- Agent cost: $0
- Agent time: 0s

## Spec

## Problem

Three silent defaults, all found by using the tool rather than testing it.

The planner split tests into their own task. roles/planner.md tells it to keep
each task inside diff_budget_lines but never says test lines are exempt from
that budget, so it reasoned about a constraint that does not apply. The result
would have merged an API and its storage layer through G2, G2.5 and G3 with no
tests, leaving "tests define done" unenforceable for that task, and the tests
arriving later as a diff reviewed against already-merged code.

The spec critic passed a spec that left the storage key, the wire format, the
permitted enum values and the error status codes for a downstream agent to
invent. Those are product decisions, and they reach merge having passed no gate
that was looking at them: G0 never saw them, and the reviewer checks the diff
against a spec that is silent.

plumb never says which adapter it is running. The usage text's one line for it
printed the literal string "$PLUMB_ADAPTER", because the heredoc is quoted, and
no phase announced it either — the only way to find out is the file extension
of a transcript, afterwards. On 2026-08-11 this cost an hour twice: a critique
believed to be running on kiro ran on claude, and an implementer failure was
diagnosed as a sandbox auth problem before turning out to be another claude run
in a shell where PLUMB_ADAPTER was unset.

## Proposal

roles/planner.md states that the budget counts added product lines only, that
test volume is therefore never a reason to split, and that tests are never
their own task.

roles/spec-critic.md names decisions-left-to-a-downstream-agent as a thing to
attack under Ambiguity, with the argument for why it matters and the
instruction to ask for the decision rather than more description.

The usage text resolves the adapter, saying so explicitly when it is the unset
default. require_adapter prints the adapter before every agent phase, so it is
stated once per run, before anything spends money or writes to the tree.

Not changed: which adapter is the default, how it is selected, or anything
about the gates.

## Acceptance Criteria

- [ ] roles/planner.md states tests are exempt from diff_budget_lines and are
      never a separate task.
- [ ] roles/spec-critic.md lists decisions left for a downstream agent to
      invent as something to attack.
- [ ] `plumb` with no arguments prints the adapter's resolved name and never
      the literal string "$PLUMB_ADAPTER".
- [ ] With PLUMB_ADAPTER unset, both the usage text and the per-run line say it
      is the default and name the variable.
- [ ] Every agent phase prints the adapter before the adapter is invoked.
- [ ] Tests cover each of the three output behaviours above.
- [ ] make lint and make test pass at or below their .plumb.toml baselines.

## Out of scope

- Whether the two role changes actually change agent behaviour. They are
  prose injected into a prompt; no test can assert it. The check is running
  `plumb plan` on the feedback spec and seeing the test split disappear.
- agent_timeout_secs defaulting to an hour.
- G2 and the progress reporter printing nothing while a command runs.
- The piped-`run` stale RC/OUT flaw in tests/test-cli.sh.
