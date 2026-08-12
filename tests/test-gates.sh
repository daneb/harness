# shellcheck shell=bash
# Gate behaviors: every refusal and pass proven during dogfooding, as regressions.

# ---------- G0 ----------
t "G0 refuses a missing spec"
mkrepo; mkdir -p .tasks/x/report
no "$G/g0-spec.sh" "$PWD/.tasks/x"

t "G0 refuses a draft spec"
mkrepo; mktask x; edit .tasks/x/SPEC.md "Status: approved" "Status: draft"
no "$G/g0-spec.sh" "$PWD/.tasks/x"; has "not approved"

t "G0 refuses acceptance criteria without bullets"
mkrepo; mktask x; edit .tasks/x/SPEC.md "- [ ] works" "prose, no bullets"
no "$G/g0-spec.sh" "$PWD/.tasks/x"; has "no criteria"

t "G0 passes an approved spec with criteria"
mkrepo; mktask x
ok "$G/g0-spec.sh" "$PWD/.tasks/x"

# ---------- G1 ----------
t "G1 refuses a plan with no tasks"
mkrepo; mktask x; printf '# PLAN\njust prose\n' > .tasks/x/PLAN.md
no "$G/g1-plan.sh" "$PWD/.tasks/x" "$PWD"; has "no '## Task:'"

t "G1 refuses a scope file that does not exist"
mkrepo; mktask x; edit .tasks/x/PLAN.md "src/app.sh" "src/nope.sh"
no "$G/g1-plan.sh" "$PWD/.tasks/x" "$PWD"; has "missing file"

t "G1 allows declared-new files"
mkrepo; mktask x; edit .tasks/x/PLAN.md "- src/app.sh" "- src/new_thing.sh (new)"
ok "$G/g1-plan.sh" "$PWD/.tasks/x" "$PWD"

t "G1 accepts scope entries deleted in the tree but present in HEAD"
mkrepo; mktask x
mkdir -p legacy; echo a > legacy/a.txt; git add -A; git commit -qm legacy
edit .tasks/x/PLAN.md "- src/app.sh" "- legacy/"
rm -r legacy
ok "$G/g1-plan.sh" "$PWD/.tasks/x" "$PWD"

t "G1 refuses a hallucinated symbol"
mkrepo; mktask x; edit .tasks/x/PLAN.md "- greet" "- greet
- imaginary_fn"
no "$G/g1-plan.sh" "$PWD/.tasks/x" "$PWD"; has "unknown symbol"

# Regression: the check matched the literal "name()", so a zero-arg function
# passed and any function taking a parameter was called a hallucination.
t "G1 matches a function symbol by identifier, not by call signature"
mkrepo; mktask x
printf 'function setTheme(t) { return t; }\nfunction currentTheme() { return 1; }\n' > src/theme.js
git add -A; git commit -qm theme
edit .tasks/x/PLAN.md "- greet" "- greet
- currentTheme()
- setTheme()"
ok "$G/g1-plan.sh" "$PWD/.tasks/x" "$PWD"

t "G1 still catches a hallucinated function despite the parens"
mkrepo; mktask x
edit .tasks/x/PLAN.md "- greet" "- greet
- imaginaryFn()"
no "$G/g1-plan.sh" "$PWD/.tasks/x" "$PWD"; has "unknown symbol: imaginaryFn"

t "G1 refuses overlapping scopes in a multi-task plan"
mkrepo; mktask x
cat >> .tasks/x/PLAN.md <<'EOF'

## Task: second
Scope:
- src/app.sh
EOF
no "$G/g1-plan.sh" "$PWD/.tasks/x" "$PWD"; has "overlap"

t "G1 passes a valid plan"
mkrepo; mktask x
ok "$G/g1-plan.sh" "$PWD/.tasks/x" "$PWD"

# ---------- G2 ----------
t "G2 refuses (exit 2) a repo with no toolchain"
mkrepo notool; mktask x
rc 2 "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"; has "REFUSED"

t "G2 refuses an empty diff — nothing to gate is not a pass"
mkrepo; mktask x
no "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"; has "no changes to gate"

t "G2 refuses an out-of-scope change"
mkrepo; mktask x; echo rogue > rogue.txt
no "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"; has "outside declared scope: rogue.txt"

t "G2 sees individual files inside brand-new directories"
mkrepo; mktask x; mkdir -p deep/nested; echo x > deep/nested/f.txt
no "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"; has "deep/nested/f.txt"

t "G2 enforces the product-line budget"
mkrepo; mktask x; printf 'diff_budget_lines = 3\n' >> .plumb.toml
printf 'a\nb\nc\nd\ne\n' >> src/app.sh
no "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"; has "product lines"

t "G2 exempts test lines from the budget"
mkrepo; mktask x; printf 'diff_budget_lines = 3\n' >> .plumb.toml
cat >> .tasks/x/PLAN.md <<'EOF'
EOF
edit .tasks/x/PLAN.md "- src/app.sh" "- src/app.sh
- tests/big.test.sh (new)"
mkdir -p tests; python3 -c "open('tests/big.test.sh','w').write('# t\n'*200)"
ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"; has "test lines exempt"

t "G2 exempts doc (markdown) lines from the budget"
mkrepo; mktask x; printf 'diff_budget_lines = 3\n' >> .plumb.toml
edit .tasks/x/PLAN.md "- src/app.sh" "- src/app.sh
- NOTES.md (new)"
python3 -c "open('NOTES.md','w').write('line\n'*500)"
ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"; has "doc lines exempt"

t "G2 allows a lockfile when its manifest is in scope, exempt from budget"
mkrepo; mktask x; printf 'diff_budget_lines = 3\nnpm_run_test_lines = 1\n' >> .plumb.toml
edit .tasks/x/PLAN.md "- src/app.sh" "- src/app.sh
- package.json (new)"
echo '{"name":"r","scripts":{"test":"echo ok"}}' > package.json
python3 -c "open('package-lock.json','w').write('x\n'*200)"
ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"

t "G2 flags a lockfile changing without its manifest"
mkrepo; mktask x
echo 'lock' > package-lock.json
no "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"; has "dependency drift"

t "G2 scope entries tolerate trailing whitespace from hand-edited plans"
mkrepo; mktask x
printf '# PLAN — x\n\n## Task: x\nScope:\n- src/app.sh   \nSymbols:\n- greet\n' > .tasks/x/PLAN.md
echo '# ok' >> src/app.sh
ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"

t "G2 directory scope covers everything beneath it, including deletions"
mkrepo; mktask x
mkdir -p legacy/deep; echo a > legacy/a.txt; echo b > legacy/deep/b.txt
git add -A; git commit -qm legacy
edit .tasks/x/PLAN.md "- src/app.sh" "- legacy/"
rm -r legacy
no_scope_rogue() { :; }
ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"
echo rogue > rogue.txt
no "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"; has "rogue.txt"

t "G2 handles filenames with spaces (quoted porcelain paths)"
mkrepo; mktask x
echo x > "My Notes.pdf"
no "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"
has "declared scope: My Notes.pdf"
edit .tasks/x/PLAN.md "- src/app.sh" "- src/app.sh
- My Notes.pdf"
ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"

t "G2 summarizes violation floods sharing one directory"
mkrepo; mktask x
mkdir -p legacy
python3 -c "
import os
for i in range(12): open('legacy/f%d.txt' % i, 'w').write('x\n')
"
no "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"
has "12 of 12 out-of-scope files sit under legacy/"
has "task x"

t "G2 budget: mass deletion is free, additions still counted"
mkrepo; mktask x; printf 'diff_budget_lines = 3\n' >> .plumb.toml
python3 -c "open('src/big.sh','w').write('# x\n'*500)"
git add -A; git commit -qm big
edit .tasks/x/PLAN.md "- src/app.sh" "- src/app.sh
- src/big.sh"
rm src/big.sh
ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"; has "500 deleted free"
printf 'a\nb\nc\nd\ne\n' >> src/app.sh
no "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"; has "adds 5 product lines"

t "G2 discovers a dotnet project via a .csproj"
mkrepo notool; mktask x
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/dotnet" <<'EOF'
#!/bin/bash
case "$1" in
  build) echo "Build succeeded." ;;
  test)  echo "Passed!" ;;
  *) exit 1 ;;   # e.g. `format --version` — not "installed" in this stub
esac
EOF
chmod +x "$TESTTMP/bin/dotnet"
echo '<Project Sdk="Microsoft.NET.Sdk"></Project>' > App.csproj
printf '[baseline]\ndotnet_build_lines = 1\ndotnet_test_lines = 1\n' > .plumb.toml
git add -A; git commit -qm dotnet
echo '# ok' >> src/app.sh
PATH="$TESTTMP/bin:$PATH" ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"
has "dotnet build"; has "dotnet test"

t "G2 discovers a dotnet project via a .sln, targeting it explicitly"
mkrepo notool; mktask x
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/dotnet" <<'EOF'
#!/bin/bash
case "$1" in
  build) echo "Build succeeded." ;;
  test)  echo "Passed!" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$TESTTMP/bin/dotnet"
echo 'Microsoft Visual Studio Solution File' > App.sln
printf '[baseline]\ndotnet_build_App_sln_lines = 1\ndotnet_test_App_sln_lines = 1\n' > .plumb.toml
git add -A; git commit -qm dotnet
echo '# ok' >> src/app.sh
PATH="$TESTTMP/bin:$PATH" ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"
has 'dotnet build "App.sln"'; has 'dotnet test "App.sln"'

t "G2 explicitly targets the .sln even when a stray .csproj sits beside it (avoids dotnet's ambiguity error)"
mkrepo notool; mktask x
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/dotnet" <<'EOF'
#!/bin/bash
case "$1" in
  build|test)
    [ "$2" = "App.sln" ] || { echo "ambiguous: no target given" >&2; exit 1; }
    echo "ok: $1 $2" ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$TESTTMP/bin/dotnet"
echo 'Microsoft Visual Studio Solution File' > App.sln
echo '<Project Sdk="Microsoft.NET.Sdk"></Project>' > App.csproj
printf '[baseline]\ndotnet_build_App_sln_lines = 1\ndotnet_test_App_sln_lines = 1\n' > .plumb.toml
git add -A; git commit -qm dotnet
echo '# ok' >> src/app.sh
PATH="$TESTTMP/bin:$PATH" ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"

t "G2 discovers monorepo sub-package toolchains"
mkrepo notool; mktask x
echo '{"name":"m","workspaces":["packages/*"]}' > package.json
mkdir -p packages/a angular-like
echo '{"name":"a","scripts":{"test":"echo sub tests ok"}}' > packages/a/package.json
echo '{"name":"al","scripts":{"lint":"echo al lint ok"}}' > angular-like/package.json
printf '[baseline]\nnpm_prefix_packages_a_run_test_lines = 1\nnpm_prefix_angular_like_run_lint_lines = 1\n' > .plumb.toml
git add -A; git commit -qm pkgs
echo '# ok' >> src/app.sh                       # a real change to gate
ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"
has "npm --prefix packages/a run test"; has "npm --prefix angular-like run lint"

t "G2 fails when a check regresses past its recorded baseline"
mkrepo; mktask x
printf 'lint:\n\t@echo lint ok\ntest:\n\t@echo l1; echo l2; echo l3; exit 1\n' > Makefile
git add -A; git commit -qm mk
echo '# ok' >> src/app.sh                        # a real change so we reach the checks
no "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"; has "regressed"

t "G2 tolerates a check that already fails, as long as it hasn't gotten worse"
mkrepo; mktask x
printf 'make_test_lines = 2\n' >> .plumb.toml   # "tests ok" + make's own "Error 1" line
printf 'lint:\n\t@echo lint ok\ntest:\n\t@echo tests ok; exit 1\n' > Makefile
git add -A; git commit -qm mk
echo '# ok' >> src/app.sh
ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"; has "within baseline"

t "G2 refuses (exit 2) when a discovered check has no recorded baseline"
mkrepo; mktask x
rm .plumb.toml
echo '# ok' >> src/app.sh
rc 2 "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"
has "no recorded baseline"; has "plumb init"

t "G2 refuses an attempt to widen the baseline in an uncommitted change"
mkrepo; mktask x
edit .plumb.toml "make_lint_lines = 1" "make_lint_lines = 5"
echo '# ok' >> src/app.sh
rc 2 "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"
has "baseline widened"; has "make_lint_lines"; has "may only decrease"

t "G2 allows a baseline decrease (a real cleanup) in an uncommitted change"
mkrepo; mktask x
edit .plumb.toml "make_lint_lines = 1" "make_lint_lines = 0"
echo '# ok' >> src/app.sh
ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"

t "G2 fails when coverage drops below its recorded baseline"
mkrepo; mktask x
printf 'make_test_coverage = 90\n' >> .plumb.toml
cat > Makefile <<'EOF'
lint:
	@echo lint ok
test:
	@echo "Coverage: 80%"
EOF
git add -A; git commit -qm mk
echo '# ok' >> src/app.sh
no "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"; has "coverage dropped"

t "G2 passes when coverage meets or exceeds its recorded baseline"
mkrepo; mktask x
printf 'make_test_coverage = 90\n' >> .plumb.toml
cat > Makefile <<'EOF'
lint:
	@echo lint ok
test:
	@echo "Coverage: 95%"
EOF
git add -A; git commit -qm mk
echo '# ok' >> src/app.sh
ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"

t "G2 refuses an attempt to shrink a coverage baseline in an uncommitted change"
mkrepo; mktask x
printf 'make_test_coverage = 90\n' >> .plumb.toml
git add -A; git commit -qm cov
edit .plumb.toml "make_test_coverage = 90" "make_test_coverage = 50"
echo '# ok' >> src/app.sh
rc 2 "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"
has "may only increase"

t "G2 passes in-scope, in-budget work and runs the checks"
mkrepo; mktask x; echo '# ok' >> src/app.sh
ok "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"
has "make lint — passed"; has "make test — passed"
filehas .tasks/x/report/g2-check-make_lint.log "lint ok"   # output kept on disk, not on screen

# A baselined check can be hundreds of already-accepted violations. Printing
# them next to the one check that failed is what made a G2 failure unreadable.
t "G2 prints the failing check's output, not a passing one's"
mkrepo notool; mktask x
printf 'lint:\n\t@echo ACCEPTED-NOISE; echo ACCEPTED-NOISE2; exit 1\ntest:\n\t@echo REAL-FAILURE; exit 1\n' > Makefile
printf '[baseline]\nmake_lint_lines = 3\nmake_test_lines = 0\n' > .plumb.toml
git add -A; git commit -qm mk
echo '# ok' >> src/app.sh
no "$G/g2-diff.sh" "$PWD/.tasks/x" "$PWD"
has "REAL-FAILURE"                                          # the regression is shown
if printf '%s' "$OUT" | grep -q "ACCEPTED-NOISE"; then fail "a within-baseline check dumped its output"; else pass; fi
has "regressed past baseline:"; has "make test"             # the failure is named

# ---------- G2.5 ----------
t "G2.5 refuses a missing review"
mkrepo; mktask x
no "$G/g25-review.sh" "$PWD/.tasks/x" "$PWD"; has "not found"

t "G2.5 refuses a review with no VERDICT"
mkrepo; mktask x; echo "looks fine" > .tasks/x/report/review.md
no "$G/g25-review.sh" "$PWD/.tasks/x" "$PWD"; has "no 'VERDICT:'"

t "G2.5 fails on blocking"
mkrepo; mktask x; printf '# R\n\nVERDICT: blocking\n' > .tasks/x/report/review.md
no "$G/g25-review.sh" "$PWD/.tasks/x" "$PWD"

t "G2.5 fails on concerns when review_blocking=true (default)"
mkrepo; mktask x; printf '# R\n\nVERDICT: concerns\n' > .tasks/x/report/review.md
no "$G/g25-review.sh" "$PWD/.tasks/x" "$PWD"

t "G2.5 passes concerns when review_blocking=false, warns"
mkrepo; mktask x; printf 'review_blocking = false\n' >> .plumb.toml
printf '# R\n\nVERDICT: concerns\n' > .tasks/x/report/review.md
ok "$G/g25-review.sh" "$PWD/.tasks/x" "$PWD"; has "non-blocking"

t "G2.5 parses decorated verdicts (bold, header, mixed case)"
mkrepo; mktask x; printf '# R\n\n**VERDICT: pass**\n' > .tasks/x/report/review.md
ok "$G/g25-review.sh" "$PWD/.tasks/x" "$PWD"
printf '# R\n\n## Verdict: blocking\n' > .tasks/x/report/review.md
no "$G/g25-review.sh" "$PWD/.tasks/x" "$PWD"

t "G2.5 passes on pass and logs the verdict event"
mkrepo; mktask x; printf '# R\n\nVERDICT: pass\n' > .tasks/x/report/review.md
ok "$G/g25-review.sh" "$PWD/.tasks/x" "$PWD"
filehas .tasks/x/report/events.jsonl '"phase":"review-verdict","verdict":"pass"'

# ---------- G3 ----------
t "G3 refuses to run before the machine gates have passed"
mkrepo; mktask x
touch .tasks/x/report/g0.pass .tasks/x/report/g1.pass .tasks/x/report/g2.pass
no "$G/g3-human.sh" "$PWD/.tasks/x" "$PWD" < /dev/null; has "gate g2.5 has not passed"

t "G3 refuses without a TTY — human review is never automated"
mkrepo; mktask x
touch .tasks/x/report/g0.pass .tasks/x/report/g1.pass .tasks/x/report/g2.pass .tasks/x/report/g2.5.pass
no "$G/g3-human.sh" "$PWD/.tasks/x" "$PWD" < /dev/null; has "interactive"
