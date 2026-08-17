# shellcheck shell=bash
# CLI behaviors: sequencing enforcement, scaffolding, calibration, merge writeback.

t "init scaffolds layout with CLAUDE.md symlink"
mkrepo
ok plumb init
hasfile .tasks; hasfile decisions; hasfile AGENTS.md; hasfile DIRECTION.md; hasfile .plumb.toml
if [ -L CLAUDE.md ]; then pass; else fail "CLAUDE.md is not a symlink"; fi

t "init records a baseline for this repo's discovered checks (P8)"
mkrepo notool   # no .plumb.toml at all yet — isolates init's own baseline logic
printf 'lint:\n\t@echo lint ok\ntest:\n\t@echo tests ok\n' > Makefile
git add -A; git commit -qm mk
ok plumb init
filehas .plumb.toml "\[baseline\]"
filehas .plumb.toml "make_lint_lines = 1"
filehas .plumb.toml "make_test_lines = 1"
has "baseline: make lint"; has "baseline: make test"

t "init adds a baseline entry for a newly discovered check, leaves existing ones untouched"
mkrepo   # mkrepo's own fixture already baselines make_lint/make_test
echo '{"name":"r","scripts":{"typecheck":"echo tc ok"}}' > package.json
git add -A; git commit -qm addcheck
ok plumb init
filehas .plumb.toml "make_lint_lines = 1"                    # untouched
filehas .plumb.toml "npm_run_typecheck_lines = [0-9]"        # newly recorded (npm's own banner adds noise; exact count is npm-version-dependent)
run cat .plumb.toml; if [ "$(printf '%s' "$OUT" | grep -c '^\[baseline\]')" -eq 1 ]; then pass; else fail "duplicate [baseline] header on re-init: $OUT"; fi

t "init is a no-op on baseline when every discovered check is already recorded"
mkrepo
run plumb init
if printf '%s' "$OUT" | grep -q "baseline:"; then fail "re-init re-recorded an already-baselined check: $OUT"; else pass; fi
filehas .plumb.toml "make_lint_lines = 1"; filehas .plumb.toml "make_test_lines = 1"

t "re-running init on a fully-configured repo says so, instead of repeating the fresh-init message"
mkrepo notool
printf 'lint:\n\t@echo lint ok\ntest:\n\t@echo tests ok\n' > Makefile
git add -A; git commit -qm mk
ok plumb init                       # first run: genuinely creates scaffolding + baseline
run plumb init                      # second run: everything already exists
has "already initialized"; has "2 check(s) already baselined"
if printf '%s' "$OUT" | grep -qE "^==> initialized|commit this scaffolding"; then
  fail "re-init on an unchanged repo repeated the fresh-init message: $OUT"
else
  pass
fi

t "spec scaffolds and refuses overwrite"
mkrepo
ok plumb spec foo
filehas .tasks/foo/SPEC.md "SPEC — foo"
no plumb spec foo; has "already exists"

t "implement refuses when G1 has not passed"
mkrepo; mktask y
no plumb implement y; has "advances only through gates"

t "a task is found from inside a linked worktree (metadata canonical in main)"
mkrepo; mktask y
git -C . worktree add -q -b task/y "$TESTTMP/repo-worktrees/y" HEAD
OUT="$(cd "$TESTTMP/repo-worktrees/y" && plumb status y 2>&1)"; RC=$?
if [ "$RC" -eq 0 ]; then pass; else fail "status from worktree failed: $OUT"; fi
has "task: y"

t "a typo'd task name says 'no such task' and lists real ones"
mkrepo; mktask realtask
no plumb merge realtask-typo
has "no such task: 'realtask-typo'"; has "realtask"

t "gate command records pass markers and events"
mkrepo; mktask y
ok plumb gate g0 y
hasfile .tasks/y/report/g0.pass
filehas .tasks/y/report/events.jsonl '"phase":"gate:g0","result":"pass"'

t "a failing gate removes the pass marker"
mkrepo; mktask y
ok plumb gate g0 y
edit .tasks/y/SPEC.md "Status: approved" "Status: draft"
no plumb gate g0 y
if [ -f .tasks/y/report/g0.pass ]; then fail "stale g0.pass survived a failure"; else pass; fi

t "status shows gate progress"
mkrepo; mktask y; ok plumb gate g0 y
run plumb status y; has "g0"; has "pass"; has "pending"

t "diff shows the task's changes including untracked, from the task tree"
mkrepo; mktask y
printf 'changed line\n' >> src/app.sh
printf 'brand new\n' > src/newfile.ts
run plumb diff y                                  # captured (non-tty) → plain, no pager
has "changed line"; has "src/newfile.ts"
has "brand new"                                   # new files show their CONTENT, as G3 does
if printf '%s' "$OUT" | grep -q "$(printf '\033')"; then fail "raw escape codes in piped diff"; else pass; fi

t "require_adapter fails loud on a bad adapter value"
mkrepo; mktask y
PLUMB_ADAPTER=kiro-cli run plumb critique y
if [ "$RC" -ne 0 ]; then pass; else fail "bad adapter accepted"; fi
has "no such adapter"; has "claude kiro"

t "review hands the reviewer the diff and G2 log as files"
mkrepo; mktask y
touch .tasks/y/report/g2.pass
echo "changed" >> src/app.sh
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '%s' "$5" > "$KCAP"
printf '# Review\n\nVERDICT: pass\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KCAP="$TESTTMP/prompt.txt" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  run plumb review y
if [ "$RC" -eq 0 ]; then pass; else fail "review failed: $OUT"; fi
filehas .tasks/y/report/diff.patch "changed"
filehas "$TESTTMP/prompt.txt" "diff.patch"
filehas "$TESTTMP/prompt.txt" "g2.log"
filehas "$TESTTMP/prompt.txt" "Never prefix commands with cd"

t "reviewer_model naming an adapter fails loud, not three steps later"
mkrepo; mktask y
touch .tasks/y/report/g2.pass
printf 'reviewer_model = "kiro"\n' >> .plumb.toml
no plumb review y; has "names an adapter, not a model"

t "calibrate pairs verdicts with human decisions chronologically"
mkrepo
mkdir -p .tasks/t2/report .tasks/t3/report
cat > .tasks/t2/report/events.jsonl <<'EOF'
{"ts":"2026-07-01T10:00:00","phase":"review-verdict","verdict":"pass"}
{"ts":"2026-07-01T11:00:00","phase":"human-decision","decision":"reject"}
{"ts":"2026-07-02T10:00:00","phase":"review-verdict","verdict":"concerns"}
{"ts":"2026-07-02T11:00:00","phase":"human-decision","decision":"reject"}
{"ts":"2026-07-03T10:00:00","phase":"review-verdict","verdict":"pass"}
{"ts":"2026-07-03T11:00:00","phase":"human-decision","decision":"approve"}
EOF
cat > .tasks/t3/report/events.jsonl <<'EOF'
{"ts":"2026-07-04T10:00:00","phase":"review-verdict","verdict":"concerns"}
{"ts":"2026-07-04T11:00:00","phase":"human-decision","decision":"approve"}
{"ts":"2026-07-05T10:00:00","phase":"review-verdict","verdict":"blocking"}
EOF
run plumb calibrate
has "4 labeled pair"; has "TP 1"; has "FN 1"; has "TN 1"; has "FP 1"; has "1 verdict(s) unlabeled"

t "calibrate reports when no labels exist"
mkrepo
no plumb calibrate; has "no (verdict, human decision) pairs"

t "merge refuses when any gate is missing — g3 alone is not enough"
mkrepo; mktask y
touch .tasks/y/report/g3.pass
echo "2026-07-09 by test" > .tasks/y/report/g3-approved
no plumb merge y; has "g0 has not passed"

t "merge requires every gate and writes commit + decision record"
mkrepo; mktask y
no plumb merge y
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass .tasks/y/report/g2.pass \
      .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-07-09 by test" > .tasks/y/report/g3-approved
printf '# R\n\nVERDICT: pass\n' > .tasks/y/report/review.md
printf '{"ts":"t","phase":"implementer","cost_usd":1.25,"duration_ms":5}\n' > .tasks/y/report/events.jsonl
ok plumb merge y
run git log -1 --format=%s; has "task(y)"
run ls decisions; has "y.md"
filehas decisions/*-y.md "VERDICT: pass"
# shellcheck disable=SC2016  # literal \$ is grep-escaping, not expansion
filehas decisions/*-y.md 'Agent cost: \$1.25'

t "the record carries the approver's reason, and omits the line when there is none"
mkrepo; mktask y
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass .tasks/y/report/g2.pass \
      .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-07-09 by test" > .tasks/y/report/g3-approved
echo "checked the migration is reversible" > .tasks/y/report/g3-reason
ok plumb merge y
filehas decisions/*-y.md "Approved because: checked the migration is reversible"
mktask z                                   # no g3-reason: a record merged before G3 required one
touch .tasks/z/report/g0.pass .tasks/z/report/g1.pass .tasks/z/report/g2.pass \
      .tasks/z/report/g2.5.pass .tasks/z/report/g3.pass
echo "2026-07-09 by test" > .tasks/z/report/g3-approved
ok plumb merge z
run cat decisions/*-z.md
if printf '%s' "$OUT" | grep -q "Approved because:"; then fail "blank reason line emitted: $OUT"; else pass; fi

t "the record flags a self-hosted merge, and stays silent in any other repo"
mkrepo; mktask y
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass .tasks/y/report/g2.pass \
      .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-07-09 by test" > .tasks/y/report/g3-approved
ok plumb merge y
run cat decisions/*-y.md
if printf '%s' "$OUT" | grep -q "Self-hosted:"; then fail "self-hosted flag outside plumb's own repo: $OUT"; else pass; fi
# The positive case can't be staged in a fixture: bin/plumb derives PLUMB_HOME
# from its own path, so only a real plumb checkout satisfies it. Assert the
# condition is the same path compare `loc` uses (PLUMBLINE-PLAN.md §6.4 AC2)
# rather than a repo-name guess, which is the failure this would hide.
# shellcheck disable=SC2016  # the literal shell source is the thing being matched
if grep -q '\[ "\$root" = "\$PLUMB_HOME" \]' "$PROOT/bin/plumb"; then pass; else fail "self-hosted flag is not gated on the \$root = \$PLUMB_HOME path compare"; fi

t "PLUMB_VAULT_MODE=telemetry carries the numbers and leaves the prose"
mkrepo; mktask y
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass .tasks/y/report/g2.pass \
      .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-07-09 by test" > .tasks/y/report/g3-approved
printf 'checked the retry path by hand\n' > .tasks/y/report/g3-reason
printf '# R\n\nVERDICT: pass\n' > .tasks/y/report/review.md
printf '{"ts":"t","phase":"human-decision","decision":"approve","reason":"checked the retry path by hand","reason_len":29}\n' \
  > .tasks/y/report/events.jsonl
mkdir -p "$TESTTMP/vault"
PLUMB_VAULT="$TESTTMP/vault" PLUMB_VAULT_MODE=telemetry run plumb merge y
if [ "$RC" -eq 0 ]; then pass; else fail "telemetry merge failed: $OUT"; fi
V="$TESTTMP/vault/plumb/repo"
filehas "$V/"*-y.md "Pipeline:"                                    # metadata kept
filehas "$V/"*-y.md "VERDICT: pass"                                # verdict kept
run cat "$V/"*-y.md
if printf '%s' "$OUT" | grep -q "## Spec"; then fail "spec body reached the vault: $OUT"; else pass; fi
if printf '%s' "$OUT" | grep -q "checked the retry path"; then fail "approval reason reached the vault"; else pass; fi
hasfile "$V/y.events.jsonl"                                        # series copied
filehas "$V/y.events.jsonl" '"reason_len":29'                      # signal kept
run cat "$V/y.events.jsonl"
if printf '%s' "$OUT" | grep -q '"reason"'; then fail "reason field survived in telemetry events"; else pass; fi
run python3 -c "import json,sys; [json.loads(l) for l in open(sys.argv[1]) if l.strip()]" "$V/y.events.jsonl"
if [ "$RC" -eq 0 ]; then pass; else fail "telemetry events.jsonl is not valid JSON: $OUT"; fi
# the in-repo record stays whole — only the copy is redacted
filehas decisions/*-y.md "## Spec"
filehas decisions/*-y.md "checked the retry path by hand"

t "an unknown PLUMB_VAULT_MODE fails loud"
mkrepo; mktask y
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass .tasks/y/report/g2.pass \
      .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-07-09 by test" > .tasks/y/report/g3-approved
mkdir -p "$TESTTMP/vault"
PLUMB_VAULT="$TESTTMP/vault" PLUMB_VAULT_MODE=partial no plumb merge y
has "no such mode 'partial'"

t "merge writes the record to PLUMB_VAULT when configured"
mkrepo; mktask y
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass .tasks/y/report/g2.pass \
      .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-07-09 by test" > .tasks/y/report/g3-approved
printf '# R\n\nVERDICT: pass\n' > .tasks/y/report/review.md
mkdir -p "$TESTTMP/vault"
PLUMB_VAULT="$TESTTMP/vault" run plumb merge y
if [ "$RC" -eq 0 ]; then pass; else fail "merge with vault failed: $OUT"; fi
filehas "$TESTTMP/vault/plumb/repo/"*-y.md "tags: \[plumb, decision-record\]"
filehas "$TESTTMP/vault/plumb/repo/"*-y.md "VERDICT: pass"
filehas "$TESTTMP/vault/plumb/repo/"*-y.md '\[\[repo\]\]'          # hub link
hasfile "$TESTTMP/vault/plumb/repo/repo.md"                        # hub note created
filehas "$TESTTMP/vault/plumb/repo/"*-y.md "## Spec"               # default mode is unredacted
if [ -e "$TESTTMP/vault/plumb/repo/y.events.jsonl" ]; then fail "default mode copied telemetry"; else pass; fi
# a second merged task chains to the previous record
mktask z
touch .tasks/z/report/g0.pass .tasks/z/report/g1.pass .tasks/z/report/g2.pass \
      .tasks/z/report/g2.5.pass .tasks/z/report/g3.pass
echo "2026-07-09 by test" > .tasks/z/report/g3-approved
printf '# R\n\nVERDICT: pass\n' > .tasks/z/report/review.md
PLUMB_VAULT="$TESTTMP/vault" run plumb merge z
if [ "$RC" -eq 0 ]; then pass; else fail "second merge failed: $OUT"; fi
filehas "$TESTTMP/vault/plumb/repo/"*-z.md 'previous: \[\['

t "merge with a bogus vault path warns but still merges"
mkrepo; mktask y
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass .tasks/y/report/g2.pass \
      .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-07-09 by test" > .tasks/y/report/g3-approved
PLUMB_VAULT="$TESTTMP/nonexistent" run plumb merge y
if [ "$RC" -eq 0 ]; then pass; else fail "merge failed on bogus vault: $OUT"; fi
has "writeback skipped"

t "fix refuses when nothing is uncommitted"
mkrepo
no plumb fix nothing; has "nothing uncommitted"

t "fix scaffolds a SPEC and refuses until a human writes the intent (P6)"
mkrepo
printf 'x\n' >> src/app.sh
no plumb fix newfix; has "fill in Problem and Proposal"
hasfile .tasks/newfix/SPEC.md
filehas .tasks/newfix/SPEC.md "## Proposal"
filehas .tasks/newfix/report/pipeline "fix"          # marker written before the refusal, so the re-run is a fix task

t "fix refuses a SPEC whose Problem is still the placeholder"
mkrepo
printf 'x\n' >> src/app.sh
no plumb fix stub                                     # scaffolds it
edit .tasks/stub/SPEC.md "<what you did about it, and what you deliberately left alone>" "corrected it"
no plumb fix stub; has "'## Problem' is empty or still the placeholder"

t "fix accepts more than one product file (the single-file cap is gone)"
mkrepo; mkfixspec twofiles
printf 'x\n' >> src/app.sh
mkdir -p src2; printf 'y\n' > src2/other.sh
no plumb fix twofiles; has "interactive terminal"   # past the guards, refused only for lacking a TTY

t "fix accepts more than forty product lines (G2's budget is the only size bound)"
mkrepo; mkfixspec toolong
python3 -c "open('src/app.sh','a').write('x\n'*41)"
no plumb fix toolong; has "interactive terminal"

t "fix is still bounded — G2's diff_budget_lines refuses an oversized hand-made change"
mkrepo; mkfixspec toobig
printf 'diff_budget_lines = 10\n' >> .plumb.toml
python3 -c "open('src/app.sh','a').write('x\n'*41)"
no plumb fix toobig; has "product lines"; has "budget 10"

t "fix allows a docs-only change (*.md is never product)"
mkrepo; mkfixspec docsonly
echo "# note" > NOTE.md
no plumb fix docsonly; has "interactive terminal"   # past the guard, refused only for lacking a TTY

t "fix runs G2 then reaches G3 without a plan or review phase (P13)"
mkrepo; mkfixspec quickie
printf 'x\n' >> src/app.sh
no plumb fix quickie
has "interactive terminal"
if printf '%s' "$OUT" | grep -q "has not passed"; then fail "g0/g1/g2.5 exemption did not satisfy G3's precondition: $OUT"; else pass; fi
hasfile .tasks/quickie/report/pipeline
filehas .tasks/quickie/report/pipeline "fix"
filehas .tasks/quickie/report/g0.pass "exempt"
filehas .tasks/quickie/report/g1.pass "exempt"
filehas .tasks/quickie/report/g2.5.pass "exempt"
hasfile .tasks/quickie/report/g2.pass   # G2 genuinely ran and passed

t "fix refuses a repo with no toolchain, same as the full pipeline"
mkrepo notool; mkfixspec quickie
printf 'x\n' >> src/app.sh
no plumb fix quickie; has "REFUSED"   # run_gate flattens G2's exit 2 to 1, same as the full pipeline today

t "fix refuses to reuse a task name that belongs to the full pipeline"
mkrepo; mktask normaltask
printf 'x\n' >> src/app.sh
no plumb fix normaltask; has "is not a 'fix' task"

t "fix refuses to reuse an already-merged task name"
mkrepo
git commit --allow-empty -qm "task(oldname): merge via plumb — gates G0–G3 passed"
printf 'x\n' >> src/app.sh
no plumb fix oldname; has "already merged"

t "gates/g2-diff.sh and gates/g3-human.sh take no pipeline branch — fix reuses them unmodified"
if grep -qi "pipeline" "$G/g2-diff.sh" "$G/g3-human.sh"; then
  fail "a gate script references 'pipeline' — AC5 requires them byte-identical, no branching"
else
  pass
fi

t "a full-pipeline merge records Pipeline: full when no pipeline marker exists"
mkrepo; mktask y
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass .tasks/y/report/g2.pass \
      .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-07-09 by test" > .tasks/y/report/g3-approved
ok plumb merge y
filehas decisions/*-y.md "Pipeline: full"

t "fix's decision record names its pipeline, same shape merge writes"
mkrepo; mktask y
echo fix > .tasks/y/report/pipeline
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass .tasks/y/report/g2.pass \
      .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-07-09 by test" > .tasks/y/report/g3-approved
ok plumb merge y
filehas decisions/*-y.md "Pipeline: fix"
filehas decisions/*-y.md "# Decision record — y"   # same shape as any other merge

t "status shows the task's pipeline and marks exempted gates distinctly from real passes"
mkrepo; mktask y
echo fix > .tasks/y/report/pipeline
printf 'exempt: pipeline=fix (P13, PLUMBLINE-PLAN.md) — this pipeline does not include gate g0\n' > .tasks/y/report/g0.pass
touch .tasks/y/report/g2.pass
run plumb status y
has "pipeline: fix"; has "g0.*exempt"; has "g2.*pass"

t "split stages drafts, forces Status: draft, preserves the original"
mkrepo; mktask bundled; mkstub_kiro
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" run plumb split bundled
if [ "$RC" -eq 0 ]; then pass; else fail "split failed: $OUT"; fi
hasfile .tasks/split-one/SPEC.md; hasfile .tasks/split-two/SPEC.md
filehas .tasks/split-one/SPEC.md "Status: draft"   # stub wrote "approved"; must be forced
filehas .tasks/split-two/SPEC.md "- \[ \] b"
filehas .tasks/bundled/SPEC.md "Status: approved"  # original untouched
no plumb gate g0 split-one                        # staged drafts cannot pass G0

t "split refuses to overwrite an existing task"
mkrepo; mktask bundled; mkstub_kiro
mkdir -p .tasks/split-one
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" run plumb split bundled
if [ "$RC" -ne 0 ]; then pass; else fail "split overwrote an existing task"; fi
has "already exists"

t "implement bootstraps a fresh worktree's dependencies from the lockfile"
mkrepo; mktask y
echo 'node_modules' > .gitignore
echo '{"name":"r"}' > package.json
echo '{"lockfileVersion":3}' > package-lock.json
git add -A; git commit -qm deps
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/npm" <<'EOF'
#!/bin/bash
[ "$1" = "ci" ] && mkdir -p node_modules && echo stubbed > node_modules/.stub
EOF
chmod +x "$TESTTMP/bin/npm"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
echo '# impl' >> src/app.sh   # a real change so G2 has something to gate
echo done
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" \
  run plumb implement y
if [ "$RC" -eq 0 ]; then pass; else fail "implement failed: $OUT"; fi
filehas "$TESTTMP/repo-worktrees/y/node_modules/.stub" "stubbed"
hasfile .tasks/y/report/bootstrap-y.log

t "implement refuses when the agent leaks writes to main"
mkrepo; mktask y
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<EOF
#!/bin/bash
# simulate an agent escaping to main instead of writing in its worktree
echo 'leaked impl' > "$TESTTMP/repo/src/leaked.ts"
echo done
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" \
  run plumb implement y
if [ "$RC" -ne 0 ]; then pass; else fail "leak to main not caught"; fi
has "isolation leak"; has "src/leaked.ts"

t "implement runs in a worktree; the user's checkout stays untouched"
mkrepo; mktask y
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
echo "sandbox" >> src/app.sh
printf 'implemented\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" \
  run plumb implement y
if [ "$RC" -eq 0 ]; then pass; else fail "implement failed: $OUT"; fi
wt="$TESTTMP/repo-worktrees/y"
hasfile "$wt/src/app.sh"
filehas "$wt/src/app.sh" "sandbox"                      # change landed in the sandbox
if grep -q sandbox src/app.sh; then fail "user checkout was modified"; else pass; fi
run git -C . status --porcelain -uno; if [ -z "$OUT" ]; then pass; else fail "root tree dirty: $OUT"; fi

t "G2 in the worktree ignores dirt in the user's checkout"
echo "user junk" > scratch.txt                           # dirt in root, NOT in scope
ok plumb gate g2 y                                     # scope check sees only the worktree
rm scratch.txt

t "merge refuses a detached worktree HEAD instead of losing work"
git -C "$wt" checkout --detach >/dev/null 2>&1
touch .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-07-13 by test" > .tasks/y/report/g3-approved
printf '# R\n\nVERDICT: pass\n' > .tasks/y/report/review.md
no plumb merge y; has "not task/y"
git -C "$wt" checkout task/y >/dev/null 2>&1   # reattach for the next test

t "merge integrates the task branch, cleans up, preserves root work"
echo "wip" > my-wip.txt                                  # user's unrelated uncommitted work
touch .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-07-11 by test" > .tasks/y/report/g3-approved
printf '# R\n\nVERDICT: pass\n' > .tasks/y/report/review.md
ok plumb merge y
filehas src/app.sh "sandbox"                             # task change arrived in root
run git log -1 --format=%s; has "task(y)"
run ls decisions; has "y.md"
hasfile my-wip.txt                                       # user's wip survived
if [ -d "$TESTTMP/repo-worktrees/y" ]; then fail "worktree not cleaned up"; else pass; fi
run git branch --list "task/y"; if [ -z "$OUT" ]; then pass; else fail "task branch not deleted"; fi

t "split-brain: warns when main is dirty but the task has a worktree"
mkrepo; mktask y
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass
mkdir -p "$TESTTMP/bin"
printf '#!/bin/bash\necho done\n' > "$TESTTMP/bin/kiro-cli"; chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" \
  plumb implement y >/dev/null 2>&1     # creates the worktree
echo "hand edit" >> src/app.sh            # uncommitted work in main
run plumb gate g1 y
has "has a worktree, but your main checkout has uncommitted changes"

t "gating an already-merged task warns loudly"
mkrepo; mktask y
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass .tasks/y/report/g2.pass \
      .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-07-11 by test" > .tasks/y/report/g3-approved
printf '# R\n\nVERDICT: pass\n' > .tasks/y/report/review.md
ok plumb merge y
run plumb gate g0 y
has "WARNING: task 'y' was already merged"

t "run sequences plan -> implement -> review -> approve -> merge, stopping at G3"
mkrepo; mktask y
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
p="$5"
case "$p" in
  *"produce the PLAN.md content"*)
    printf '# PLAN — y\n\n## Task: y\nScope:\n- src/app.sh\nSymbols:\n- greet\nSteps:\n- do it\n' ;;
  *"Implement the task defined in"*)
    echo "// fixed by run" >> src/app.sh
    printf 'implemented\n' ;;
  *"Review the diff at"*)
    printf '# Review\n\nVERDICT: pass\n' ;;
  *) printf 'ok\n' ;;
esac
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" \
  no plumb run y
has "run: plan y"; has "run: implement y"; has "run: review y"; has "run: approve y"
has "interactive terminal"          # G3 itself refused, as designed — no fake approval
has "run: 'approve' failed"
has "resume with: plumb approve y"
if printf '%s' "$OUT" | grep -q "run: y merged"; then fail "run proceeded to merge despite G3 refusal"; else pass; fi
hasfile .tasks/y/report/g2.pass     # implement and review genuinely ran through the real subcommands
hasfile .tasks/y/report/g2.5.pass
if ls decisions/*-y.md >/dev/null 2>&1; then fail "a decision record was written despite no merge"; else pass; fi

t "run stops at the first failing gate and names the resume command"
mkrepo; mktask y
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '# PLAN — y\n\n## Task: y\nScope:\n- src/app.sh\nSymbols:\n- imaginary_fn\nSteps:\n- do it\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" \
  no plumb run y
has "unknown symbol"
has "run: 'plan' failed"
has "resume with: plumb plan y"
if printf '%s' "$OUT" | grep -q "run: implement y"; then fail "run proceeded past the failing plan phase"; else pass; fi

# stub that implements per-subtask: creates the file its named task owns
mkstub_subtasks() {
  mkdir -p "$TESTTMP/bin"
  cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
p="$5"
case "$p" in
  *"ONLY the task '## Task: alpha'"*) echo "alpha was here" > src/alpha.txt ;;
  # beta records whether alpha's file is already present: sequential execution
  # in one worktree means a later task SEES an earlier task's work (§7.10).
  *"ONLY the task '## Task: beta'"*)
    if [ -f src/alpha.txt ]; then echo "beta saw alpha" > src/beta.txt
    else echo "beta was blind" > src/beta.txt; fi ;;
  *) echo "NO SUBTASK NAMED" >&2; exit 1 ;;
esac
echo done
EOF
  chmod +x "$TESTTMP/bin/kiro-cli"
}

mkmultiplan() {  # two disjoint tasks
  cat > .tasks/y/PLAN.md <<'EOF'
# PLAN — y

## Task: alpha
Scope:
- src/alpha.txt (new)
Symbols:
- greet
Steps:
- do alpha

## Task: beta
Scope:
- src/beta.txt (new)
Symbols:
- greet
Steps:
- do beta
EOF
}

t "a multi-task plan runs its tasks in order, in one worktree"
mkrepo; mktask y; mkmultiplan; mkstub_subtasks
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" \
  run plumb implement y
if [ "$RC" -eq 0 ]; then pass; else fail "multi-task implement failed: $OUT"; fi
has "2 tasks, run in order"; has "all tasks done"
wt="$TESTTMP/repo-worktrees/y"
filehas "$wt/src/alpha.txt" "alpha was here"
filehas "$wt/src/beta.txt" "beta saw alpha"                # the point of §7.10
run git -C "$wt" status --porcelain; has "src/alpha.txt"   # uncommitted, as before
if [ -d "$TESTTMP/repo-worktrees/y--alpha" ]; then fail "a per-subtask worktree was created"; else pass; fi
if [ -e src/alpha.txt ]; then fail "user checkout touched"; else pass; fi
hasfile .tasks/y/report/implement-alpha.out

t "a failing task names itself, keeps the worktree, and stops the run"
mkrepo; mktask y; mkmultiplan
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
case "$5" in
  *"'## Task: alpha'"*) echo "alpha exploded" >&2; exit 1 ;;
  *) echo "beta ok" > src/beta.txt; echo done ;;
esac
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" \
  run plumb implement y
if [ "$RC" -ne 0 ]; then pass; else fail "failing task did not fail the phase"; fi
has "task 'alpha' failed"
hasfile "$TESTTMP/repo-worktrees/y"                        # kept for inspection
# alpha failed, so beta never ran — a later task must not build on a broken one
if [ -e "$TESTTMP/repo-worktrees/y/src/beta.txt" ]; then fail "beta ran after alpha failed"; else pass; fi

t "a retry sees the previous attempt instead of a fresh checkout"
mkrepo; mktask y; mkmultiplan; mkstub_subtasks
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" \
  run plumb implement y
if [ "$RC" -eq 0 ]; then pass; else fail "first run failed: $OUT"; fi
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" \
  run plumb implement y                                    # the retry fan-out could never do
if [ "$RC" -eq 0 ]; then pass; else fail "retry into a dirty worktree failed: $OUT"; fi
filehas "$TESTTMP/repo-worktrees/y/src/beta.txt" "beta saw alpha"

t "adopt moves main's work into the task worktree, leaves main clean"
mkrepo; mktask y
git -C . worktree add -q -b task/y "$TESTTMP/repo-worktrees/y" HEAD
echo 'work in main' >> src/app.sh          # code work in main
echo 'meta' >> .tasks/y/report/note.txt    # metadata — must NOT move
printf 'y\n' | run plumb adopt y
if [ "$RC" -eq 0 ]; then pass; else fail "adopt failed: $OUT"; fi
filehas "$TESTTMP/repo-worktrees/y/src/app.sh" "work in main"   # moved to worktree
run git -C . status --porcelain; if printf '%s' "$OUT" | grep -q 'src/app.sh'; then fail "code still in main"; else pass; fi
hasfile .tasks/y/report/note.txt                                # metadata stayed

t "adopt refuses when the task has no worktree"
mkrepo; mktask y
echo x >> src/app.sh
no plumb adopt y; has "no worktree"

t "re-critique preserves the prior critique and points the agent at it"
mkrepo; mktask y
echo "old critique" > .tasks/y/report/spec-review.md
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '%s' "$5" > "$KCAP"
printf '# Spec critique\n\nASSESSMENT: ready\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KCAP="$TESTTMP/prompt.txt" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  run plumb critique y
if [ "$RC" -eq 0 ]; then pass; else fail "re-critique failed: $OUT"; fi
filehas .tasks/y/report/spec-review.prev.md "old critique"
filehas "$TESTTMP/prompt.txt" "spec-review.prev.md"
filehas .tasks/y/report/spec-review.md "ASSESSMENT: ready"

# Regression: a failed critique leaves a zero-byte spec-review.md. Promoting it
# to spec-review.prev.md would point the re-critique rule at an empty file.
t "critique refuses a blank report and never promotes it to the prior critique"
mkrepo; mktask y
: > .tasks/y/report/spec-review.md
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '%s' "$5" > "$KCAP"
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KCAP="$TESTTMP/prompt.txt" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  no plumb critique y
has "no critique"
if [ -e .tasks/y/report/spec-review.prev.md ]; then fail "blank report promoted to prev"; else pass; fi
if grep -q "re-critique" "$TESTTMP/prompt.txt"; then fail "critic told a prior critique exists"; else pass; fi

# Evidence: a critique's conclusion must outlive the next round. spec-review.prev.md
# holds one round only, so without archiving, round three erases round one.
# The incident: bootstrap installed npm in a .NET repo, handed the agent an
# unrestored worktree, and the sandbox then denied it the network for an hour.
t "worktree bootstrap restores every ecosystem present, not just the first"
mkrepo; mktask y; mkstub_claude
for tool in npm dotnet cargo go; do
  # shellcheck disable=SC2016  # writing a script body; $* and $BOOTCAP stay literal
  printf '#!/bin/bash\necho "%s $*" >> "$BOOTCAP"\n' "$tool" > "$TESTTMP/bin/$tool"
  chmod +x "$TESTTMP/bin/$tool"
done
printf '{}\n' > package-lock.json; printf '{}\n' > package.json
printf '<Project/>\n' > App.csproj
printf '[package]\nname="x"\n' > Cargo.toml
printf 'module x\n' > go.mod
git add -A; git commit -qm polyglot
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass
PATH="$TESTTMP/bin:$PATH" BOOTCAP="$TESTTMP/boot.txt" run plumb implement y
filehas "$TESTTMP/boot.txt" "npm ci"
filehas "$TESTTMP/boot.txt" "dotnet restore"   # the one the incident was missing
filehas "$TESTTMP/boot.txt" "cargo fetch"
filehas "$TESTTMP/boot.txt" "go mod download"

t "bootstrap does not skip other ecosystems when node_modules already exists"
mkrepo; mktask y; mkstub_claude
# node_modules present in the worktree is the re-run case: the old early return
# skipped the whole function, so a .NET repo with a package.json never restored.
mkdir -p node_modules; touch node_modules/.keep
# shellcheck disable=SC2016  # writing a script body; $* and $BOOTCAP are literal
printf '#!/bin/bash\necho "dotnet $*" >> "$BOOTCAP"\n' > "$TESTTMP/bin/dotnet"
chmod +x "$TESTTMP/bin/dotnet"
printf '{}\n' > package-lock.json; printf '<Project/>\n' > App.csproj
git add -Af; git commit -qm both
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass
PATH="$TESTTMP/bin:$PATH" BOOTCAP="$TESTTMP/boot.txt" run plumb implement y
if grep -q "npm ci" "$TESTTMP/boot.txt" 2>/dev/null; then fail "npm ran despite node_modules"; else pass; fi
filehas "$TESTTMP/boot.txt" "dotnet restore"

# G2 failures were invisible to the next implementer: the prompt carried
# g3-feedback and review.md but never the gate output that actually failed.
t "a failed G2 is handed to the implementer on the next attempt"
mkrepo; mktask y
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '%s' "$5" > "$KCAP"
printf 'done\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass
printf 'G2: dotnet test — regressed (42 lines, baseline 11)\n' > .tasks/y/report/g2.log
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KCAP="$TESTTMP/prompt.txt" \
  KIRO_AGENT_DIR="$TESTTMP/kagents" run plumb implement y
has "retry: last G2 failed"
filehas "$TESTTMP/prompt.txt" "FAILED"
filehas "$TESTTMP/prompt.txt" "g2.log"

t "a first attempt is not told it failed a gate it never ran"
mkrepo; mktask y
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '%s' "$5" > "$KCAP"
printf 'done\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KCAP="$TESTTMP/prompt.txt" \
  KIRO_AGENT_DIR="$TESTTMP/kagents" run plumb implement y
if grep -q "FAILED" "$TESTTMP/prompt.txt"; then fail "claimed a G2 failure on a first attempt"; else pass; fi

# invalidate_from g2 clears the pass marker at the start of every implement, so
# the retry flag must be read BEFORE that or a pass looks like a failure.
t "a passing G2 is not replayed as a failure on the next implement"
mkrepo; mktask y
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '%s' "$5" > "$KCAP"
printf 'done\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass .tasks/y/report/g2.pass
printf 'G2: all checks passed\n' > .tasks/y/report/g2.log
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KCAP="$TESTTMP/prompt.txt" \
  KIRO_AGENT_DIR="$TESTTMP/kagents" run plumb implement y
if grep -q "FAILED" "$TESTTMP/prompt.txt"; then fail "invalidate_from made a pass look like a failure"; else pass; fi

t "a bootstrap failure names which step failed"
mkrepo; mktask y
mkdir -p "$TESTTMP/bin"
printf '#!/bin/bash\nexit 1\n' > "$TESTTMP/bin/dotnet"; chmod +x "$TESTTMP/bin/dotnet"
printf '<Project/>\n' > App.csproj; git add -A; git commit -qm dn
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass
PATH="$TESTTMP/bin:$PATH" no plumb implement y
has "bootstrap failed (dotnet restore)"

t "a wedged agent is terminated at agent_timeout_secs"
mkrepo; mktask y
mkdir -p "$TESTTMP/bin"
printf '#!/bin/bash\nsleep 300\n' > "$TESTTMP/bin/claude"; chmod +x "$TESTTMP/bin/claude"
printf 'agent_timeout_secs = 2\n' >> .plumb.toml
start=$(date +%s)
PATH="$TESTTMP/bin:$PATH" no env "$A/claude.sh" planner "$PWD/.tasks/y" "$PWD"
elapsed=$(( $(date +%s) - start ))
if [ "$elapsed" -lt 30 ]; then pass; else fail "watchdog did not fire (${elapsed}s)"; fi
has "exceeded agent_timeout_secs=2"
# the whole process group must die — killing only the wrapper leaves the agent
# running and holding stderr, which is worse than no watchdog at all
if pgrep -f "sleep 300" >/dev/null 2>&1; then fail "agent survived the watchdog"; else pass; fi

t "critique archives every round and logs its assessment as an event"
mkrepo; mktask y
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '# Spec critique\n\n- %s\n\nASSESSMENT: %s\n' "$DS_ROUND" "$DS_VERDICT"
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
for r in one two three; do
  case "$r" in three) v=ready ;; *) v=needs-work ;; esac
  PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" \
    DS_ROUND="finding-$r" DS_VERDICT="$v" run plumb critique y
done
filehas .tasks/y/report/critiques/01-spec-review.md "finding-one"   # round 1 survives
filehas .tasks/y/report/critiques/02-spec-review.md "finding-two"
filehas .tasks/y/report/critiques/03-spec-review.md "finding-three"
filehas .tasks/y/report/events.jsonl '"round":1,"stakes":"normal","assessment":"needs-work"'
filehas .tasks/y/report/events.jsonl '"round":3,"stakes":"normal","assessment":"ready"'
has "round 3, normal stakes — ready"
run plumb status y; has "critique: 3 round(s), latest — ready"

t "critique records a missing ASSESSMENT without failing (advisory, not a gate)"
mkrepo; mktask y
mkdir -p "$TESTTMP/bin"
printf '#!/bin/bash\nprintf "# Spec critique\\n\\nno verdict line\\n"\n' > "$TESTTMP/bin/kiro-cli"
chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" \
  run plumb critique y
if [ "$RC" -eq 0 ]; then pass; else fail "advisory critique must not fail on a missing ASSESSMENT: $OUT"; fi
has "no 'ASSESSMENT:' line"
filehas .tasks/y/report/events.jsonl '"assessment":"none"'

t "assessment parsing tolerates markdown decoration and hyphens"
mkrepo; mktask y
mkdir -p "$TESTTMP/bin"
printf '#!/bin/bash\nprintf "# Spec critique\\n\\n**ASSESSMENT: needs-work**\\n"\n' > "$TESTTMP/bin/kiro-cli"
chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" \
  run plumb critique y
filehas .tasks/y/report/events.jsonl '"assessment":"needs-work"'

# Proportionality: stakes belong to the repo, with a per-spec escape hatch.
t "critique stakes default to normal, come from .plumb.toml, and are overridable per spec"
mkrepo; mktask y
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '%s' "$5" > "$KCAP"
printf '# Spec critique\n\nASSESSMENT: ready\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
crit() { PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KCAP="$TESTTMP/prompt.txt" \
         KIRO_AGENT_DIR="$TESTTMP/kagents" run plumb critique y; }
crit; filehas "$TESTTMP/prompt.txt" "stakes are normal"      # default
printf 'critique_stakes = "low"\n' >> .plumb.toml
crit; filehas "$TESTTMP/prompt.txt" "stakes are low"         # repo-level
filehas .tasks/y/report/events.jsonl '"stakes":"low"'
edit .tasks/y/SPEC.md "Status: approved" "Status: approved
Stakes: high"
crit; filehas "$TESTTMP/prompt.txt" "stakes are high"        # spec overrides repo
has "high stakes"
run plumb gate g0 y                                          # Stakes: must not confuse G0
if [ "$RC" -eq 0 ]; then pass; else fail "a Stakes: line broke G0: $OUT"; fi

t "a scaffolded spec's Stakes: documentation comment is not read as a setting"
mkrepo
ok plumb spec fresh
filehas .tasks/fresh/SPEC.md "Stakes: low|normal|high"      # the comment is present...
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '%s' "$5" > "$KCAP"
printf '# Spec critique\n\nASSESSMENT: ready\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KCAP="$TESTTMP/prompt.txt" \
  KIRO_AGENT_DIR="$TESTTMP/kagents" run plumb critique fresh
filehas "$TESTTMP/prompt.txt" "stakes are normal"            # ...and is not mistaken for one

t "an unknown stakes value fails loud instead of silently meaning normal"
mkrepo; mktask y
printf 'critique_stakes = "paranoid"\n' >> .plumb.toml
no plumb critique y; has "unknown stakes 'paranoid'"

t "first critique does not claim a prior exists"
mkrepo; mktask y
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '%s' "$5" > "$KCAP"
printf '# Spec critique\n\nASSESSMENT: ready\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KCAP="$TESTTMP/prompt.txt" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  run plumb critique y
if grep -q "re-critique" "$TESTTMP/prompt.txt"; then fail "re-critique claim on first run"; else pass; fi

t "stats aggregates cost, agent time, and gate failures"
mkrepo
mkdir -p .tasks/s1/report
cat > .tasks/s1/report/events.jsonl <<'EOF'
{"ts":"2026-07-09T10:00:00","phase":"planner","model":"m","cost_usd":0.25,"duration_ms":60000}
{"ts":"2026-07-09T10:01:00","phase":"gate:g1","result":"pass","duration_s":1}
{"ts":"2026-07-09T10:02:00","phase":"implementer","model":"m","cost_usd":1.75,"credits":3.5,"duration_ms":120000}
{"ts":"2026-07-09T10:03:00","phase":"gate:g2","result":"fail","duration_s":3}
{"ts":"2026-07-09T10:04:00","phase":"gate:g2","result":"pass","duration_s":3}
EOF
run plumb stats
has "s1"; has "2.00"; has "3.50"; has "3m00s"; has "g2:1"; has "g2 1/2"

t "stats backfills credits from transcripts for pre-parser events"
mkrepo
mkdir -p .tasks/old/report
printf '{"ts":"t","phase":"implementer","model":"m","cost_usd":null,"duration_ms":60000}\n' > .tasks/old/report/events.jsonl
printf 'noise\n Credits: 7.51 . Time: 4m\n' > .tasks/old/report/implementer-kiro.err
printf 'transcript\n Credits: 7.51 . Time: 4m\n' > .tasks/old/report/implementer-transcript.kiro.txt
printf ' Credits: 2.07 . Time: 2m\n' > .tasks/old/report/reviewer-kiro.err
run plumb stats
has "9.58"   # 7.51 (deduped across err+transcript) + 2.07

t "stats reports when no events exist"
mkrepo
no plumb stats; has "no events"

t "loc reports the current repo, not plumb's own"
mkrepo
mkdir -p tests; python3 -c "open('tests/a.test.sh','w').write('# t\n'*10)"
echo "# readme" > README.md
git add -A; git commit -qm files
run plumb loc
has "product: "; has "tests:   10"; has "docs:"; has "total: "
if printf '%s' "$OUT" | grep -q "budget:"; then fail "self-budget shown outside plumb's own repo"; else pass; fi

t "loc shows the pending change with G2's counting rules"
mkrepo
printf 'x\ny\nz\n' >> src/app.sh
mkdir -p tests; printf 'a\n' > tests/new.test.sh
run plumb loc
has "uncommitted: +3 product, +1 tests, +0 docs, -0 deleted"

t "loc counts a new markdown file as docs, not product, in the pending diff"
mkrepo
echo "# notes" > NOTES.md
run plumb loc
has "uncommitted: +0 product, +0 tests, +1 docs, -0 deleted"

t "loc humanizes large counts"
mkrepo
python3 -c "open('src/big.sh','w').write('# x\n'*24388)"
git add -A; git commit -qm big
run plumb loc
has "24.4k (243"   # exact total varies with the fixture repo's base files

t "loc shows the self-budget inside plumb's own repo"
cd "$PROOT" || exit 1
run plumb loc
has "budget:"; has "2600"

t "version prints version and commit"
run plumb version; has "plumb $(cat "$PROOT/VERSION")"

t "doctor passes on a healthy kiro setup"
mkrepo; mkstub_kiro
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro run plumb doctor
if [ "$RC" -eq 0 ]; then pass; else fail "doctor failed on healthy setup"; fi
has "quality bar"; has "kiro"

t "doctor fails when the repo has no quality bar"
mkrepo notool; mkstub_kiro
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro run plumb doctor
if [ "$RC" -ne 0 ]; then pass; else fail "doctor passed a bare repo"; fi
has "G2 will refuse"

t "doctor --fix migrates legacy .harness.toml to .plumb.toml"
mkrepo
rm .plumb.toml
printf 'diff_budget_lines = 500\n' > .harness.toml
ok plumb doctor --fix
if [ -f .plumb.toml ]; then pass; else fail ".plumb.toml not created"; fi
if [ -f .harness.toml ]; then fail ".harness.toml survived the migration"; else pass; fi
filehas .plumb.toml "diff_budget_lines = 500"
has "migrated"

t "doctor --fix warns and leaves .harness.toml when .plumb.toml already exists"
mkrepo
printf 'diff_budget_lines = 500\n' > .harness.toml
ok plumb doctor --fix
if [ -f .harness.toml ]; then pass; else fail ".harness.toml was removed despite .plumb.toml already existing"; fi
has "already exists"

t "doctor --fix says there's nothing to fix when no legacy config exists"
mkrepo
ok plumb doctor --fix
has "nothing to fix"

t "doctor --fix is idempotent"
mkrepo
rm .plumb.toml
printf 'diff_budget_lines = 500\n' > .harness.toml
ok plumb doctor --fix
ok plumb doctor --fix
has "nothing to fix"
if [ -f .plumb.toml ]; then pass; else fail ".plumb.toml missing after second --fix"; fi

t "doctor names config keys plumb does not read"
mkrepo
printf 'model = "auto"\ntypo_key = 1\n' >> .plumb.toml
run plumb doctor
has "config keys"; has "model"; has "typo_key"

t "doctor stays quiet when every key is known, and ignores the [baseline] table"
mkrepo
printf 'agent_model = "auto"\ndiff_budget_lines = 400\n' >> .plumb.toml
run plumb doctor
if printf '%s' "$OUT" | grep -q "does not read"; then fail "known keys reported as unknown: $OUT"; else pass; fi

t "usage resolves the adapter instead of printing the variable name"
mkrepo
PLUMB_ADAPTER=kiro run plumb
has "Adapter: kiro"
if printf '%s' "$OUT" | grep -q 'PLUMB_ADAPTER (default'; then fail "usage printed the literal variable: $OUT"; else pass; fi

t "usage says so when the adapter is the unset default"
mkrepo
run env -u PLUMB_ADAPTER plumb
has "Adapter: claude (default"; has "PLUMB_ADAPTER is unset"

t "every agent phase announces which adapter it runs"
mkrepo; mktask y
mkdir -p "$TESTTMP/bin"
printf '#!/bin/bash\nprintf "# Spec critique\\n\\nASSESSMENT: ready\\n"\n' > "$TESTTMP/bin/kiro-cli"
chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro KIRO_AGENT_DIR="$TESTTMP/kagents" \
  run plumb critique y
has "adapter: kiro"

t "diff names a binary new file without spewing its bytes"
mkrepo; mktask y
printf '\000\001\002binary\000here\n' > src/blob.bin
run plumb diff y
has "src/blob.bin"; has "binary,"

t "the record counts new files, not just modifications (§4.0e)"
mkrepo; mktask y
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass .tasks/y/report/g2.pass \
      .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-08-17 by test" > .tasks/y/report/g3-approved
printf '# R\n\nVERDICT: pass\n' > .tasks/y/report/review.md
mkdir -p src/new
python3 -c "open('src/new/Created.cs','w').write('line\n'*40)"   # created only, never tracked
printf 'x\n' >> src/app.sh                                        # one real modification
ok plumb merge y
filehas decisions/*-y.md "1 new file(s), 40 insertions"
run cat decisions/*-y.md
if printf '%s' "$OUT" | grep -q "Diff: n/a"; then fail "new-file-only work recorded as n/a: $OUT"; else pass; fi

t "the record reports credits when the adapter has no dollar cost"
mkrepo; mktask y
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass .tasks/y/report/g2.pass \
      .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-08-17 by test" > .tasks/y/report/g3-approved
printf '{"ts":"t","phase":"implementer","adapter":"kiro","cost_usd":null,"credits":1.25,"duration_ms":5000}\n' \
  > .tasks/y/report/events.jsonl
printf 'x\n' >> src/app.sh
ok plumb merge y
filehas decisions/*-y.md "Agent cost: n/a"
filehas decisions/*-y.md "Agent credits: 1.25"
run cat decisions/*-y.md
# shellcheck disable=SC2016  # literal \$ is grep-escaping, not expansion
if printf '%s' "$OUT" | grep -q 'Agent cost: \$0'; then fail "kiro run recorded as free: $OUT"; else pass; fi

t "merge refuses rather than deleting gitignored task files (§4.0e)"
mkrepo; mktask y
printf '.tasks/*/report/\n' >> .gitignore
git add .gitignore; git commit -qm ignore
touch .tasks/y/report/g0.pass .tasks/y/report/g1.pass .tasks/y/report/g2.pass \
      .tasks/y/report/g2.5.pass .tasks/y/report/g3.pass
echo "2026-08-17 by test" > .tasks/y/report/g3-approved
printf '{"ts":"t","phase":"implementer","cost_usd":1.0,"duration_ms":5}\n' > .tasks/y/report/events.jsonl
printf 'x\n' >> src/app.sh
no plumb merge y
has "gitignored"; has "transcript"
hasfile .tasks/y/report/events.jsonl        # and nothing was destroyed

t "a check that exits 0 never regresses, however long its output (1.5.4)"
mkrepo notool; mktask y
# shellcheck disable=SC2016  # $$ and $(PWD) are Make syntax, not shell expansion
printf 'lint:\n\t@echo lint ok\ntest:\n\t@for i in $$(seq 1 80); do echo "line $$i"; done\n' > Makefile
printf '[baseline]\nmake_lint_lines = 1\nmake_test_lines = 1\n' > .plumb.toml
git add -A; git commit -qm mk
printf 'x\n' >> src/app.sh
ok plumb gate g2 y
has "make test — passed"

t "a regression names its exit code and does not dump a long log whole (1.5.4)"
mkrepo notool; mktask y
# shellcheck disable=SC2016  # $$ and $(PWD) are Make syntax, not shell expansion
printf 'lint:\n\t@echo lint ok\ntest:\n\t@for i in $$(seq 1 90); do echo "noise $$i"; done; exit 3\n' > Makefile
printf '[baseline]\nmake_lint_lines = 1\nmake_test_lines = 1\n' > .plumb.toml
git add -A; git commit -qm mk
printf 'x\n' >> src/app.sh
no plumb gate g2 y
has "regressed (exit"; has "lines omitted"

t "a regression says how much of its output is outside the task's scope (1.5.5)"
mkrepo notool; mktask y
mkdir -p other
printf 'theirs\n' > other/Legacy.cs; git add -A
# shellcheck disable=SC2016  # $$ and $(PWD) are Make syntax, not shell expansion
printf 'lint:\n\t@echo lint ok\ntest:\n\t@echo "$(PWD)/other/Legacy.cs(1,1): error X"; echo "$(PWD)/src/app.sh(2,1): error Y"; exit 1\n' > Makefile
printf '[baseline]\nmake_lint_lines = 1\nmake_test_lines = 1\n' > .plumb.toml
git add -A; git commit -qm mk
printf 'x\n' >> src/app.sh
no plumb gate g2 y
has "outside this task's declared Scope"

t "doctor names the install it is reporting on, and runs the adapter (1.5.6)"
mkrepo
run plumb doctor
has "plumb doctor —"; has "from /"
mkdir -p "$TESTTMP/bin"
printf '#!/bin/bash\nexit 7\n' > "$TESTTMP/bin/kiro-cli"; chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro run plumb doctor
has "did not answer --version"
printf '#!/bin/bash\necho "kiro-cli 1.2.3"\n' > "$TESTTMP/bin/kiro-cli"; chmod +x "$TESTTMP/bin/kiro-cli"
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro run plumb doctor
has "kiro-cli 1.2.3"
