#!/usr/bin/env bash
# Shared helpers, sourced by bin/plumb, gates/*, adapters/*.
# Requires bash 3.2+ (macOS default). No mapfile, no assoc arrays.

PLUMB_HOME="${PLUMB_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

die()  { echo "plumb: $*" >&2; exit 1; }
info() { echo "==> $*"; }

repo_root() {
  local d="${1:-.}" gitdir
  git -C "$d" rev-parse >/dev/null 2>&1 \
    || die "not inside a git repository (plumb requires git)"
  # Parent of the shared .git dir = the MAIN worktree, so task metadata (.tasks/)
  # is canonical there whether plumb is run from main or a linked worktree —
  # a task is always looked up in one place, not wherever you happen to stand.
  gitdir=$(cd "$d" && cd "$(git rev-parse --git-common-dir)" && pwd)
  dirname "$gitdir"
}

# cfg <repo_root> <key> <default> — flat-key lookup in .plumb.toml (falls
# back to a legacy .harness.toml, read but never written — 'plumb doctor
# --fix' migrates it). Last match wins when a key repeats — a later stanza
# overriding an earlier one (e.g. a baseline recorded once, tuned later).
cfg() {
  local f="$1/.plumb.toml" v=""
  [ -f "$f" ] || f="$1/.harness.toml"
  if [ -f "$f" ]; then
    v=$(sed -nE "s/^[[:space:]]*$2[[:space:]]*=[[:space:]]*\"?([^\"#]*)\"?.*/\1/p" "$f" \
        | tail -1 | sed 's/[[:space:]]*$//')
  fi
  echo "${v:-$3}"
}

# agent_watch <agent-pid> <transcript> <label> — background progress reporter.
# An agent's stdout IS the transcript file, so without this the human sees
# nothing for the length of the run and cannot tell work from a wedge. Prints
# elapsed time and the most recent tool to stderr every PLUMB_HEARTBEAT_SECS.
# Polls in 1s steps and exits on its own the moment the agent does: a watcher
# sleeping on a long interval outlives its run and holds stderr open, which
# hangs anything reading that pipe.
agent_watch() {
  local pid="$1" tsf="$2" label="$3" every="${PLUMB_HEARTBEAT_SECS:-30}" parent=$$
  case "$every" in ''|*[!0-9]*) return 0 ;; esac
  [ "$every" -gt 0 ] || return 0
  (
    i=0
    # Also stops when the adapter itself is gone. A disowned background job
    # ignores SIGINT and never gets SIGHUP, so without this an orphaned watcher
    # outlives the run and keeps printing into the user's shell forever.
    while kill -0 "$pid" 2>/dev/null && kill -0 "$parent" 2>/dev/null; do
      sleep 1; i=$((i + 1))
      [ $((i % every)) -eq 0 ] || continue
      last=$(tail -c 200000 "$tsf" 2>/dev/null \
             | grep -oE '"name":"[A-Za-z_]+"' | tail -1 | cut -d'"' -f4 || true)
      printf '    … %s %dm%02ds%s\n' "$label" $((i / 60)) $((i % 60)) \
        "${last:+ — last tool: $last}" >&2
    done
  ) &
  # Published as a global, never echoed: capturing it with $(...) would block
  # the caller until the watcher exits, and `wait` would then run against an
  # already-reaped PID and return 127.
  AGENT_WATCH_PID=$!
  # Disowned so stopping it stays silent — bash announces a killed job by
  # dumping the whole subshell body, which would bury the agent's own result.
  disown "$AGENT_WATCH_PID" 2>/dev/null || true
}

# agent_unwatch — stop the current watcher immediately. It self-exits within a
# second anyway, but that second is long enough to print a progress tick
# underneath the finished run's result.
agent_unwatch() {
  [ -n "${AGENT_WATCH_PID:-}" ] && kill "$AGENT_WATCH_PID" 2>/dev/null
  AGENT_WATCH_PID=""
  return 0
}

# agent_deadline <agent-pid> <secs> — terminate a run that has clearly wedged.
# 0 disables. Same 1s-poll shape, and for the same reason.
agent_deadline() {
  local pid="$1" secs="$2" parent=$$
  case "$secs" in ''|*[!0-9]*) return 0 ;; esac
  [ "$secs" -gt 0 ] || return 0
  (
    i=0
    while kill -0 "$pid" 2>/dev/null && kill -0 "$parent" 2>/dev/null \
          && [ "$i" -lt "$secs" ]; do
      sleep 1; i=$((i + 1))
    done
    if [ "$i" -ge "$secs" ]; then
      echo "plumb: agent exceeded agent_timeout_secs=$secs — terminating" >&2
      # The PID is the wrapper subshell, not the CLI it forked. Signal the
      # whole process group (callers launch under `set -m`, making the job a
      # group leader) — killing only the wrapper leaves the agent running and
      # holding the caller's stderr, which is worse than not killing at all.
      kill -TERM "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null
    fi
  ) &
}

# agent_stop <agent-pid> — stop the watcher and the whole agent process group.
agent_stop() {
  agent_unwatch
  kill -TERM "-$1" 2>/dev/null || kill -TERM "$1" 2>/dev/null
  return 0
}

# agent_trap_interrupt <agent-pid> — make ^C mean what it says. The agent runs
# in its own process group (set -m), so the terminal's SIGINT reaches only the
# foreground group and never the agent; a background job in a non-interactive
# shell has SIGINT ignored besides. Without this, ^C returns the prompt while
# the agent keeps burning tokens and the watcher keeps printing over it.
# Clear it with agent_untrap once the run has been waited on.
agent_trap_interrupt() {
  # shellcheck disable=SC2064  # expand the pid NOW, not when the trap fires
  trap "agent_stop $1; echo 'plumb: interrupted — agent stopped' >&2; exit 130" INT TERM
}
agent_untrap() { trap - INT TERM; }

# verdict_of <file> <keyword> — value of the last "<keyword>: <value>" line,
# lowercased, tolerating markdown decoration (**VERDICT: pass**, ## Verdict:).
# One parser for every structured agent conclusion: G2.5's VERDICT and the spec
# critic's ASSESSMENT must never drift apart in what they accept.
verdict_of() {
  tr '[:upper:]' '[:lower:]' < "$1" \
    | sed -nE "s/^[^a-z]*$2[[:space:]]*:[[:space:]]*([a-z-]+).*/\1/p" \
    | tail -1 || true
}

# render <file.md> — show markdown readably: glow → bat → plain cat.
# Only when stdout is a terminal. Redirected or piped output must be plain
# markdown, not ANSI — and a pretty renderer with nowhere to draw can block
# waiting on a terminal that isn't there, hanging the whole command.
render() {
  if [ ! -t 1 ]; then cat "$1"
  elif command -v glow >/dev/null 2>&1; then glow -w "${COLUMNS:-100}" "$1"
  elif command -v bat >/dev/null 2>&1; then bat --style=plain --language=md --paging=never "$1"
  else cat "$1"; fi
}

# discover_checks <repo_root> — the repo's own quality bar, one command per line.
# Never supplies a default toolchain; empty output means G2 must refuse.
discover_checks() {
  local d="$1" t
  if [ -f "$d/package.json" ]; then
    # Root scripts, declared npm/yarn workspaces, and one-level-deep sub-packages
    # (monorepos often keep the real toolchain below the root).
    python3 - "$d" <<'PY'
import glob, json, os, sys
root = sys.argv[1]
def scripts(p):
    try:
        return json.load(open(os.path.join(p, "package.json"))).get("scripts", {})
    except Exception:
        return {}
wanted = ("lint", "typecheck", "test")
for s in wanted:
    if s in scripts(root):
        print("npm run %s" % s)
ws = json.load(open(os.path.join(root, "package.json"))).get("workspaces", [])
if isinstance(ws, dict):
    ws = ws.get("packages", [])
members = set()
for pat in list(ws) + ["*"]:
    for m in glob.glob(os.path.join(root, pat)):
        rel = os.path.relpath(m, root)
        if rel.startswith("node_modules") or rel == ".":
            continue
        if os.path.isfile(os.path.join(m, "package.json")):
            members.add(rel)
for m in sorted(members):
    for s in wanted:
        if s in scripts(os.path.join(root, m)):
            print("npm --prefix %s run %s" % (m, s))
PY
  fi
  if [ -f "$d/Makefile" ]; then
    for t in lint typecheck test; do
      if grep -qE "^$t:" "$d/Makefile"; then echo "make $t"; fi
    done
  fi
  if [ -f "$d/justfile" ] || [ -f "$d/Justfile" ]; then
    for t in lint typecheck test; do
      if just --justfile "$d"/[jJ]ustfile --show "$t" >/dev/null 2>&1; then echo "just $t"; fi
    done
  fi
  if [ -f "$d/Cargo.toml" ]; then
    if cargo clippy --version >/dev/null 2>&1; then echo "cargo clippy --quiet -- -D warnings"; fi
    echo "cargo test --quiet"
  fi
  if [ -f "$d/go.mod" ]; then
    echo "go vet ./..."
    echo "go test ./..."
  fi
  # A .sln is targeted explicitly: a stray .csproj alongside it (a project
  # dotnet would otherwise also find) makes the bare command ambiguous and
  # dotnet refuses to guess. Only the .csproj-only case leaves it implicit,
  # where a single project resolves unambiguously. First .sln wins if several exist.
  if ls "$d"/*.sln >/dev/null 2>&1; then
    sln=$(basename "$(find "$d" -maxdepth 1 -name '*.sln' -print -quit)")
    echo "dotnet build \"$sln\""
    echo "dotnet test \"$sln\""
    dotnet format --version >/dev/null 2>&1 && echo "dotnet format \"$sln\" --verify-no-changes"
  elif ls "$d"/*.csproj >/dev/null 2>&1; then
    echo "dotnet build"
    echo "dotnet test"
    dotnet format --version >/dev/null 2>&1 && echo "dotnet format --verify-no-changes"
  fi
  if [ -f "$d/pyproject.toml" ]; then
    if grep -q '\[tool\.ruff' "$d/pyproject.toml"; then echo "ruff check ."; fi
    if grep -q '\[tool\.mypy' "$d/pyproject.toml"; then echo "mypy ."; fi
    if grep -q '\[tool\.pytest' "$d/pyproject.toml"; then echo "pytest -q"; fi
  fi
  if [ -f "$d/ruff.toml" ]; then echo "ruff check ."; fi
  if [ -f "$d/pytest.ini" ]; then echo "pytest -q"; fi
}

# lockfile_manifest <path> — the manifest a lockfile derives from (same dir),
# or nothing if the path is not a lockfile. A lockfile is in scope iff its
# manifest is: derived output rides with its source, and never counts toward
# the diff budget (machine-generated, reviewed by provenance not by line).
lockfile_manifest() {
  local d b m=""
  d=$(dirname "$1"); b=$(basename "$1")
  case "$b" in
    package-lock.json|npm-shrinkwrap.json|yarn.lock|pnpm-lock.yaml|bun.lockb) m="package.json" ;;
    Cargo.lock)   m="Cargo.toml" ;;
    go.sum)       m="go.mod" ;;
    poetry.lock|uv.lock) m="pyproject.toml" ;;
    Pipfile.lock) m="Pipfile" ;;
    Gemfile.lock) m="Gemfile" ;;
    composer.lock) m="composer.json" ;;
  esac
  [ -n "$m" ] || return 0
  case "$d" in .) echo "$m" ;; *) echo "$d/$m" ;; esac
}

# diff_adds <workdir> — "product_adds test_adds doc_adds deletions" for the
# uncommitted diff (tracked numstat + untracked file lines), excluding plumb
# metadata and lockfiles. The single source of change-counting: G2's budget
# and loc. Docs (*.md) are their own category, never product — a size cap
# that counts markdown teaches nothing and blocks nothing worth blocking.
diff_adds() {
  local d="$1" p=0 t=0 doc=0 del=0 a dl f n
  while read -r a dl f; do
    [ -n "$f" ] || continue
    case "$a" in ''|*[!0-9]*) continue ;; esac
    case "$f" in .tasks/*|decisions/*|.plumb.toml|.harness.toml) continue ;; esac
    [ -n "$(lockfile_manifest "$f")" ] && continue
    del=$((del + dl))
    case "$f" in
      *.md) doc=$((doc + a)) ;;
      *) if is_test_file "$f"; then t=$((t + a)); else p=$((p + a)); fi ;;
    esac
  done <<EOF
$(git -C "$d" diff HEAD --numstat 2>/dev/null)
EOF
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    case "$f" in .tasks/*|decisions/*|.plumb.toml|.harness.toml) continue ;; esac
    [ -f "$d/$f" ] || continue
    [ -n "$(lockfile_manifest "$f")" ] && continue
    n=$(wc -l < "$d/$f")
    case "$f" in
      *.md) doc=$((doc + n)) ;;
      *) if is_test_file "$f"; then t=$((t + n)); else p=$((p + n)); fi ;;
    esac
  done <<EOF
$(git -C "$d" ls-files --others --exclude-standard 2>/dev/null | sed -e 's/^"//' -e 's/"$//')
EOF
  echo "$p $t $doc $del"
}

# is_test_file <repo-relative path> — heuristic shared by the G2 diff budget
# (test lines are exempt: a size cap must never discourage tests) and any
# future test-efficacy checks.
is_test_file() {
  case "$1" in
    */__tests__/*|__tests__/*|*/tests/*|tests/*|*/test/*|test/*|*/spec/*|spec/*) return 0 ;;
    *.test.*|*.spec.*|*_test.*|*_spec.*) return 0 ;;
    test_*|*/test_*|conftest.py|*/conftest.py) return 0 ;;
    # PascalCase, as .NET/Java/C# name them: Foo.Tests/BarTests.cs. The capital
    # T is load-bearing — it is what keeps "contest.py" and "latest.go" out.
    *Tests/*|*Test/*|*Tests.*|*Test.*) return 0 ;;
  esac
  return 1
}

# sanitize_check_key <command> — deterministic baseline key for a discovered
# check command (PLUMBLINE-PLAN.md P8, baseline ratchet). Spaces and
# punctuation become underscores. Shared by `init` (writes the baseline) and
# G2 (reads it) so a check is never looked up under a different key than it
# was recorded under.
sanitize_check_key() {
  printf '%s' "$1" | tr -c 'a-zA-Z0-9' '_' | sed -E 's/_+/_/g; s/^_//; s/_$//'
}

# check_metrics <output-file> — prints "<line-count> <coverage-pct-or-empty>"
# for a check's captured combined stdout+stderr. Line count is the
# tool-agnostic proxy for "how many problems" — plumb never parses per-linter
# output formats. Coverage is the last "NN[.N]%" found on a line mentioning
# "coverage", when a check happens to report one; absent otherwise.
check_metrics() {
  local f="$1" lines cov
  lines=$(wc -l < "$f" | tr -d ' ')
  cov=$(grep -iE 'coverage' "$f" 2>/dev/null | grep -oE '[0-9]+(\.[0-9]+)?%' | tail -1 | tr -d '%')
  echo "$lines ${cov:-}"
}

# fmt_n <count> — human-readable line counts: 24388 → 24.4k, 1234567 → 1.2M
fmt_n() {
  awk -v n="$1" 'BEGIN {
    if (n >= 1000000)   { v = n / 1000000; s = "M" }
    else if (n >= 1000) { v = n / 1000;    s = "k" }
    else                { printf "%d", n; exit }
    r = sprintf("%.1f", v); sub(/\.0$/, "", r); printf "%s%s", r, s
  }'
}

# sandbox_status — one of enabled|unavailable|disabled. Single source of truth
# for both the claude adapter (decides whether to pass sandbox settings) and
# `plumb doctor` (reports it) — they must never derive this independently.
# PLUMB_SANDBOX=off is the one sanctioned, loud escape hatch.
sandbox_status() {
  [ "${PLUMB_SANDBOX:-}" = "off" ] && { echo disabled; return; }
  case "$(uname -s)" in
    Darwin) echo enabled ;;
    Linux)  # covers WSL2 too; the sandbox needs bubblewrap + socat there
      if command -v bwrap >/dev/null 2>&1 && command -v socat >/dev/null 2>&1
      then echo enabled; else echo unavailable; fi ;;
    *) echo unavailable ;;
  esac
}

# sandbox_settings_json <domains> — Claude Code --settings JSON enabling its
# native OS-level sandbox for the implementer: writes confined to the process
# cwd (the task worktree) and its temp dir, network denied outside <domains>
# (space/comma separated). No escape hatch and no silent fallback — a soft
# boundary is not a boundary (PLUMBLINE-PLAN.md P7, §7.4).
# Passed with --settings on the command line, deliberately: strictAllowlist is
# ignored when it comes from a repo's .claude/settings.json, so moving this into
# a settings file would silently drop strict enforcement.
# sandbox_blocked_checks <repo_root> — discovered checks that provably cannot
# run under the sandbox, one per line. .NET's runner is the only one so far:
# vstest.console must CONNECT to the testhost it spawned, and outbound TCP to
# localhost stays blocked even with allowLocalBinding (upstream claude-code
# #28018). Evidence only — a wrong entry here silently skips a real check.
sandbox_blocked_checks() {
  discover_checks "$1" | grep -E '^dotnet test' || true
}

# sandbox_settings_json <domains> [excluded-commands] — excluded entries are
# comma-separated (a command contains spaces) and run OUTSIDE the sandbox.
sandbox_settings_json() {
  python3 -c "
import json, sys
domains = sorted(set(d for d in sys.argv[1].replace(',', ' ').split() if d))
excluded = sorted(set(c.strip() for c in (sys.argv[2] if len(sys.argv) > 2 else '').split(',') if c.strip()))
print(json.dumps({'sandbox': {
    'enabled': True,
    'failIfUnavailable': True,
    'allowUnsandboxedCommands': False,
    # With the escape hatch off, a command either runs sandboxed or is listed
    # here. Declared by the human, never derived: this removes a command from
    # confinement, which is not a decision plumb should make for you.
    'excludedCommands': excluded,
    'network': {
        'strictAllowlist': True,
        'allowedDomains': domains,
        # Binding a localhost port grants no egress and no filesystem reach,
        # but without it a test runner that talks to its own child over a
        # socket cannot start at all (.NET's VSTest, many dev servers).
        # Denying it does not harden the sandbox; it makes people switch it off.
        'allowLocalBinding': True,
    },
}}))
" "$1" "${2:-}"
}

# toolchain_domains <dir> — registry hosts this repo's own build reaches, one
# per line. Derived from the same file signals discover_checks and bootstrap_wt
# already key off, and unioned with the human's sandbox_allowed_domains: the
# sandbox should permit exactly what the build demonstrably needs. An empty
# allowlist is not stricter in practice — it is what makes people disable the
# sandbox entirely.
toolchain_domains() {
  local d="$1"
  if ls "$d"/*.sln >/dev/null 2>&1 || ls "$d"/*.csproj >/dev/null 2>&1; then
    echo "api.nuget.org globalcdn.nuget.org"
  fi
  if [ -f "$d/package-lock.json" ] || [ -f "$d/pnpm-lock.yaml" ] || [ -f "$d/yarn.lock" ]; then
    echo "registry.npmjs.org"
  fi
  if [ -f "$d/Cargo.toml" ]; then echo "index.crates.io static.crates.io"; fi
  if [ -f "$d/go.mod" ]; then echo "proxy.golang.org sum.golang.org"; fi
  if [ -f "$d/uv.lock" ] || [ -f "$d/poetry.lock" ] || [ -f "$d/pyproject.toml" ]; then
    echo "pypi.org files.pythonhosted.org"
  fi
  return 0
}

# plan_tasks <plan_file> — list task slugs, one per line
plan_tasks() { sed -nE 's/^## Task:[[:space:]]*(.*)/\1/p' "$1"; }

# plan_list <plan_file> <scope|sym> [task] — bullet entries of a section.
# Prints the full entry after "- " (so callers can see the "(new)" marker).
# With no task argument, prints entries across all tasks.
plan_list() {
  awk -v S="$2" -v want="${3:-}" '
    /^## Task:/  { t=$0; sub(/^## Task:[ \t]*/,"",t); sect="" }
    /^Scope:/    { sect="scope"; next }
    /^Symbols:/  { sect="sym";   next }
    /^[A-Za-z#]/ { sect="" }
    sect==S && /^- / && (want=="" || t==want) { sub(/^- +/,""); sub(/[ \t\r]+$/,""); print }
  ' "$1"
}
