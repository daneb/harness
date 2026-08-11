#!/usr/bin/env bash
# G3 — Human gate: you read the diff. Never automated.
# Usage: g3-human.sh <task_dir> <repo_root>
set -euo pipefail
source "$(cd "$(dirname "$0")/.." && pwd)/lib/common.sh"

td="${1:?usage: g3-human.sh <task_dir> <repo_root>}"
root="${2:?usage: g3-human.sh <task_dir> <repo_root>}"

# Human review is the LAST gate: refuse to spend the human's attention — or
# collect an approval — while any machine gate is still red.
for g in g0 g1 g2 g2.5; do
  [ -f "$td/report/$g.pass" ] \
    || die "G3: gate $g has not passed — human review comes after the machine gates, in order"
done

[ -t 0 ] || die "G3: requires an interactive terminal — human review is never automated"

untracked=$(git -C "$root" ls-files --others --exclude-standard | sed -e 's/^"//' -e 's/"$//' | grep -vE '^(\.tasks/|decisions/)' || true)
{
  echo "── Changed files ──────────────────────────────────────"
  git -C "$root" status --short
  echo "── Diff ───────────────────────────────────────────────"
  git -C "$root" diff HEAD --color=always
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    printf '\n── New file: %s ──\n' "$f"
    sed 's/^/    /' "$root/$f"
  done <<EOF
$untracked
EOF
} | ${PAGER:-less -R}

# Human decision is the ground-truth label for reviewer calibration. The reason
# rides with it: `reason_len` is the habituation signal (a shrinking reason is
# the cheapest evidence that reading has stopped and clicking has started), and
# the text is what a future reader gets when they ask why this was let through.
emit_decision() {
  local why="${2:-}" esc
  esc=$(printf '%s' "$why" | tr -d '\\"' | tr '\t' ' ')
  printf '{"ts":"%s","phase":"human-decision","decision":"%s","reason":"%s","reason_len":%d}\n' \
    "$(date +%Y-%m-%dT%H:%M:%S)" "$1" "$esc" "${#why}" >> "$td/report/events.jsonl"
}

printf "Approve this diff for merge? [y/N] "
read -r ans
mkdir -p "$td/report"
case "$ans" in
  y|Y|yes)
    # An approval is the one judgement in this system with no machine behind
    # it, and until now it recorded a timestamp and a username. A reason is
    # required, not offered: "empty to skip" on the approve path would be
    # skipped every time by exactly the habituated reviewer this is here to
    # catch. Rejection keeps its skip — a rejected change is not being merged,
    # so nothing is lost to the record if the reason goes unwritten.
    why=""
    while [ -z "$why" ]; do
      printf "Why is this safe to merge? (one line — what you checked) "
      read -r why || die "G3: no reason given — not approved"
    done
    printf '%s\n' "$why" > "$td/report/g3-reason"
    emit_decision approve "$why"
    echo "$(date '+%Y-%m-%d %H:%M:%S') by ${USER:-unknown}" > "$td/report/g3-approved"
    echo "G3: approved by human" ;;
  *)
    printf "Why? (one line, fed to the next implementer run; empty to skip) "
    read -r why
    if [ -n "$why" ]; then
      printf '%s — %s\n' "$(date '+%Y-%m-%d %H:%M')" "$why" >> "$td/report/g3-feedback.md"
    fi
    emit_decision reject "$why"
    die "G3: not approved" ;;
esac
