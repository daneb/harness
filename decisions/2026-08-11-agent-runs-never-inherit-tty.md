# Decision record — agent-runs-never-inherit-tty

- Date: 2026-08-11
- Pipeline: fix
- Review: VERDICT: (no review)
- Approved: 2026-08-11 19:21:01 by danebalia
- Approved because: It only impacts model run
- Gates: g0 g1 g2.5 g2 g3 
- Diff: 6 files changed, 122 insertions(+), 6 deletions(-)
- Self-hosted: yes — gates ran from this repo's own plumb, not an independent copy
- Agent cost: $0
- Agent time: 0s

## Spec

## Problem

Every agent run is launched under `set -m`, so it lands in its own process
group, but only stdout and stderr are redirected — stdin stays attached to the
terminal. A background process group that touches the controlling terminal is
sent SIGTTIN/SIGTTOU by the kernel and stopped. kiro-cli touches the terminal
at startup, so on a work repo `plumb critique` froze after 0.21s of CPU with an
empty transcript, an empty .err file and no exit: 42 minutes elapsed, nothing
written, and nothing would have happened until agent_deadline fired at the
one-hour default. From the outside it is indistinguishable from a slow agent.
The same defect is in both adapters.

Separately, and found while chasing it: plumb sends no model at all for the
planner, implementer, spec-critic and spec-splitter roles, so the CLI's account
default decides — the largest model available, for every spec critique, on a
metered work account. Only the reviewer could be pinned, via reviewer_model,
and even that was half-wired: the kiro config writer emitted a model key for
the reviewer role alone, so any wider setting would have been discarded. There
was no config key for it, and setting an invented one did nothing and said
nothing, because cfg reads only the keys the code asks for.

This spec bundles two intents. They are separable, and are together because
both are ways plumb runs an agent wrongly and reports nothing.

## Proposal

Agent runs read from /dev/null in both adapters, so a CLI that reaches for the
terminal gets EOF and either proceeds or fails immediately with something
readable, instead of being stopped by the kernel and waiting an hour.

A new agent_model config key sets the model for every role. reviewer_model
still overrides it for the reviewer, because a different model there is the
point of cross-model review. Empty leaves today's behaviour untouched — no
model sent, CLI default applies. The kiro config writer emits the model for
whichever role it was given rather than for the reviewer only.

plumb doctor lists config keys plumb does not read, so a typo'd or invented key
announces itself instead of sitting inert. The scan is section-blind because
cfg is: a key works wherever it appears in the file. Generated [baseline]
entries are skipped by their <check>_lines shape.

Not changed: the one-hour agent_timeout_secs default, the progress reporter's
silence while an agent works, or anything about which gates run.

## Acceptance Criteria

- [ ] Both adapters launch the agent with stdin redirected from /dev/null.
- [ ] A test hands each adapter a live stdin carrying data and asserts the
      agent process saw EOF, not the data.
- [ ] With agent_model set, every generated kiro role config carries that model.
- [ ] With both set, the reviewer's config carries reviewer_model and the other
      roles carry agent_model.
- [ ] With neither set, no model key is written and no --model flag is passed.
- [ ] plumb doctor warns, naming each key, when .plumb.toml holds a key plumb
      does not read.
- [ ] plumb doctor does not warn for known keys or for [baseline] entries.
- [ ] make lint and make test pass at or below their .plumb.toml baselines.

## Out of scope

- The one-hour agent_timeout_secs default, which is what turned a wedge into a
  40-minute wait. Worth revisiting, separately.
- G2 and the progress reporter printing nothing while a command runs.
- `plumb` usage printing the literal `$PLUMB_ADAPTER` instead of its value.
- The piped-`run` stale RC/OUT flaw in tests/test-cli.sh, which makes the adopt
  test assert a previous test's exit status.
- Whether the surface cap in §4.0a moves or a config key retires, now that
  agent_model is the ninth.
