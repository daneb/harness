# shellcheck shell=bash
# Adapter contract: config generation, role inlining, ANSI stripping, events.

t "kiro planner: role inlined, ANSI stripped, event emitted"
mkrepo; mktask x; mkstub_kiro
ok env PATH="$TESTTMP/bin:$PATH" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  "$A/kiro.sh" planner "$PWD/.tasks/x" "$PWD"
filehas .tasks/x/PLAN.md "## Task: x"
if grep -q "$(printf '\033')" .tasks/x/PLAN.md; then fail "ANSI escapes survived in PLAN.md"; else pass; fi
filehas .tasks/x/report/events.jsonl '"adapter":"kiro"'
filehas .tasks/x/report/events.jsonl '"credits":1.25'
has "used 1.25 credits"                                  # per-run cost on stderr
hasfile .tasks/x/report/planner-transcript.kiro.txt

t "kiro planner/reviewer agent configs are read-only"
mkrepo; mktask x; mkstub_kiro
ok env PATH="$TESTTMP/bin:$PATH" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  "$A/kiro.sh" planner "$PWD/.tasks/x" "$PWD"
ok python3 -c "
import json,sys
c=json.load(open('$TESTTMP/kagents/plumb-planner.json'))
assert c['name'] == 'plumb-planner', 'name field is REQUIRED by kiro-cli'
assert 'write' not in c['tools'], c['tools']
assert 'shell' not in c['allowedTools'], 'trusted shell voids allowedCommands'
assert 'allowedCommands' in c['toolsSettings']['shell']
"

t "one run regenerates every role config, all with the required name field"
mkrepo; mktask x; mkstub_kiro
ok env PATH="$TESTTMP/bin:$PATH" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  "$A/kiro.sh" planner "$PWD/.tasks/x" "$PWD"
ok python3 -c "
import json
for r in ['planner','implementer','reviewer','spec-critic','spec-splitter']:
    c = json.load(open('$TESTTMP/kagents/plumb-%s.json' % r))
    assert c['name'] == 'plumb-' + r, r
"

t "another agent's invalid config does not kill this run"
mkrepo; mktask x
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
echo "Error: Json supplied at /home/u/.kiro/agents/plumb-spec-critic.json is invalid: missing field name" >&2
printf '# PLAN — x\n\n## Task: x\nScope:\n- src/app.sh\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
ok env PATH="$TESTTMP/bin:$PATH" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  "$A/kiro.sh" planner "$PWD/.tasks/x" "$PWD"

t "kiro adapter refuses output when the agent config fails to load"
mkrepo; mktask x
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
echo "Error: no agent with name plumb-planner found. Falling back to user specified default" >&2
printf '# PLAN — x\n\n## Task: x\nScope:\n- src/app.sh\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
no env PATH="$TESTTMP/bin:$PATH" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  "$A/kiro.sh" planner "$PWD/.tasks/x" "$PWD"
has "permissions were NOT applied"

t "kiro implementer config allows write, denies commit/push"
mkrepo; mktask x; mkstub_kiro
ok env PATH="$TESTTMP/bin:$PATH" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  "$A/kiro.sh" implementer "$PWD/.tasks/x" "$PWD"
ok python3 -c "
import json
c=json.load(open('$TESTTMP/kagents/plumb-implementer.json'))
assert 'write' in c['tools']
assert 'shell' not in c['allowedTools'], 'trusted shell voids deniedCommands'
assert any('git commit' in d for d in c['toolsSettings']['shell']['deniedCommands'])
assert any(d.startswith('npm') for d in c['toolsSettings']['shell']['allowedCommands'])
"

t "kiro reviewer honors cross-model override"
mkrepo; mktask x; mkstub_kiro
ok env PATH="$TESTTMP/bin:$PATH" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  PLUMB_REVIEWER_MODEL=some-model "$A/kiro.sh" reviewer "$PWD/.tasks/x" "$PWD"
filehas "$TESTTMP/kagents/plumb-reviewer.json" '"model": "some-model"'
filehas .tasks/x/report/review.md "VERDICT: pass"

t "kiro adapter dies clearly when the binary is missing"
mkrepo; mktask x
no env PATH="/usr/bin:/bin" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  "$A/kiro.sh" planner "$PWD/.tasks/x" "$PWD"
has "not found"

t "claude planner: stream parsed, artifact written, usage event emitted"
mkrepo; mktask x; mkstub_claude
ok env PATH="$TESTTMP/bin:$PATH" "$A/claude.sh" planner "$PWD/.tasks/x" "$PWD"
filehas .tasks/x/PLAN.md "## Task: x"
filehas .tasks/x/report/events.jsonl '"model": "claude-stub"'
filehas .tasks/x/report/events.jsonl '"cost_usd": 0.01'
has "used \$0.0100"                                       # per-run cost on stderr
hasfile .tasks/x/report/planner-transcript.jsonl

t "claude implementer enables the sandbox by default: confined writes, no network"
mkrepo; mktask x
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/claude" <<'EOF'
#!/bin/bash
printf '%s\n' "$@" > "$CCAP"
cat <<'J'
{"type":"system","subtype":"init","model":"claude-stub"}
{"type":"result","subtype":"success","is_error":false,"num_turns":1,"duration_ms":7,"total_cost_usd":0.01,"usage":{"input_tokens":2,"output_tokens":3},"result":"ok"}
J
EOF
chmod +x "$TESTTMP/bin/claude"
ok env PATH="$TESTTMP/bin:$PATH" CCAP="$TESTTMP/argv.txt" \
  "$A/claude.sh" implementer "$PWD/.tasks/x" "$PWD"
has "sandbox: enabled"
filehas "$TESTTMP/argv.txt" "--settings"
settings=$(grep -A1 -- "--settings" "$TESTTMP/argv.txt" | tail -1)
ok python3 -c "
import json,sys
c = json.loads(sys.argv[1])['sandbox']
assert c['enabled'] is True
assert c['failIfUnavailable'] is True
assert c['allowUnsandboxedCommands'] is False
assert c['network']['strictAllowlist'] is True
assert c['network']['allowedDomains'] == []
" "$settings"

t "claude implementer sandbox allowlist comes from PLUMB_SANDBOX_DOMAINS"
mkrepo; mktask x
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/claude" <<'EOF'
#!/bin/bash
printf '%s\n' "$@" > "$CCAP"
cat <<'J'
{"type":"system","subtype":"init","model":"claude-stub"}
{"type":"result","subtype":"success","is_error":false,"num_turns":1,"duration_ms":7,"total_cost_usd":0.01,"usage":{"input_tokens":2,"output_tokens":3},"result":"ok"}
J
EOF
chmod +x "$TESTTMP/bin/claude"
ok env PATH="$TESTTMP/bin:$PATH" CCAP="$TESTTMP/argv.txt" PLUMB_SANDBOX_DOMAINS="pypi.org registry.npmjs.org" \
  "$A/claude.sh" implementer "$PWD/.tasks/x" "$PWD"
settings=$(grep -A1 -- "--settings" "$TESTTMP/argv.txt" | tail -1)
ok python3 -c "
import json,sys
d = json.loads(sys.argv[1])['sandbox']['network']['allowedDomains']
assert d == ['pypi.org', 'registry.npmjs.org'], d
" "$settings"

t "PLUMB_SANDBOX=off disables the sandbox for the implementer"
mkrepo; mktask x
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/claude" <<'EOF'
#!/bin/bash
printf '%s\n' "$@" > "$CCAP"
cat <<'J'
{"type":"system","subtype":"init","model":"claude-stub"}
{"type":"result","subtype":"success","is_error":false,"num_turns":1,"duration_ms":7,"total_cost_usd":0.01,"usage":{"input_tokens":2,"output_tokens":3},"result":"ok"}
J
EOF
chmod +x "$TESTTMP/bin/claude"
ok env PATH="$TESTTMP/bin:$PATH" CCAP="$TESTTMP/argv.txt" PLUMB_SANDBOX=off \
  "$A/claude.sh" implementer "$PWD/.tasks/x" "$PWD"
if grep -qF -- "--settings" "$TESTTMP/argv.txt"; then fail "--settings passed while sandbox disabled"; else pass; fi
has "sandbox: disabled"

t "doctor reports sandbox status from the shared sandbox_status function"
mkrepo
run plumb doctor
has "$(sandbox_status)"   # doctor must never re-derive this independently

t "doctor names the sandbox as disabled when PLUMB_SANDBOX=off"
mkrepo
PLUMB_SANDBOX=off run plumb doctor
has "sandbox.*disabled"

t "doctor names the kiro sandbox gap explicitly"
mkrepo; mkstub_kiro
PATH="$TESTTMP/bin:$PATH" PLUMB_ADAPTER=kiro run plumb doctor
if [ "$RC" -eq 0 ]; then pass; else fail "doctor failed on healthy kiro setup"; fi
has "no native sandbox equivalent"

# Regression: adding the heartbeat put the agent in its own process group and
# the watcher in an ignore-SIGINT background job, so ^C returned the prompt
# while both kept running and the watcher kept printing into the user's shell.
# Run in the FOREGROUND and signal with INT — a backgrounded adapter has SIGINT
# ignored, which would make this pass for the wrong reason.
t "an interrupt stops the agent and its watcher, not just the wrapper"
mkrepo; mktask x
mkdir -p "$TESTTMP/bin"
printf '#!/bin/bash\nsleep 200\n' > "$TESTTMP/bin/claude"; chmod +x "$TESTTMP/bin/claude"
( sleep 3; pkill -INT -f "claude.sh planner" ) &
PATH="$TESTTMP/bin:$PATH" PLUMB_HEARTBEAT_SECS=1 \
  rc 130 "$A/claude.sh" planner "$PWD/.tasks/x" "$PWD"
has "interrupted — agent stopped"
sleep 1
if pgrep -f "sleep 200" >/dev/null 2>&1; then fail "agent survived the interrupt"; else pass; fi
pkill -f "sleep 200" 2>/dev/null || true

# The 13-minute run: every sandboxed dotnet command reached NuGet and was
# blackholed into a timeout. The allowlist is now derived from the toolchain.
t "the sandbox allowlist is derived from the repo's own toolchain"
mkrepo
printf '<Project/>\n' > App.csproj
run plumb doctor
has "sandbox allowlist"; has "api.nuget.org"
has "sandbox loopback"

t "declared domains and derived registries are unioned, not replaced"
mkrepo
printf '<Project/>\n' > App.csproj
printf 'sandbox_allowed_domains = "nuget.mycorp.internal"\n' >> .plumb.toml
run plumb doctor
has "nuget.mycorp.internal"; has "api.nuget.org"

t "a repo whose toolchain needs no registry gets an empty allowlist"
mkrepo notool
git add -A; git commit -qm bare --allow-empty
run plumb doctor
has "needs no registry"

t "toolchain_domains maps each ecosystem to its registry"
mkrepo notool
printf '<Project/>\n' > App.csproj;        run echo "$(toolchain_domains "$PWD")"; has "api.nuget.org"
printf '[package]\n' > Cargo.toml;         run echo "$(toolchain_domains "$PWD")"; has "crates.io"
printf 'module x\n' > go.mod;              run echo "$(toolchain_domains "$PWD")"; has "proxy.golang.org"
printf '{}\n' > package-lock.json;         run echo "$(toolchain_domains "$PWD")"; has "registry.npmjs.org"

# Binding is not connecting: allowLocalBinding lets testhost listen, but
# vstest.console cannot dial it, so `dotnet test` cannot run sandboxed at all.
t "doctor names the checks the sandbox cannot run, and how to let them run"
mkrepo notool
printf '<Project/>\n' > App.csproj
printf '[baseline]\ndotnet_build_lines = 1\ndotnet_test_lines = 1\n' > .plumb.toml
run plumb doctor
has "sandbox blocked checks"; has "dotnet test"; has "sandbox_excluded_commands"

t "declaring the exclusion silences the warning and reaches the sandbox settings"
mkrepo notool
printf '<Project/>\n' > App.csproj
printf 'sandbox_excluded_commands = "dotnet test"\n' > .plumb.toml
run plumb doctor
has "sandbox exclusions"
if printf '%s' "$OUT" | grep -q "blocked checks"; then fail "warned despite a declared exclusion"; else pass; fi

t "the implementer is told by name which checks it cannot run"
mkrepo; mktask x
printf '<Project/>\n' > App.csproj
git add -A; git commit -qm dn
touch .tasks/x/report/g0.pass .tasks/x/report/g1.pass
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/claude" <<'EOF'
#!/bin/bash
printf '%s\n' "$@" > "$CCAP"
cat <<'J'
{"type":"system","subtype":"init","model":"claude-stub"}
{"type":"result","subtype":"success","is_error":false,"num_turns":1,"duration_ms":7,"total_cost_usd":0.01,"usage":{},"result":"ok"}
J
EOF
chmod +x "$TESTTMP/bin/claude"
printf '#!/bin/bash\nexit 0\n' > "$TESTTMP/bin/dotnet"; chmod +x "$TESTTMP/bin/dotnet"
PATH="$TESTTMP/bin:$PATH" CCAP="$TESTTMP/argv.txt" run plumb implement x
filehas "$TESTTMP/argv.txt" "CANNOT run inside your sandbox"
filehas "$TESTTMP/argv.txt" "dotnet test"
has "sandbox: cannot run"

t "an excluded command reaches the sandbox settings and drops the prompt warning"
mkrepo; mktask x
printf '<Project/>\n' > App.csproj
printf 'sandbox_excluded_commands = "dotnet test"\n' >> .plumb.toml
git add -A; git commit -qm dn
touch .tasks/x/report/g0.pass .tasks/x/report/g1.pass
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/claude" <<'EOF'
#!/bin/bash
printf '%s\n' "$@" > "$CCAP"
cat <<'J'
{"type":"system","subtype":"init","model":"claude-stub"}
{"type":"result","subtype":"success","is_error":false,"num_turns":1,"duration_ms":7,"total_cost_usd":0.01,"usage":{},"result":"ok"}
J
EOF
chmod +x "$TESTTMP/bin/claude"
printf '#!/bin/bash\nexit 0\n' > "$TESTTMP/bin/dotnet"; chmod +x "$TESTTMP/bin/dotnet"
PATH="$TESTTMP/bin:$PATH" CCAP="$TESTTMP/argv.txt" run plumb implement x
settings=$(grep -A1 -- "--settings" "$TESTTMP/argv.txt" | tail -1)
ok python3 -c "
import json,sys
assert 'dotnet test' in json.loads(sys.argv[1])['sandbox']['excludedCommands'], sys.argv[1]
" "$settings"
if grep -q "CANNOT run inside your sandbox" "$TESTTMP/argv.txt"; then fail "warned about a command that is excluded"; else pass; fi

t "sandbox settings request local binding and a strict, deduped allowlist"
mkrepo
ok python3 -c "
import json,subprocess,sys
out = subprocess.run(['bash','-c',
  'source $PROOT/lib/common.sh; sandbox_settings_json \"api.nuget.org, api.nuget.org pypi.org\"'],
  capture_output=True, text=True).stdout
n = json.loads(out)['sandbox']['network']
assert n['allowLocalBinding'] is True, n
assert n['strictAllowlist'] is True, n
assert n['allowedDomains'] == ['api.nuget.org','pypi.org'], n['allowedDomains']
"

t "the implementer is handed the derived registries, not just the declared ones"
mkrepo; mktask x
printf '<Project/>\n' > App.csproj
git add -A; git commit -qm dn
touch .tasks/x/report/g0.pass .tasks/x/report/g1.pass
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/claude" <<'EOF'
#!/bin/bash
printf '%s\n' "$@" > "$CCAP"
cat <<'J'
{"type":"system","subtype":"init","model":"claude-stub"}
{"type":"result","subtype":"success","is_error":false,"num_turns":1,"duration_ms":7,"total_cost_usd":0.01,"usage":{},"result":"ok"}
J
EOF
chmod +x "$TESTTMP/bin/claude"
PATH="$TESTTMP/bin:$PATH" CCAP="$TESTTMP/argv.txt" run plumb implement x
settings=$(grep -A1 -- "--settings" "$TESTTMP/argv.txt" | tail -1)
ok python3 -c "
import json,sys
d = json.loads(sys.argv[1])['sandbox']['network']
assert 'api.nuget.org' in d['allowedDomains'], d
assert d['allowLocalBinding'] is True, d
" "$settings"

t "stream_result.py fails loud on an error result"
mkrepo
cat > ts.jsonl <<'EOF'
{"type":"system","subtype":"init","model":"m"}
{"type":"result","subtype":"success","is_error":true,"result":"Credit balance is too low","usage":{}}
EOF
no python3 "$PROOT/lib/stream_result.py" ts.jsonl ev.jsonl smoke
filehas ev.jsonl '"is_error": true'

t "stream_result.py fails when the transcript has no result"
mkrepo
printf '{"type":"system","subtype":"init","model":"m"}\n' > ts.jsonl
no python3 "$PROOT/lib/stream_result.py" ts.jsonl ev.jsonl smoke; has "no result event"

t "stream_result.py refuses an empty result rather than writing a blank artifact"
mkrepo
cat > ts.jsonl <<'EOF'
{"type":"system","subtype":"init","model":"m"}
{"type":"result","subtype":"success","is_error":false,"result":"   ","usage":{}}
EOF
no python3 "$PROOT/lib/stream_result.py" ts.jsonl ev.jsonl smoke; has "no output"

t "stream_result.py reports the agent's own words on a failed run"
mkrepo
cat > ts.jsonl <<'EOF'
{"type":"system","subtype":"init","model":"m"}
{"type":"result","subtype":"success","is_error":true,"api_error_status":400,"result":"Credit balance is too low","usage":{}}
EOF
no python3 "$PROOT/lib/stream_result.py" ts.jsonl ev.jsonl smoke
has "Credit balance is too low"; has "API 400"; has "transcript:"

# Regression: claude streams billing/auth/API failures as JSON on stdout, which
# the adapter redirects into the transcript. Aborting on its exit status left
# the human with a zero-byte report and no message at all.
t "claude adapter surfaces an agent failure instead of failing silently"
mkrepo; mktask x
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/claude" <<'EOF'
#!/bin/bash
cat <<'J'
{"type":"system","subtype":"init","model":"claude-stub"}
{"type":"assistant","message":{"content":[{"type":"text","text":"Credit balance is too low"}]},"error":"billing_error"}
{"type":"result","subtype":"success","is_error":true,"api_error_status":400,"duration_ms":689,"total_cost_usd":0,"result":"Credit balance is too low","usage":{}}
J
exit 1
EOF
chmod +x "$TESTTMP/bin/claude"
no env PATH="$TESTTMP/bin:$PATH" "$A/claude.sh" spec-critic "$PWD/.tasks/x" "$PWD"
has "Credit balance is too low"

t "spec-critic runs read-only and saves the critique"
mkrepo; mktask x; mkstub_kiro
ok env PATH="$TESTTMP/bin:$PATH" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  "$A/kiro.sh" spec-critic "$PWD/.tasks/x" "$PWD"
filehas .tasks/x/report/spec-review.md "ASSESSMENT:"
ok python3 -c "
import json
c=json.load(open('$TESTTMP/kagents/plumb-spec-critic.json'))
assert 'write' not in c['tools']
"

t "implementer prompt carries G3 feedback and prior review when present"
mkrepo; mktask x
echo "2026-07-09 — retry swallows timeouts" > .tasks/x/report/g3-feedback.md
printf '# R\n\nVERDICT: concerns\n' > .tasks/x/report/review.md
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '%s' "$5" > "$KCAP"
echo implemented
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
ok env PATH="$TESTTMP/bin:$PATH" KCAP="$TESTTMP/prompt.txt" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  "$A/kiro.sh" implementer "$PWD/.tasks/x" "$PWD"
filehas "$TESTTMP/prompt.txt" "g3-feedback.md"
filehas "$TESTTMP/prompt.txt" "review.md"

t "implementer prompt omits feedback pointers when none exist"
mkrepo; mktask x
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '%s' "$5" > "$KCAP"
echo implemented
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
ok env PATH="$TESTTMP/bin:$PATH" KCAP="$TESTTMP/prompt.txt" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  "$A/kiro.sh" implementer "$PWD/.tasks/x" "$PWD"
if grep -q "g3-feedback" "$TESTTMP/prompt.txt"; then fail "feedback pointer present without feedback"; else pass; fi

t "planner prompt carries DIRECTION.md and decisions/ when they exist"
mkrepo; mktask x
echo "# direction" > DIRECTION.md
mkdir -p decisions && echo "# past task" > decisions/2026-07-01-old.md
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '%s' "$5" > "$KCAP"
printf '# PLAN — x\n\n## Task: x\nScope:\n- src/app.sh\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
ok env PATH="$TESTTMP/bin:$PATH" KCAP="$TESTTMP/prompt.txt" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  "$A/kiro.sh" planner "$PWD/.tasks/x" "$PWD"
filehas "$TESTTMP/prompt.txt" "sequencing intent is DIRECTION.md"
filehas "$TESTTMP/prompt.txt" "previously merged tasks are in decisions/"

t "planner prompt omits cross-task pointers when neither exists"
mkrepo; mktask x
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
printf '%s' "$5" > "$KCAP"
printf '# PLAN — x\n\n## Task: x\nScope:\n- src/app.sh\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
ok env PATH="$TESTTMP/bin:$PATH" KCAP="$TESTTMP/prompt.txt" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  "$A/kiro.sh" planner "$PWD/.tasks/x" "$PWD"
if grep -q "sequencing intent is DIRECTION.md" "$TESTTMP/prompt.txt"; then fail "DIRECTION pointer without the file"; else pass; fi

t "plan_list parses scopes, symbols, and (new) markers"
mkrepo; mktask x
edit .tasks/x/PLAN.md "- src/app.sh" "- src/app.sh
- src/other.sh (new)"
run plan_list .tasks/x/PLAN.md scope
has "src/app.sh"; has "src/other.sh (new)"
run plan_list .tasks/x/PLAN.md sym
has "greet"

t "is_test_file heuristic"
ok is_test_file "src/__tests__/x.ts"
ok is_test_file "tests/foo.sh"
ok is_test_file "src/thing.test.ts"
ok is_test_file "pkg/util_test.go"
ok is_test_file "test_main.py"
ok is_test_file "HappyFrog.Tests/ThemeTests.cs"     # .NET: the 117 lines G2 miscounted
ok is_test_file "src/FooTest.java"
ok is_test_file "MyProj.Tests/Helpers.cs"
no is_test_file "src/Latest.cs"                     # capital T is what keeps these out
no is_test_file "src/contest.go"
no is_test_file "docs/ReleaseNotes.md"
no is_test_file "src/app.sh"
no is_test_file "contest.py"

t "an agent run never inherits the caller's stdin (SIGTTIN wedge, 2026-08-11)"
# `set -m` puts the agent in its own process group; a background process group
# that touches the controlling terminal is STOPPED by the kernel. Both adapters
# redirect stdin from /dev/null so the agent can never reach the tty. This test
# hands the run a live stdin and asserts the agent saw EOF, not the data.
mkrepo; mktask x
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/kiro-cli" <<'EOF'
#!/bin/bash
if IFS= read -r line; then echo "STDIN:$line" > "$SCAP"; else echo "STDIN:closed" > "$SCAP"; fi
printf '# PLAN — x\n\n## Task: x\nScope:\n- src/app.sh\n'
EOF
chmod +x "$TESTTMP/bin/kiro-cli"
# Not `run`: each element of a pipeline is a subshell, so a piped `run` sets
# OUT/RC in a child and the caller reads the PREVIOUS test's values.
if printf 'LEAKED\n' | env PATH="$TESTTMP/bin:$PATH" KIRO_AGENT_DIR="$TESTTMP/kagents" \
     SCAP="$TESTTMP/stdin.txt" "$A/kiro.sh" planner "$PWD/.tasks/x" "$PWD" >/dev/null 2>&1
then pass; else fail "kiro planner failed with stdin attached"; fi
filehas "$TESTTMP/stdin.txt" "STDIN:closed"

t "the claude adapter closes stdin for the same reason"
mkrepo; mktask x
mkdir -p "$TESTTMP/bin"
cat > "$TESTTMP/bin/claude" <<'EOF'
#!/bin/bash
if IFS= read -r line; then echo "STDIN:$line" > "$SCAP"; else echo "STDIN:closed" > "$SCAP"; fi
cat <<'J'
{"type":"result","subtype":"success","is_error":false,"num_turns":1,"duration_ms":7,"total_cost_usd":0.01,"result":"# PLAN — x\n\n## Task: x\nScope:\n- src/app.sh\n"}
J
EOF
chmod +x "$TESTTMP/bin/claude"
if printf 'LEAKED\n' | env PATH="$TESTTMP/bin:$PATH" SCAP="$TESTTMP/stdin2.txt" \
     "$A/claude.sh" planner "$PWD/.tasks/x" "$PWD" >/dev/null 2>&1
then pass; else fail "claude planner failed with stdin attached"; fi
filehas "$TESTTMP/stdin2.txt" "STDIN:closed"

t "agent_model applies to every kiro role; reviewer_model still wins for the reviewer"
mkrepo; mktask x; mkstub_kiro
ok env PATH="$TESTTMP/bin:$PATH" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  PLUMB_AGENT_MODEL="auto" PLUMB_REVIEWER_MODEL="big-model" \
  "$A/kiro.sh" planner "$PWD/.tasks/x" "$PWD"
filehas "$TESTTMP/kagents/plumb-planner.json" '"model": "auto"'
filehas "$TESTTMP/kagents/plumb-spec-critic.json" '"model": "auto"'
filehas "$TESTTMP/kagents/plumb-reviewer.json" '"model": "big-model"'

t "no agent_model leaves the model unset, as before"
mkrepo; mktask x; mkstub_kiro
ok env PATH="$TESTTMP/bin:$PATH" KIRO_AGENT_DIR="$TESTTMP/kagents" \
  "$A/kiro.sh" planner "$PWD/.tasks/x" "$PWD"
run cat "$TESTTMP/kagents/plumb-planner.json"
if printf '%s' "$OUT" | grep -q '"model"'; then fail "model key written with no agent_model: $OUT"; else pass; fi
