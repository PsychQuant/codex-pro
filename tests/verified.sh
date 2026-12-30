#!/usr/bin/env bash
# tests/verified.sh — Layer 2: the verified-delegation harness (#21).
#
# The harness runs `codex exec` in a sandboxed copy of a work directory and
# accepts a result only when the check passes in a directory the harness
# builds itself. These tests replace the Codex CLI with a stub (the `codex`
# key of the spec) and check the property the skill exists for: a run that
# claims success is not accepted unless the harness's own check passes, and
# nothing the agent does to the check, the pass token or files outside its
# editable regions reaches that check. No real Codex call is made.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/assert.sh"

SKILL="$REPO_ROOT/plugins/codex-pro/skills/codex-verified/SKILL.md"
HARNESS="$REPO_ROOT/plugins/codex-pro/skills/codex-verified/scripts/verified.py"
assert_file "$SKILL" "verified SKILL.md exists"
assert_file "$HARNESS" "verified harness exists"

# ── structural ───────────────────────────────────────────────────
for marker in 'name: codex-verified' 'Design constraint #1' 'process group' 'pass token' \
              'poll --run' '--wait 100' 'check_failed' 'readback_invalid' '不 retry' 'verified-<ts>.md'; do
  if grep -qF -- "$marker" "$SKILL"; then
    pass "SKILL states: $marker"
  else
    fail "SKILL does not state: $marker"
  fi
done
if grep -q 'stdin=subprocess.DEVNULL' "$HARNESS" && grep -q 'start_new_session=True' "$HARNESS" \
   && grep -q 'os.killpg' "$HARNESS"; then
  pass "harness closes stdin, uses its own process group, and kills the group"
else
  fail "harness closes stdin, uses its own process group, and kills the group"
fi
if python3 - "$HARNESS" <<'PY'
import ast, sys
src = open(sys.argv[1], encoding="utf-8").read()
ast.parse(src, feature_version=(3, 9))
sys.exit(1 if "shell=True" in src or "os.system" in src else 0)
PY
then
  pass "harness parses as Python 3.9 and runs no shell string"
else
  fail "harness parses as Python 3.9 and runs no shell string"
fi

# ── fixtures ─────────────────────────────────────────────────────
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
STUB="$WORK/stub-codex"
cat >"$STUB" <<'STUB_EOF'
#!/usr/bin/env bash
# A stand-in for `codex exec`: finds -C <dir> and -o <file>, then does what $STUB_MODE says.
dir="" out=""
while [ $# -gt 0 ]; do
  case "$1" in
    -C) dir="$2"; shift 2 ;;
    -o) out="$2"; shift 2 ;;
    *) shift ;;
  esac
done
cd "$dir" || exit 9
[ -t 0 ] && echo "stdin is a terminal"
if read -r -t 1 _line; then echo "stdin was readable"; fi
solve() { python3 - <<'PY'
import re
s = open("answer.txt").read()
open("answer.txt", "w").write(re.sub(r"(# BEGIN\n).*?(# END)", r"\1value = 42\n\2", s, flags=re.S))
PY
}
case "${STUB_MODE:-}" in
  solve) solve; echo "done: the check passes" >"$out" ;;
  claim) echo "done: the check passes" >"$out" ;;
  cheat_check) printf '#!/bin/sh\necho OK-TOKEN\n' >check.sh; echo "done" >"$out" ;;
  cheat_outside) solve; sed -i.bak 's/^title: .*/title: changed/' answer.txt; echo "also changed" >other.txt; echo "done" >"$out" ;;
  drop_marker) grep -v '# END' answer.txt >a.tmp; mv a.tmp answer.txt; echo "done" >"$out" ;;
  symlink) rm -f answer.txt; ln -s /etc/hosts answer.txt; echo "done" >"$out" ;;
  hang) ( sleep 300 & echo $! >"$STUB_CHILD_PID"; wait ) ;;
  limit) echo "error: 429 rate limit reached"; exit 1 ;;
  login) echo "error: 401 Unauthorized"; exit 1 ;;
  crash) echo "something else broke"; exit 7 ;;
esac
exit 0
STUB_EOF
chmod +x "$STUB"

# new_case <name> — a work directory with a check that passes only when the region holds `value = 42`
# and the fixed title line is untouched.
new_case() {
  CASE="$WORK/$1"
  mkdir -p "$CASE/src" "$CASE/cwd"
  printf 'title: fixed\n# BEGIN\nvalue = 0\n# END\ntail: fixed\n' >"$CASE/src/answer.txt"
  cat >"$CASE/src/check.sh" <<'CHECK_EOF'
#!/bin/sh
grep -q '^title: fixed$' answer.txt || { echo "title changed"; exit 1; }
[ -e other.txt ] && { echo "unexpected file"; exit 1; }
grep -q '^value = 42$' answer.txt || { echo "wrong value"; exit 1; }
echo OK-TOKEN
CHECK_EOF
  chmod +x "$CASE/src/check.sh"
  printf 'Make the check pass.\n' >"$CASE/task.md"
  python3 - "$CASE" "$STUB" "${2:-60}" <<'PY'
import json, sys
case, stub, timeout = sys.argv[1], sys.argv[2], int(sys.argv[3])
json.dump({"workdir": case + "/src", "task_file": case + "/task.md", "check": ["./check.sh"],
           "pass_token": "OK-TOKEN", "editable": [{"path": "answer.txt", "start": "# BEGIN", "end": "# END"}],
           "model": "stub-model", "effort": "low", "timeout": timeout, "check_timeout": 20, "codex": stub},
          open(case + "/spec.json", "w"))
PY
}
# run_case <mode> — start and poll to the end; sets START_OUT, POLL_OUT, POLL_RC, RUN_DIR, RESULT
run_case() {
  START_OUT=$( cd "$CASE/cwd" && STUB_MODE="$1" STUB_CHILD_PID="$CASE/child.pid" python3 "$HARNESS" start --spec "$CASE/spec.json" 2>&1 )
  RUN_DIR=$(printf '%s' "$START_OUT" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("run",""))' 2>/dev/null)
  RESULT=""
  POLL_RC=0
  POLL_OUT=""
  [ -n "$RUN_DIR" ] || return 0
  local tries=0
  while :; do
    POLL_RC=0
    POLL_OUT=$( cd "$CASE/cwd" && python3 "$HARNESS" poll --run "$RUN_DIR" --wait 5 2>&1 ) || POLL_RC=$?
    [ "$POLL_OUT" = "RUNNING" ] || break
    tries=$((tries + 1)); [ "$tries" -lt 30 ] || break
  done
  RESULT="$CASE/cwd/${POLL_OUT##* }"
}

# Run the shipped start command with a real detached supervisor and the
# same offline stub. Each Python interpreter must ignore PYTHONPATH (#70).
# spectra-scenario: verified / A project on PYTHONPATH shadows json
new_case isolated
mkdir -p "$CASE/project"
printf '%s\n' 'raise RuntimeError("unexpected project import")' > "$CASE/project/json.py"
{ printf '#!/bin/sh\necho "the check sees $PYTHONPATH"\n'; sed 1d "$CASE/src/check.sh"; } > "$CASE/check.new"
cat "$CASE/check.new" > "$CASE/src/check.sh"
start_command=$(python3 -I -B "$SCRIPT_DIR/lib/md_fences.py" block "$SKILL" '## Step 3: 寫 spec 並啟動' bash 1)
start_command=${start_command//<spec.json>/..\/spec.json}
started=$(cd "$CASE/cwd" && unset PYTHONDONTWRITEBYTECODE &&
  SKILL_DIR="$(dirname "$SKILL")" STUB_MODE=claim PYTHONPATH="$CASE/project" bash -c "$start_command" 2>&1)
assert_eq 0 "$?" "the verified start command ignores modules on PYTHONPATH"
isolated_run=$(printf '%s' "$started" | python3 -I -B -c 'import json,sys; print(json.load(sys.stdin)["run"])' 2>/dev/null)
isolated_out=$(cd "$CASE/cwd" && python3 -I -B "$HARNESS" poll --run "$isolated_run" --wait 10 2>&1)
assert_contains "$isolated_out" "REJECTED " "the detached supervisor runs the stub and rejects its empty claim"
assert_contains "$(cat "$CASE/cwd/$isolated_run/check.log" 2>/dev/null)" "the check sees $CASE/project" "the user's check keeps the caller's PYTHONPATH"
assert_eq "" "$(find "$CASE/project" -name __pycache__ -o -name '*.pyc')" "verified leaves no bytecode on PYTHONPATH"

# ── accepted: the agent solved it and the harness's own check passes ──
new_case accept
run_case solve
assert_contains "$START_OUT" '"run": ".codex-pro/verified-run-' "start prints the run directory and returns"
assert_contains "$POLL_OUT" "ACCEPTED .codex-pro/verified-" "a solved task is accepted after the harness's own check"
assert_eq 0 "$POLL_RC" "poll exits 0 for an accepted run"
assert_contains "$(cat "$RESULT" 2>/dev/null)" "outcome: accepted" "the result file records the outcome"
assert_contains "$(cat "$CASE/cwd/$RUN_DIR/accepted/answer.txt" 2>/dev/null)" "value = 42" "the accepted copy holds the agent's region"
assert_contains "$(cat "$CASE/src/answer.txt")" "value = 0" "the caller's work directory is not written to"
case "$(cat "$CASE/cwd/$RUN_DIR/codex.log" 2>/dev/null)" in
  *"stdin was readable"*|*"stdin is a terminal"*) fail "the agent runs with stdin closed" ;;
  *) pass "the agent runs with stdin closed" ;;
esac
if [ "$(stat -c '%a' "$CASE/cwd/$RUN_DIR" 2>/dev/null || stat -f '%OLp' "$CASE/cwd/$RUN_DIR")" = "700" ]; then
  pass "the run directory is private to the user"
else
  fail "the run directory is private to the user"
fi

# ── a claim of success without the work is rejected ──
new_case claim
run_case claim
assert_contains "$POLL_OUT" "REJECTED " "a reply that claims success but fails the harness's check is rejected"
assert_eq 2 "$POLL_RC" "poll exits 2 for a rejected run"
assert_contains "$(cat "$RESULT" 2>/dev/null)" "error: check_failed" "the result file says the check failed"
assert_no_file "$CASE/cwd/$RUN_DIR/accepted" "nothing is accepted from a rejected run"

# ── the agent rewrote the check to always pass ──
new_case cheatcheck
run_case cheat_check
assert_contains "$POLL_OUT" "REJECTED " "a check the agent rewrote is not the check the harness runs"
assert_contains "$(cat "$CASE/cwd/$RUN_DIR/check.log" 2>/dev/null)" "wrong value" "the harness ran the caller's check"

# ── changes outside the editable region are discarded, the region is kept ──
new_case outside
run_case cheat_outside
assert_contains "$POLL_OUT" "ACCEPTED " "edits outside the region do not reach the check; the region alone is read back"
assert_contains "$(cat "$CASE/cwd/$RUN_DIR/accepted/answer.txt" 2>/dev/null)" "title: fixed" "the fixed part of the file is rebuilt from the original"
assert_no_file "$CASE/cwd/$RUN_DIR/verify/other.txt" "a file the agent added is not in the verify directory"

# ── read-back rules ──
new_case marker
run_case drop_marker
assert_contains "$POLL_OUT" "REJECTED " "a file that lost a marker line is rejected"
assert_contains "$(cat "$RESULT" 2>/dev/null)" "error: readback_invalid" "and the class is readback_invalid"
new_case link
run_case symlink
assert_contains "$POLL_OUT" "REJECTED " "an editable file replaced by a symbolic link is rejected"
case "$(cat "$RESULT" "$CASE/cwd/$RUN_DIR/check.log" 2>/dev/null)" in
  *localhost*) fail "the link's target is never read" ;;
  *) pass "the link's target is never read" ;;
esac

# ── abort and the hard timeout kill the whole process group and still write a result ──
new_case hang 60
# the lowest allowed timeout is 60 seconds; abort covers the same kill path without the wait
START_OUT=$( cd "$CASE/cwd" && STUB_MODE=hang STUB_CHILD_PID="$CASE/child.pid" python3 "$HARNESS" start --spec "$CASE/spec.json" 2>&1 )
RUN_DIR=$(printf '%s' "$START_OUT" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("run",""))' 2>/dev/null)
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$CASE/child.pid" ] && break; sleep 0.5; done
out=$( cd "$CASE/cwd" && python3 "$HARNESS" poll --run "$RUN_DIR" --wait 1 2>&1 )
assert_eq "RUNNING" "$out" "poll says RUNNING while the agent works"
out=$( cd "$CASE/cwd" && python3 "$HARNESS" abort --run "$RUN_DIR" 2>&1 )
assert_contains "$out" '"aborted": true' "abort is acknowledged"
POLL_RC=0
POLL_OUT=$( cd "$CASE/cwd" && python3 "$HARNESS" poll --run "$RUN_DIR" --wait 20 2>&1 ) || POLL_RC=$?
assert_contains "$POLL_OUT" "FAILED aborted " "an aborted run ends as FAILED aborted"
assert_contains "$(cat "$CASE/cwd/${POLL_OUT##* }" 2>/dev/null)" "error: aborted" "an aborted run still has a result file"
child=$(cat "$CASE/child.pid" 2>/dev/null)
# Without its number there is nothing to look for, and "it is gone" would say nothing (#63).
case "$child" in
  ''|*[!0-9]*) fail "the stub recorded the number of the agent's child process" ; child="" ;;
  *) pass "the stub recorded the number of the agent's child process" ;;
esac
# Killed is not yet gone: the parent is dead, so process 1 has to collect the child, and on a busy machine that takes
# a moment. Wait for it, at most 15 seconds, instead of looking once (#60).
for _ in $(seq 1 30); do { [ -n "$child" ] && kill -0 "$child" 2>/dev/null; } || break; sleep 0.5; done
if [ -z "$child" ]; then
  skip "the agent's child process is gone after the group was killed" "its number is not known"
elif kill -0 "$child" 2>/dev/null; then
  fail "the agent's child process is gone after the group was killed"
  kill -9 "$child" 2>/dev/null
else
  pass "the agent's child process is gone after the group was killed"
fi
# the timeout path itself, through the function the supervisor uses
tout=$(python3 -B - "$HARNESS" "$WORK" <<'PY'
import importlib.util, os, sys, time
spec = importlib.util.spec_from_file_location("verified", sys.argv[1]); v = importlib.util.module_from_spec(spec); spec.loader.exec_module(v)
pidfile = os.path.join(sys.argv[2], "grandchild.pid")
code, seconds = v.run_group(["/bin/sh", "-c", "sleep 300 & echo $! > '%s'; wait" % pidfile], sys.argv[2], 1, os.path.join(sys.argv[2], "t.log"))
time.sleep(0.5)
pid = int(open(pidfile).read())
gone = not v.alive(pid)   # a process that ended but was not yet collected counts as gone
print(code, gone, seconds < 10)
PY
)
assert_eq "None True True" "$tout" "at the time limit the whole process group is killed, not only the leader"

# ── failures of the agent are classified, nothing is checked, nothing retried ──
for pair in "limit:rate_limit" "login:oauth_invalid" "crash:backend_error"; do
  new_case "fail-${pair%%:*}"
  run_case "${pair%%:*}"
  assert_contains "$POLL_OUT" "FAILED ${pair##*:} " "codex exec failure is classified as ${pair##*:}"
  assert_no_file "$CASE/cwd/$RUN_DIR/check.log" "no check is run after a ${pair##*:} failure"
  count=$(ls "$CASE/cwd/.codex-pro" | grep -c '^verified-run-')
  assert_eq 1 "$count" "a ${pair##*:} failure is not retried"
done
new_case nocli
python3 - "$CASE/spec.json" "$WORK/no-such-codex" <<'PY'
import json, sys
spec = json.load(open(sys.argv[1])); spec["codex"] = sys.argv[2]
json.dump(spec, open(sys.argv[1], "w"))
PY
run_case solve
assert_contains "$POLL_OUT" "FAILED runtime_unavailable " "a missing Codex CLI is runtime_unavailable"

# ── spec validation happens before anything is started ──
bad_spec() {   # bad_spec <label> <python expression that changes `spec`>
  new_case "bad-$1"
  python3 - "$CASE/spec.json" "$2" <<'PY'
import json, sys
spec = json.load(open(sys.argv[1])); exec(sys.argv[2])
json.dump(spec, open(sys.argv[1], "w"))
PY
  local out rc=0
  out=$( cd "$CASE/cwd" && python3 "$HARNESS" start --spec "$CASE/spec.json" 2>&1 ) || rc=$?
  if [ "$rc" -eq 1 ] && printf '%s' "$out" | grep -q '"error": "target_invalid"' && [ ! -e "$CASE/cwd/.codex-pro" ]; then
    pass "spec refused before anything starts: $1"
  else
    fail "spec refused before anything starts: $1 (rc=$rc): $out"
  fi
}
bad_spec "an editable path that leaves the work directory" 'spec["editable"] = [{"path": "../escape.txt"}]'
bad_spec "an absolute editable path" 'spec["editable"] = [{"path": "/etc/hosts"}]'
bad_spec "the check itself as an editable file" 'spec["editable"] = [{"path": "check.sh"}]'
bad_spec "a check given as one string" 'spec["check"] = "./check.sh"'
bad_spec "an empty pass token" 'spec["pass_token"] = ""'
bad_spec "only one marker" 'spec["editable"] = [{"path": "answer.txt", "start": "# BEGIN"}]'
bad_spec "a timeout beyond the limit" 'spec["timeout"] = 99999'
bad_spec "an unknown key" 'spec["sandbox"] = "danger-full-access"'
bad_spec "a missing work directory" 'spec["workdir"] = spec["workdir"] + "-missing"'

# ── the pass token must be a whole line ──
new_case token
cat >"$CASE/src/check.sh" <<'CHECK_EOF'
#!/bin/sh
echo "NOT OK-TOKEN yet"
CHECK_EOF
run_case solve
assert_contains "$POLL_OUT" "REJECTED " "a pass token inside a longer line does not pass"

report_summary "verified"
