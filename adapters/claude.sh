#!/usr/bin/env bash
# Claude Code adapter. Contract: <role> <task_dir> <workdir> → artifacts + report.
#   planner     → writes <task_dir>/PLAN.md
#   implementer → edits workdir, log in report/implement.log
#   reviewer    → writes report/review.md (fresh context, read-only, cross-model)
# Every run captures the full agent event stream to report/<role>-transcript.jsonl
# and appends usage/cost to report/events.jsonl. Plumb emits; it never serves.
set -euo pipefail
source "$(cd "$(dirname "$0")/.." && pwd)/lib/common.sh"

role="${1:?usage: claude.sh <planner|implementer|reviewer> <task_dir> <workdir>}"
td="${2:?}"; wd="${3:?}"
sys="$PLUMB_HOME/roles/$role.md"
[ -f "$sys" ] || die "unknown role: $role"
command -v claude >/dev/null 2>&1 || die "claude CLI not found on PATH"
mkdir -p "$td/report"

readonly_tools="Read,Grep,Glob,LS,Bash(rg:*),Bash(ls:*),Bash(git diff:*),Bash(git status:*),Bash(git log:*)"

# Cross-task context for the roles that set direction (planner, spec-critic):
# the human's DIRECTION.md and the decision records of previously merged tasks.
crosstask=""
[ -f "$wd/DIRECTION.md" ] && crosstask=" The repo's direction and sequencing intent is DIRECTION.md — read it and stay within it."
[ -n "$(find "$wd/decisions" -name '*.md' -print -quit 2>/dev/null)" ] \
  && crosstask="$crosstask Decision records of previously merged tasks are in decisions/ — respect settled decisions instead of reopening them."

# Runs claude with $prompt/$sys, saves the stream transcript, emits the usage
# event, prints the agent's final result text on stdout.
sub="${PLUMB_SUBTASK:-}"   # which task of a multi-task plan

# agent_model, if set, applies to every role. The reviewer case below overrides
# it with reviewer_model where that is set — same precedence as the kiro adapter.
amargs=()
[ -n "${PLUMB_AGENT_MODEL:-}" ] && amargs=(--model "$PLUMB_AGENT_MODEL")

run_role() {
  local tsf="$td/report/$role${sub:+-$sub}-transcript.jsonl" rc=0 pid
  # claude reports its own failures (billing, auth, API errors) as JSON on
  # STDOUT — which is $tsf. Letting set -e abort on its exit status here would
  # strand the reason in a transcript nobody reads and leave the caller's
  # redirect holding a zero-byte artifact with no explanation. Swallow the
  # status; stream_result.py is the single interpreter of the transcript and
  # the single place that turns a failed run into a human message.
  # Backgrounded so the run can be watched and bounded — everything the agent
  # emits lands in $tsf, so silence here is otherwise indistinguishable from
  # a wedge (and a wedged implementer has cost a full hour before now).
  set -m   # own process group, so the watchdog can signal the CLI, not just us
  # stdin is /dev/null for the same reason as adapters/kiro.sh: `set -m` puts
  # this child in its own process group, and a background process group that
  # touches the controlling terminal is stopped by SIGTTIN/SIGTTOU. An agent
  # run is never interactive, so there is nothing to inherit and everything to
  # lose by inheriting it.
  (cd "$wd" && claude -p "$prompt" \
      --append-system-prompt "$(cat "$sys")" \
      --output-format stream-json --verbose \
      ${amargs[@]+"${amargs[@]}"} "$@") < /dev/null > "$tsf" &
  pid=$!
  set +m
  agent_trap_interrupt "$pid"
  agent_watch "$pid" "$tsf" "$role${sub:+ [$sub]}"
  agent_deadline "$pid" "$(cfg "$(repo_root "$wd")" agent_timeout_secs 3600)"
  wait "$pid" || rc=$?
  agent_unwatch; agent_untrap
  PLUMB_AGENT_RC="$rc" python3 "$PLUMB_HOME/lib/stream_result.py" \
    "$tsf" "$td/report/events.jsonl" "$role"
}

case "$role" in
  spec-splitter)
    info "spec splitter (fresh context, read-only) → report/spec-split.md"
    prompt="Partition the spec at $td/SPEC.md into independently shippable \
specs per your role's rules — reorganize only, never add intent. Print ONLY \
the marker-delimited spec blocks; your stdout is saved verbatim."
    run_role --allowedTools "$readonly_tools" > "$td/report/spec-split.md"
    ;;
  spec-critic)
    info "spec critic (fresh context, read-only) → report/spec-review.md"
    prompt="Critique the draft specification at $td/SPEC.md before human \
approval. Survey this repository to check the spec against reality. Print ONLY \
the critique in your role's format, ending with an ASSESSMENT line — your \
stdout is saved verbatim as $td/report/spec-review.md.$crosstask"
    prompt="$prompt This spec's stakes are ${PLUMB_CRITIQUE_STAKES:-normal} — \
apply your role's stakes calibration for that level."
    [ -f "$td/report/spec-review.prev.md" ] && prompt="$prompt This is a \
re-critique: your prior critique is at $td/report/spec-review.prev.md and the \
human has revised the spec since — apply your role's re-critique rule."
    run_role --allowedTools "$readonly_tools" > "$td/report/spec-review.md"
    info "wrote $td/report/spec-review.md"
    ;;
  planner)
    info "planner (fresh context, read-only) → PLAN.md"
    prompt="Read $td/SPEC.md, survey this repository, and produce the PLAN.md \
content for this task. Print ONLY the plan markdown in the exact format your \
role defines — your stdout is saved verbatim as $td/PLAN.md.$crosstask"
    run_role --allowedTools "$readonly_tools" > "$td/PLAN.md"
    info "wrote $td/PLAN.md"
    ;;
  implementer)
    info "implementer (write access, scoped by G2) → working tree"
    sandbox_args=()
    sb="$(sandbox_status)"
    if [ "$sb" = "enabled" ]; then
      sandbox_args=(--settings "$(sandbox_settings_json "${PLUMB_SANDBOX_DOMAINS:-}" "${PLUMB_SANDBOX_EXCLUDED:-}")")
      info "sandbox: enabled — writes confined to $wd, network denied outside declared allowlist"
    else
      info "sandbox: $sb — implementer runs unconfined this run (plumb doctor explains why)"
    fi
    prompt="Implement the task defined in $td/SPEC.md according to $td/PLAN.md. \
Your working directory ($wd) is the repository checkout — write EVERY file \
there, relative to it. NEVER write to an absolute path or a sibling directory; \
that corrupts the isolated worktree. \
Touch only files within your task's declared Scope. Run this repo's own \
lint/tests before finishing. Leave all changes uncommitted."
    [ -n "${PLUMB_SANDBOX_BLOCKED:-}" ] && prompt="$prompt These of this repo's \
own checks CANNOT run inside your sandbox: ${PLUMB_SANDBOX_BLOCKED}G2 runs them \
outside it immediately after you finish. Do NOT attempt them, do NOT retry them \
with different flags, environment variables or timeouts — every such attempt \
stalls until it times out and buys nothing."
    [ -n "${PLUMB_G2_RETRY:-}" ] && prompt="$prompt A previous attempt FAILED \
gate G2. Its full output — including this repo's own lint/typecheck/test \
results — is $td/report/g2.log. Read it FIRST and fix exactly what failed; \
those failures are the definition of what is wrong right now."
    [ -f "$td/report/g3-feedback.md" ] && prompt="$prompt A previous attempt was \
rejected by the human reviewer; read $td/report/g3-feedback.md and address it."
    [ -f "$td/report/review.md" ] && prompt="$prompt Prior reviewer findings are \
in $td/report/review.md."
    [ -n "$sub" ] && prompt="$prompt You are implementing ONLY the task \
'## Task: $sub' from $td/PLAN.md. The plan's tasks run in order in this one \
tree, so earlier tasks' work is already here and later ones will build on \
yours — never touch files outside task '$sub'-s declared Scope."
    run_role --permission-mode acceptEdits ${sandbox_args[@]+"${sandbox_args[@]}"} | tee "$td/report/implement${sub:+-$sub}.log"
    ;;
  reviewer)
    model="${PLUMB_REVIEWER_MODEL:-}"   # set by bin/plumb from reviewer_model config
    margs=()
    [ -n "$model" ] && margs=(--model "$model")
    info "reviewer (fresh context, read-only${model:+, model=$model}) → report/review.md"
    prompt="Review the diff at $td/report/diff.patch (untracked files are \
listed at its end — read their content at those paths) against $td/SPEC.md \
and $td/PLAN.md. Gate G2 already executed the repo's lint/typecheck/tests; \
its output including test results is $td/report/g2.log — verify test \
substance, not execution. You did not write this code. Print ONLY the review \
in your role's format, ending with a VERDICT line — your stdout is saved \
verbatim as $td/report/review.md."
    run_role --allowedTools "$readonly_tools" ${margs[@]+"${margs[@]}"} > "$td/report/review.md"
    info "wrote $td/report/review.md"
    ;;
  *)
    die "unknown role: $role"
    ;;
esac
