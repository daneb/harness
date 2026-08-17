#!/usr/bin/env bash
# G2 — Diff gate: repo's own lint/typecheck/tests don't regress past their
# recorded baseline; diff-size budget respected; no files touched outside
# declared scope. REFUSES to run (exit 2) if the repo has no lint/type/test
# config, or a discovered check has no recorded baseline (PLUMBLINE-PLAN.md P8).
# Usage: g2-diff.sh <task_dir> <repo_root>
set -euo pipefail
source "$(cd "$(dirname "$0")/.." && pwd)/lib/common.sh"

td="${1:?usage: g2-diff.sh <task_dir> <repo_root>}"
root="${2:?usage: g2-diff.sh <task_dir> <repo_root>}"
plan="$td/PLAN.md"

[ -f "$plan" ] || die "G2: $plan not found"
git -C "$root" rev-parse HEAD >/dev/null 2>&1 || die "G2: repo has no commits to diff against"
echo "G2: task '$(basename "$td")' — scope from its PLAN.md"

# Config reads from the metadata root ($td/../..): with worktrees, $root is
# the task's sandbox and its checked-out .plumb.toml may lag the real one.
mroot="$(cd "$td/../.." && pwd)"

# --- The repo's own quality bar (lib/common.sh). No default toolchain, ever. ---
checks=$(discover_checks "$root" | awk '!seen[$0]++')
if [ -z "$checks" ]; then
  echo "G2: REFUSED — this repo declares no lint/typecheck/test configuration." >&2
  echo "G2: plumb never supplies a default toolchain. Add one, then retry." >&2
  exit 2
fi

# --- Baseline ratchet (PLUMBLINE-PLAN.md P8): checks run in "must not
# --- regress" mode, not "must exit 0" mode — a repo may already carry known
# --- violations; G2 blocks new ones, never the ones it inherited. Absence of
# --- a baseline is a config problem (exit 2, same class as "no toolchain"),
# --- not a check failure (exit 1).
missing=""
while IFS= read -r c; do
  [ -n "$c" ] || continue
  key=$(sanitize_check_key "$c")
  [ -n "$(cfg "$mroot" "${key}_lines" "")" ] || missing="$missing$c
"
done <<EOF
$checks
EOF
if [ -n "$missing" ]; then
  echo "G2: REFUSED — no recorded baseline for:" >&2
  printf '%s' "$missing" | sed 's/^/G2:   /' >&2
  echo "G2: plumb never assumes a starting point for your checks. Run 'plumb init' to record one, commit it, then retry." >&2
  exit 2
fi

# An attempted baseline increase inside THIS uncommitted change is refused —
# the ratchet only loosens as a reviewable commit of its own, never smuggled
# in alongside unrelated work.
relcfg=".plumb.toml"; [ -f "$mroot/.plumb.toml" ] || relcfg=".harness.toml"
committed=$(git -C "$mroot" show "HEAD:$relcfg" 2>/dev/null || true)
if [ -n "$committed" ]; then
  widened=$(python3 -c "
import re, sys
def parse(text):
    out = {}
    for line in text.splitlines():
        m = re.match(r'\s*([A-Za-z0-9_]+)\s*=\s*([0-9.]+)', line)
        if m: out[m.group(1)] = float(m.group(2))
    return out
old, new = parse(sys.argv[1]), parse(sys.argv[2])
for k, nv in new.items():
    if k not in old: continue
    ov = old[k]
    if k.endswith('_lines') and nv > ov:
        print('%s: %.6g -> %.6g (violations may only decrease)' % (k, ov, nv))
    elif k.endswith('_coverage') and nv < ov:
        print('%s: %.6g%% -> %.6g%% (coverage may only increase)' % (k, ov, nv))
" "$committed" "$(cat "$mroot/$relcfg")")
  if [ -n "$widened" ]; then
    echo "G2: REFUSED — baseline widened in this uncommitted change:" >&2
    printf '%s\n' "$widened" | sed 's/^/G2:   /' >&2
    echo "G2: a looser ratchet is only ever a reviewable commit on its own — revert the value, or commit it separately with a reason." >&2
    exit 2
  fi
fi

# --- Scope check: changed files must be within the plan's declared scope. ---
scope=$(plan_list "$plan" scope | sed -e 's/ (new)$//')
# Porcelain quotes paths containing spaces; renames show "old -> new".
changed=$(git -C "$root" status --porcelain -uall \
          | sed -e 's/^..[[:space:]]*//' -e 's/.* -> //' -e 's/^"//' -e 's/"$//' \
          | grep -vE '^(\.tasks/|decisions/|\.plumb\.toml$|\.harness\.toml$)' || true)

# Nothing to gate is not a pass — a task that changed nothing means the work
# is elsewhere (committed, or in another tree), not that it's clean.
if [ -z "$changed" ]; then
  echo "G2: no changes to gate for task '$(basename "$td")' — this tree has nothing uncommitted." >&2
  echo "G2: the work may be committed, or in another tree (split-brain). Check: git worktree list; plumb diff $(basename "$td")." >&2
  exit 1
fi
# in_scope <file>: exact entry match, or under a directory entry (trailing /)
in_scope() {
  echo "$scope" | grep -qxF "$1" && return 0
  local e
  while IFS= read -r e; do
    case "$e" in
      */) case "$1" in "$e"*) return 0 ;; esac ;;
    esac
  done <<SCOPE
$scope
SCOPE
  return 1
}

# log_files <log> — repo-relative paths a check's output names, deduped. Used to
# answer the question a 500-line linter dump does not: how much of this is mine?
log_files() {
  python3 - "$1" "$root" <<'LOGFILES' 2>/dev/null || true
import re, sys
log, root = sys.argv[1], sys.argv[2].rstrip('/') + '/'
seen = set()
for line in open(log, errors='replace'):
    for m in re.finditer(re.escape(root) + r'([^\s:()\[\]",]+)', line):
        seen.add(m.group(1))
print('\n'.join(sorted(seen)))
LOGFILES
}

fail=0; viols=""
while IFS= read -r f; do
  [ -n "$f" ] || continue
  if in_scope "$f"; then continue; fi
  m=$(lockfile_manifest "$f")
  if [ -n "$m" ]; then
    if in_scope "$m"; then continue; fi
    echo "G2: lockfile $f changed but its manifest $m is not in scope (dependency drift?)" >&2
  else
    echo "G2: file changed outside declared scope: $f" >&2
    viols="$viols$f
"
  fi
  fail=1
done <<EOF
$changed
EOF
if [ "$fail" -ne 0 ]; then
  printf '%s' "$viols" | awk -F/ 'NF>1 { c[$1"/"]++; n++ } END {
    for (k in c) if (c[k] >= 10 && 2*c[k] >= n)
      printf "G2: %d of %d out-of-scope files sit under %s — if this task owns that directory, one entry covers them: - %s\n", c[k], n, k, k
  }' >&2
  die "G2: scope violation (task $(basename "$td") — is this the task that owns these changes?)"
fi

# --- Diff budget: added+removed product lines (tracked) + new untracked files.
# --- Test files and doc files (*.md) are exempt — the cap must never reward
# --- skipping tests, and must never treat a markdown edit as code to review.
budget=$(cfg "$mroot" diff_budget_lines 400)
# Budget counts ADDED product lines: tests and docs are exempt (never
# discourage tests; never count prose as code) and deletions are free
# (deletion is a first-class operation).
read -r lines tlines doclines dellines <<EOF
$(diff_adds "$root")
EOF
[ "$lines" -le "$budget" ] || die "G2: diff adds $lines product lines (budget $budget; $tlines test lines exempt, $doclines doc lines exempt, $dellines deletions free).
G2: One feature? Raise diff_budget_lines in .plumb.toml, committed with a reason. Several? Split. (PHILOSOPHY.md, field guide)"
echo "G2: diff $lines/$budget added product lines ($tlines test lines exempt, $doclines doc lines exempt, $dellines deleted free), all changes in scope"

# --- Run the repo's own checks against their recorded baseline. Exit code
# --- alone no longer decides pass/fail: a check that already fails at
# --- baseline stays tolerated as long as it hasn't gotten worse.
info "G2: commands below are discovered from this repo's own manifests — to change one, change the script it names (specs instruct agents; manifests instruct gates)"
fail=0
failed=""
while IFS= read -r c; do
  [ -n "$c" ] || continue
  info "G2 check: $c"
  key=$(sanitize_check_key "$c")
  clog="$td/report/g2-check-$key.log"
  rc=0
  (cd "$root" && eval "$c") > "$clog" 2>&1 || rc=$?
  read -r clines ccov <<EOF2
$(check_metrics "$clog")
EOF2
  base_lines=$(cfg "$mroot" "${key}_lines" "")
  # Only a regression prints its output. A baselined check can be hundreds of
  # lines of already-accepted violations, and dumping those alongside the one
  # check that failed buries the answer — the failure is what you came for.
  # Every check's full output stays on disk either way.
  if [ "$rc" -eq 0 ]; then
    echo "G2: $c — passed"
  elif [ "$clines" -gt "$base_lines" ]; then
    # A regression is always a non-zero exit (rc -eq 0 short-circuits above), so
    # lead with that. Dumping the whole log buries the cause: a .NET build
    # failure once arrived under 500 lines of unrelated whitespace violations
    # (PLUMBLINE-PLAN.md 1.5.4).
    if [ "$clines" -gt 60 ]; then
      head -25 "$clog"
      echo "   … $((clines - 50)) lines omitted — full output: $clog"
      tail -25 "$clog"
    else
      cat "$clog"
    fi
    echo "G2: $c — regressed (exit $rc; $clines lines of output, baseline $base_lines)" >&2
    # Whose failure is it? The Scope is already parsed, so saying how much of
    # the output names files this task never declared turns "read 500 lines"
    # into one sentence (PLUMBLINE-PLAN.md 1.5.5).
    nin=0; nout=0
    while IFS= read -r rf; do
      [ -n "$rf" ] || continue
      if in_scope "$rf"; then nin=$((nin + 1)); else nout=$((nout + 1)); fi
    done <<SCOPESPLIT
$(log_files "$clog")
SCOPESPLIT
    [ "$nout" -eq 0 ] || echo "G2: $nout of $((nin + nout)) files named in that output are outside this task's declared Scope — pre-existing there, not introduced by this change" >&2
    fail=1; failed="$failed
  $c"
  else
    echo "G2: $c — within baseline ($clines/$base_lines lines; exit $rc tolerated, no new violations — report/$(basename "$clog"))"
  fi
  if [ -n "$ccov" ]; then
    base_cov=$(cfg "$mroot" "${key}_coverage" "")
    if [ -n "$base_cov" ] && [ "$(python3 -c "import sys; print(1 if float(sys.argv[1]) < float(sys.argv[2]) else 0)" "$ccov" "$base_cov")" -eq 1 ]; then
      echo "G2: $c — coverage dropped ($ccov%, baseline $base_cov%)" >&2
      fail=1; failed="$failed
  $c (coverage)"
    fi
  fi
done <<EOF
$checks
EOF
[ "$fail" -eq 0 ] || die "G2: regressed past baseline:$failed"

echo "G2: all repo checks at or better than baseline"
