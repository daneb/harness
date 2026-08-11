# Decision record — cross-machine

- Date: 2026-08-11
- Pipeline: fix
- Review: VERDICT: (no review)
- Approved: 2026-08-11 12:54:20 by danebalia
- Approved because: Simple change for safer telemetry
- Gates: g0 g1 g2.5 g2 g3 
- Diff: 2 files changed, 70 insertions(+), 2 deletions(-)
- Self-hosted: yes — gates ran from this repo's own plumb, not an independent copy
- Agent cost: $0
- Agent time: 0s

## Spec

## Problem

Plumb is used on two machines: this one and a work laptop whose repos belong
to an employer. Phases 2 and 3 need one series across all of it — G3
durations, verdicts, approval rate, costs — but `stats` and `calibrate` only
read the repo you're standing in, and the only thing that leaves a repo today
is the vault writeback, which copies the decision record whole. That record
embeds the full spec and the approval reason, so the one existing route out
of a work repo is the one route that must not be used. Separately, G3 writes
the approval reason into events.jsonl unescaped, so a reason containing a
quote produces invalid JSON and breaks the tools that read it.

## Proposal

PLUMB_VAULT_MODE=telemetry makes the writeback carry numbers without prose:
the record's metadata lines only, no spec body, no approval reason, plus a
copy of events.jsonl with the reason field stripped and reason_len kept. The
default stays full, so existing behaviour is unchanged. G3 escapes the reason
before writing JSON. Task names still travel, deliberately — without them the
series cannot be read. No new config key; the switch is an env var beside
PLUMB_VAULT.

## Acceptance Criteria

- [ ] PLUMB_VAULT_MODE unset behaves exactly as today (a test asserts the full record still lands)
- [ ] in telemetry, the vault file contains no line from the spec body and no approval reason
- [ ] in telemetry, events.jsonl is copied with reason absent and reason_len present
- [ ] a reason containing " and \ produces valid JSON that python3 -m json.tool parses
- [ ] stats runs clean over a vault folder holding copies from two repos
