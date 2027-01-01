#!/usr/bin/env bash
# tests/codex-runtime.sh — Offline contract tests for the vendored Codex
# runtime, its provenance, wrapper preflight, and release smoke gate.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/assert.sh"

SOURCE_RUNTIME="$REPO_ROOT/plugins/codex-pro/runtime/codex-call"
SOURCE_WRAPPER="$REPO_ROOT/plugins/codex-pro/runtime/codex-pro-call"
SOURCE_PROVENANCE="$REPO_ROOT/plugins/codex-pro/references/codex-call-provenance.json"
TEST_MODE="${1:-full}"
PINNED_SOURCE_PATH="plugins/parallel-ai-agents/bin/codex-call"

# The provenance JSON is the single authoritative record of the vendored runtime
# (#23): every pinned value below is read from it, and the checks hold the three
# snapshots, the wrapper digest and the notices to that one record. Each value is
# shape-checked first — an empty or malformed value would make "contains" checks
# vacuously pass, so it is replaced by a sentinel that can never match.
PROVENANCE_SENTINEL="INVALID-PROVENANCE-VALUE"
# provenance_field_value <file> <field> <ERE> — print one field of a provenance record and succeed
# only when the whole value has that shape. The check runs in Python on the value as decoded from
# the JSON, before bash sees it: grep matched line by line, and bash command substitution drops
# trailing line feeds and NUL bytes, so a check after $(...) accepted a value of several lines
# (#44). On a refused value it prints the value in escaped form, for the failure message.
provenance_field_value() {
  python3 - "$1" "$2" "$3" 2>/dev/null <<'PY'
import json
import re
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    value = json.load(handle).get(sys.argv[2], "")
text = value if isinstance(value, str) else str(value)
if re.fullmatch(sys.argv[3], text):
    sys.stdout.write(text)
else:
    sys.stdout.write(ascii(text))
    sys.exit(1)
PY
}
read_provenance_field() {
  local field="$1" pattern="$2" value
  if value=$(provenance_field_value "$SOURCE_PROVENANCE" "$field" "$pattern"); then
    pass "provenance field '$field' is well-formed"
    printf '%s' "$value" > "$PROVENANCE_FIELD_OUT"
  else
    fail "provenance field '$field' is well-formed (value='$value')"
    printf '%s' "$PROVENANCE_SENTINEL" > "$PROVENANCE_FIELD_OUT"
  fi
}
PROVENANCE_FIELD_OUT=$(mktemp)
trap 'rm -f "$PROVENANCE_FIELD_OUT"' EXIT
read_provenance_field commit '[0-9a-f]{40}';  PINNED_COMMIT=$(<"$PROVENANCE_FIELD_OUT")
read_provenance_field blob '[0-9a-f]{40}';    PINNED_BLOB=$(<"$PROVENANCE_FIELD_OUT")
read_provenance_field bytes '[1-9][0-9]*';    PINNED_BYTES=$(<"$PROVENANCE_FIELD_OUT")
read_provenance_field sha256 '[0-9a-f]{64}';  PINNED_SHA256=$(<"$PROVENANCE_FIELD_OUT")
PINNED_RAW_URL="https://raw.githubusercontent.com/PsychQuant/parallel-ai-agents/$PINNED_COMMIT/$PINNED_SOURCE_PATH"

# The shape check itself (#44). A fixture record holds values of several lines in which one line
# has the expected shape, a value that ends in line feeds and one that starts with a NUL byte;
# none of them is well-formed. The single-line value is the control.
PROVENANCE_FIXTURE=$(mktemp)
python3 - "$PROVENANCE_FIXTURE" <<'PY'
import json
import sys

record = {
    "commit": "0" * 40 + "\nnot a commit",
    "sha256": "not a digest\n" + "a" * 64,
    "bytes": "12\n34",
    "blob": "b" * 40,
    "commit_trailing_line_feeds": "0" * 40 + "\n\n",
    "commit_leading_nul": "\u0000" + "0" * 40,
}
with open(sys.argv[1], "w", encoding="utf-8") as handle:
    json.dump(record, handle)
PY
assert_provenance_shape() {
  local field="$1" pattern="$2" expected="$3" msg="$4" value actual=refused
  if value=$(provenance_field_value "$PROVENANCE_FIXTURE" "$field" "$pattern"); then
    actual=accepted
  fi
  assert_eq "$expected" "$actual" "$msg"
}
assert_provenance_shape commit '[0-9a-f]{40}' refused \
  "a commit value with a well-formed first line and a second line is not well-formed"
assert_provenance_shape sha256 '[0-9a-f]{64}' refused \
  "a sha256 value with a well-formed last line after another line is not well-formed"
assert_provenance_shape bytes '[1-9][0-9]*' refused \
  "a bytes value of two numeric lines is not well-formed"
assert_provenance_shape commit_trailing_line_feeds '[0-9a-f]{40}' refused \
  "a commit value that ends in two line feeds is not well-formed"
assert_provenance_shape commit_leading_nul '[0-9a-f]{40}' refused \
  "a commit value that starts with a NUL byte is not well-formed"
assert_provenance_shape blob '[0-9a-f]{40}' accepted \
  "a single-line blob value of the expected shape is well-formed"
rm -f -- "$PROVENANCE_FIXTURE"

case "$TEST_MODE" in
  full|--source-only|--smoke) ;;
  *) echo "FATAL: unknown test option: $TEST_MODE" >&2; exit 2 ;;
esac

assert_prefix() {
  local actual="$1" expected="$2" msg="$3"
  case "$actual" in
    "$expected"*) pass "$msg" ;;
    *) fail "$msg (expected prefix='$expected', actual='$actual')" ;;
  esac
}

assert_nonzero_status() {
  local actual="$1" msg="$2"
  if [ "$actual" -ne 0 ]; then
    pass "$msg"
  else
    fail "$msg (actual='$actual')"
  fi
}

file_mode() {
  stat -c '%a' "$1" 2>/dev/null || stat -f '%OLp' "$1" 2>/dev/null   # GNU first: GNU stat reads -f as "file system" (#60)
}

assert_runtime_fingerprint() {
  local path="$1" label="$2"
  if [ ! -f "$path" ]; then
    fail "$label exists (missing: '$path')"
    return
  fi

  assert_sha256 "$path" "$PINNED_SHA256" "$label matches pinned SHA-256"
  assert_eq "$PINNED_BYTES" "$(wc -c < "$path" | tr -d ' ')" "$label matches pinned byte count"
  if [ -x "$path" ]; then
    pass "$label is executable"
  else
    fail "$label is executable (mode=$(file_mode "$path" 2>/dev/null || printf unknown))"
  fi
}

# ── Pinned source and generated copies ───────────────────────────
assert_runtime_fingerprint "$SOURCE_RUNTIME" "source runtime"
if [ "$TEST_MODE" != "--source-only" ]; then
  assert_runtime_fingerprint "$REPO_ROOT/bin/codex-call" "root bundle runtime"
  assert_runtime_fingerprint "$REPO_ROOT/.codex/bin/codex-call" ".codex bundle runtime"
fi

wrapper_paths=("$SOURCE_WRAPPER")
provenance_paths=("$SOURCE_PROVENANCE")
if [ "$TEST_MODE" != "--source-only" ]; then
  wrapper_paths+=("$REPO_ROOT/bin/codex-pro-call" "$REPO_ROOT/.codex/bin/codex-pro-call")
  provenance_paths+=(
    "$REPO_ROOT/references/codex-call-provenance.json"
    "$REPO_ROOT/.codex/references/codex-call-provenance.json"
  )
fi

for wrapper_path in "${wrapper_paths[@]}"; do
  assert_file "$wrapper_path" "runtime wrapper exists: ${wrapper_path#"$REPO_ROOT"/}"
  if [ -e "$wrapper_path" ] && [ ! -x "$wrapper_path" ]; then
    fail "runtime wrapper is executable: ${wrapper_path#"$REPO_ROOT"/}"
  elif [ -x "$wrapper_path" ]; then
    pass "runtime wrapper is executable: ${wrapper_path#"$REPO_ROOT"/}"
  fi
done

for provenance_path in "${provenance_paths[@]}"; do
  assert_file "$provenance_path" "runtime provenance exists: ${provenance_path#"$REPO_ROOT"/}"
done

if [ -r "$SOURCE_PROVENANCE" ]; then
  provenance_summary=$(python3 - "$SOURCE_PROVENANCE" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    data = json.load(handle)

issues = ",".join(str(value) for value in data.get("known_upstream_issues", []))
for key in ("repository", "path", "commit", "blob", "raw_url", "bytes", "mode", "sha256", "license"):
    print(f"{key}={data.get(key, '')}")
print(f"issues={issues}")
PY
  )
  assert_contains "$provenance_summary" "repository=https://github.com/PsychQuant/parallel-ai-agents" "provenance records upstream repository"
  assert_contains "$provenance_summary" "path=$PINNED_SOURCE_PATH" "provenance records upstream path"
  assert_contains "$provenance_summary" "commit=$PINNED_COMMIT" "provenance records immutable commit"
  assert_contains "$provenance_summary" "blob=$PINNED_BLOB" "provenance records Git blob"
  assert_contains "$provenance_summary" "raw_url=$PINNED_RAW_URL" "provenance raw URL is commit-pinned"
  assert_contains "$provenance_summary" "bytes=$PINNED_BYTES" "provenance records byte count"
  assert_contains "$provenance_summary" "mode=100755" "provenance records executable Git mode"
  assert_contains "$provenance_summary" "sha256=$PINNED_SHA256" "provenance records SHA-256"
  assert_contains "$provenance_summary" "license=MIT" "provenance records MIT license"
  assert_contains "$provenance_summary" "issues=35,93,94" "provenance records known upstream issues"
  case "$provenance_summary" in
    *'/main/'*|*'ref=main'*) fail "provenance does not use mutable main" ;;
    *) pass "provenance does not use mutable main" ;;
  esac
fi

# ── Provenance agreement (#23) ───────────────────────────────────
# Wrapper digest agrees with provenance: every wrapper copy's EXPECTED_SHA256
# must equal the record — not merely contain it somewhere in the file.
for wrapper_path in "${wrapper_paths[@]}"; do
  [ -r "$wrapper_path" ] || continue
  wrapper_digest=$(sed -n 's/^EXPECTED_SHA256="\([0-9a-f]*\)"$/\1/p' "$wrapper_path")
  assert_eq "$PINNED_SHA256" "$wrapper_digest" \
    "wrapper digest agrees with provenance: ${wrapper_path#"$REPO_ROOT"/}"
done

# Vendored runtime accepts images: the help text of every snapshot lists --image.
# Statically for every copy; by running --help on the source copy when the
# pinned Swift toolchain is present (the wrapper refuses other platforms anyway).
runtime_paths=("$SOURCE_RUNTIME")
[ "$TEST_MODE" = "--source-only" ] || runtime_paths+=("$REPO_ROOT/bin/codex-call" "$REPO_ROOT/.codex/bin/codex-call")
for runtime_path in "${runtime_paths[@]}"; do
  [ -r "$runtime_path" ] || continue
  if grep -q -- '--image FILE' "$runtime_path"; then
    pass "vendored runtime help text lists --image: ${runtime_path#"$REPO_ROOT"/}"
  else
    fail "vendored runtime help text lists --image: ${runtime_path#"$REPO_ROOT"/}"
  fi
  # --json-schema (#29), the background flags the producer skills wait with (#26), and the usage labels they pass (#72).
  for runtime_flag in '--json-schema FILE' '--detach' '--poll' '--abort' '--usage-task' '--usage-call-id'; do
    if grep -q -- "$runtime_flag" "$runtime_path"; then
      pass "vendored runtime help text lists $runtime_flag: ${runtime_path#"$REPO_ROOT"/}"
    else
      fail "vendored runtime help text lists $runtime_flag: ${runtime_path#"$REPO_ROOT"/}"
    fi
  done
done
if [ "$(uname -s)" = "Darwin" ] && [ -x /usr/bin/swift ] && [ -x "$SOURCE_RUNTIME" ]; then
  help_status=0
  help_output=$("$SOURCE_RUNTIME" --help 2>&1) || help_status=$?
  assert_eq "0" "$help_status" "vendored runtime --help exits 0"
  assert_contains "$help_output" "--image FILE" "vendored runtime --help lists --image"
  assert_contains "$help_output" "--json-schema FILE" "vendored runtime --help lists --json-schema"
fi

assert_file "$REPO_ROOT/THIRD_PARTY_NOTICES.md" "third-party notice exists"
if [ -r "$REPO_ROOT/THIRD_PARTY_NOTICES.md" ]; then
  notice=$(<"$REPO_ROOT/THIRD_PARTY_NOTICES.md")
  assert_contains "$notice" "parallel-ai-agents" "third-party notice names upstream project"
  assert_contains "$notice" "$PINNED_COMMIT" "third-party notice names pinned commit"
  assert_contains "$notice" "MIT" "third-party notice names upstream license"
fi

# ── Wrapper static interface ─────────────────────────────────────
if [ -r "$SOURCE_WRAPPER" ]; then
  wrapper_source=$(<"$SOURCE_WRAPPER")
  assert_contains "$wrapper_source" "$PINNED_SHA256" "wrapper pins the recorded runtime hash"
  assert_contains "$wrapper_source" 'dirname "$0"' "wrapper derives its directory from \$0"
  assert_contains "$wrapper_source" 'exec "$RUNTIME_PATH" "$@"' "wrapper passes the original argument vector with exec"
  for error_class in unsupported_platform swift_missing runtime_missing runtime_not_executable hash_mismatch; do
    assert_contains "$wrapper_source" "error=$error_class" "wrapper declares error class: $error_class"
  done
fi

# ── Generated producer resolver contract ────────────────────────
for producer_skill in codex-review codex-adversarial-review codex-rescue; do
  producer_path="$REPO_ROOT/.codex/skills/$producer_skill/SKILL.md"
  assert_file "$producer_path" "generated producer exists: $producer_skill"
  if [ ! -r "$producer_path" ]; then
    continue
  fi

  producer_body=$(<"$producer_path")
  for required_text in \
    'SKILL_DIR' \
    'BUNDLE_ROOT' \
    'bin/codex-pro-call' \
    '.codex-bundle-files' \
    '.codex-plugin/plugin.json' \
    'error=package_corruption' \
    'legacy PATH fallback' \
    'command -v codex-call' \
    '"$CODEX_CALL" --detach \'; do
    assert_contains "$producer_body" "$required_text" "$producer_skill runtime resolver contains: $required_text"
  done

  for forbidden_text in \
    'CLAUDE_PLUGIN_ROOT' \
    'CODEX_PLUGIN_ROOT' \
    'CODEX_SKILL_ROOT' \
    'CODEX_HOME' \
    '~/.codex/plugins/cache'; do
    case "$producer_body" in
      *"$forbidden_text"*) fail "$producer_skill does not depend on $forbidden_text" ;;
      *) pass "$producer_skill does not depend on $forbidden_text" ;;
    esac
  done

  if grep -q '^codex-call \\' "$producer_path"; then
    fail "$producer_skill has no bare codex-call invocation"
  else
    pass "$producer_skill has no bare codex-call invocation"
  fi
done

# ── Claude Code producer resolver contract (#15) ─────────────────
# The source skills resolve the plugin's own runtime/codex-pro-call. Besides the
# text, the resolver block of each skill is taken from its SKILL.md and run
# against fixture plugins.
claude_fixture=$(mktemp -d "${TMPDIR:-/tmp}/codex-runtime-claude.XXXXXX") || claude_fixture=""
for producer_skill in codex-review codex-adversarial-review codex-rescue; do
  producer_path="$REPO_ROOT/plugins/codex-pro/skills/$producer_skill/SKILL.md"
  [ -r "$producer_path" ] || { fail "source producer exists: $producer_skill"; continue; }
  producer_body=$(<"$producer_path")
  for required_text in \
    'CODEX_CALL="$BUNDLE_ROOT/runtime/codex-pro-call"' \
    '[ -L "$BUNDLE_ROOT/.claude-plugin/plugin.json" ]' \
    'error=package_corruption' \
    'legacy PATH fallback' \
    '"$CODEX_CALL" --detach \'; do
    assert_contains "$producer_body" "$required_text" "source $producer_skill runtime resolver contains: $required_text"
  done
  if grep -q '^codex-call \\' "$producer_path"; then
    fail "source $producer_skill has no bare codex-call invocation"
  else
    pass "source $producer_skill has no bare codex-call invocation"
  fi
  case "$producer_body" in
    *"parallel-ai-agents/bin"*|*'$BUNDLE_ROOT/bin/'*) fail "source $producer_skill does not point at another plugin's or a native bundle's runtime" ;;
    *) pass "source $producer_skill does not point at another plugin's or a native bundle's runtime" ;;
  esac

  [ -n "$claude_fixture" ] || { fail "fixture directory for the source resolver of $producer_skill"; continue; }
  resolver_block="$claude_fixture/$producer_skill.sh"
  python3 -I - "$producer_path" >"$resolver_block" <<'PY_RESOLVER'
import re
import sys
text = open(sys.argv[1], encoding="utf-8").read()
start = text.index("\n### Step 4.2: Resolve bundled Codex runtime\n")
block = re.search(r"^```bash\n(.*?)^```$", text[start:], flags=re.M | re.S).group(1)
sys.stdout.write(block)
sys.stdout.write("printf 'CALL=%s SOURCE=%s ERROR=%s\\n' \"$CODEX_CALL\" \"$CODEX_RUNTIME_SOURCE\" \"$CODEX_RUNTIME_ERROR\"\n")
PY_RESOLVER
  plugin_fixture="$claude_fixture/$producer_skill plugin"
  mkdir -p "$plugin_fixture/skills/$producer_skill" "$plugin_fixture/runtime" "$plugin_fixture/.claude-plugin" "$claude_fixture/path"
  plugin_fixture=$(cd "$plugin_fixture" && pwd -P)
  printf '{}\n' >"$plugin_fixture/.claude-plugin/plugin.json"
  printf '#!/usr/bin/env bash\nprintf invoked >"%s"\n' "$claude_fixture/path-invoked" >"$claude_fixture/path/codex-call"
  printf '#!/usr/bin/env bash\n[ "${1:-}" = "--check" ] && { echo "ok runtime=fixture"; exit 0; }\nexit 99\n' >"$plugin_fixture/runtime/codex-pro-call"
  chmod +x "$claude_fixture/path/codex-call" "$plugin_fixture/runtime/codex-pro-call"
  run_source_resolver() {
    SKILL_DIR="$plugin_fixture/skills/$producer_skill" PATH="$claude_fixture/path:/usr/bin:/bin" bash "$resolver_block" 2>&1
  }
  resolver_out=$(run_source_resolver)
  assert_contains "$resolver_out" "CALL=$plugin_fixture/runtime/codex-pro-call SOURCE=bundled ERROR=" \
    "source $producer_skill resolves the plugin's own wrapper"
  printf '#!/usr/bin/env bash\necho "error=hash_mismatch expected=a actual=b"\nexit 2\n' >"$plugin_fixture/runtime/codex-pro-call"
  resolver_out=$(run_source_resolver)
  assert_contains "$resolver_out" "ERROR=package_corruption" "source $producer_skill maps a hash mismatch to package_corruption"
  printf '#!/usr/bin/env bash\necho "error=unsupported_platform actual=Linux expected=Darwin"\nexit 2\n' >"$plugin_fixture/runtime/codex-pro-call"
  resolver_out=$(run_source_resolver)
  assert_contains "$resolver_out" "ERROR=runtime_unavailable" "source $producer_skill maps an unsupported platform to runtime_unavailable"
  rm -f "$plugin_fixture/runtime/codex-pro-call"
  resolver_out=$(run_source_resolver)
  assert_contains "$resolver_out" "ERROR=package_corruption" "source $producer_skill fails closed when a plugin with a manifest has no wrapper"
  rm -f "$plugin_fixture/.claude-plugin/plugin.json"
  resolver_out=$(run_source_resolver)
  assert_contains "$resolver_out" "CALL=$claude_fixture/path/codex-call SOURCE=legacy PATH fallback ERROR=" \
    "source $producer_skill uses PATH only for a copy without a plugin manifest"
  if [ -e "$claude_fixture/path-invoked" ]; then
    fail "source $producer_skill resolver never runs the PATH codex-call"
  else
    pass "source $producer_skill resolver never runs the PATH codex-call"
  fi
done
[ -n "$claude_fixture" ] && rm -rf "$claude_fixture"

# ── Producer wait contract (#26): start with --detach, wait with --poll ──
# The start block and the poll block are taken from each source SKILL.md, their
# documented placeholders are filled in, and they run against a stub codex-call
# that keeps its state in files, as the real worker keeps its run on disk.
wait_fixture=$(mktemp -d "${TMPDIR:-/tmp}/codex-runtime-wait.XXXXXX") || wait_fixture=""
for producer_skill in codex-review codex-adversarial-review codex-rescue; do
  producer_path="$REPO_ROOT/plugins/codex-pro/skills/$producer_skill/SKILL.md"
  [ -r "$producer_path" ] && [ -n "$wait_fixture" ] || { fail "wait contract fixture for $producer_skill"; continue; }
  fx="$wait_fixture/$producer_skill"; mkdir -p "$fx"
  wait_check=$(python3 -I - "$producer_path" "$fx/start.sh" "$fx/poll.sh" "${producer_skill#codex-}" <<'PY_WAIT'
import re
import sys
text = open(sys.argv[1], encoding="utf-8").read()
a = text.index("\n### Step 4.3: codex-call invocation\n")
step = text[a:text.index("\n## Step 5", a)]
blocks = re.findall(r"^```\n(.*?)^```$", step, flags=re.M | re.S)
start = [b for b in blocks if "--detach" in b]
poll = [b for b in blocks if "--poll" in b]
checks = {
    "one_start_block": len(start) == 1 and start[0].count("--detach") == 1,
    "one_poll_block": len(poll) == 1 and '--poll "<run_id>" --wait 100' in poll[0],
    "start_is_guarded": bool(start) and start[0].startswith('if [ -z "$CODEX_RUNTIME_ERROR" ]; then\n'),
    "max_time_passed": bool(start) and '--max-time "$MAX_TIME"' in start[0],
    "labels_passed": bool(start) and f"--usage-task {sys.argv[4]} --usage-call-id {sys.argv[4]}-<timestamp> " in start[0],
    "legacy_labels_first": 0 < step.find("沒有列出 \x60--usage-task\x60") < step.find("--detach \\"),
    "timestamp_defined": "\x60date -u +%Y%m%dT%H%M%SZ\x60" in step[:step.find("--detach \\")] and "ISO8601-timestamp" not in text,
    "no_sync_call": not re.search(r'^\s*"\$CODEX_CALL" \\$', step, flags=re.M),
    "states": all("| \x60" + t in step for t in ("RUNNING", "DONE <path>", "FAILED <reason>", "TIMEOUT")),
    "abort_documented": '--abort "<run_id>"' in step,
    "not_a_retry": "這不是 retry" in step,
    "legacy_fallback": "legacy PATH fallback" in step and "--help" in step,
    "still_foreground": "run_in_background" in step and "前景同步執行" in step,
    "no_shell_sleep": not re.search(r"^\s*sleep \d", step, flags=re.M),
}
if start:
    body = re.sub(r"--output \.codex-pro/[a-z-]+-<timestamp>\.md", '--output "$OUT"', start[0])
    body = re.sub(r'--instructions "<[^"]*>"', '--instructions "fixture instructions"', body)
    body = re.sub(r"--prompt-file <[^>]*>", '--prompt-file "$PROMPT_FILE"', body)
    body = body.replace("-<timestamp> ", "-20010203T040506Z ")
    checks["project_passed"] = '--usage-project "$CODEX_PROJECT"' in body
    checks["placeholders_filled"] = "<" not in body
    open(sys.argv[2], "w", encoding="utf-8").write(body)
if poll:
    open(sys.argv[3], "w", encoding="utf-8").write(
        poll[0].replace('"<codex_call>"', '"$1"').replace('"<run_id>"', '"$2"'))
print(" ".join(f"{k}={'ok' if v else 'MISSING'}" for k, v in checks.items()))
PY_WAIT
)
  case "$wait_check" in
    *MISSING*|"") fail "source $producer_skill wait contract: $wait_check" ;;
    *) pass "source $producer_skill wait contract ($wait_check)" ;;
  esac
  [ -s "$fx/start.sh" ] && [ -s "$fx/poll.sh" ] || continue
  # The stub: --detach records the request and prints a 32-character id; --poll answers from a script of
  # states, one line per call, and stays on the last one.
  cat >"$fx/codex-call" <<STUB
#!/usr/bin/env bash
case "\${1:-}" in
  --detach)
    if [ -e "$fx/refuse-start" ]; then echo "error: HTTP 401 unauthorized" >&2; exit 1; fi
    printf '%s\n' "\$*" >>"$fx/requests"
    printf '0123456789abcdef0123456789abcdef\n' ;;
  --poll)
    [ "\${2:-}" = "0123456789abcdef0123456789abcdef" ] && [ "\${3:-}" = "--wait" ] || { echo "unknown run id" >&2; exit 1; }
    n=\$(cat "$fx/polls" 2>/dev/null || echo 0); n=\$((n + 1)); printf '%s\n' "\$n" >"$fx/polls"
    line=\$(sed -n "\${n}p" "$fx/states"); [ -n "\$line" ] || line=\$(tail -1 "$fx/states")
    [ "\$line" = "HANG" ] && { sleep 30; exit 0; }
    printf '%s\n' "\$line"
    case "\$line" in RUNNING|DONE*) exit 0 ;; FAILED*) exit 2 ;; TIMEOUT) exit 3 ;; esac ;;
  *) echo "unexpected: \$*" >&2; exit 64 ;;
esac
STUB
  chmod +x "$fx/codex-call"
  run_start() {
    ( cd "$fx" && CODEX_RUNTIME_ERROR="${1:-}" CODEX_CALL="$fx/codex-call" MODEL=m EFFORT=e MAX_TIME=900 \
        OUT="$fx/out.md" PROMPT_FILE="$fx/prompt.txt" bash "$fx/start.sh" 2>&1 )
  }
  run_poll() { bash "$fx/poll.sh" "$fx/codex-call" "0123456789abcdef0123456789abcdef" 2>&1; }
  rm -f "$fx/requests" "$fx/polls"; printf 'RUNNING\nRUNNING\nDONE %s\n' "$fx/out.md" >"$fx/states"
  start_out=$(run_start)
  assert_contains "$start_out" "run_id=0123456789abcdef0123456789abcdef" "$producer_skill start prints the run id"
  assert_contains "$start_out" "codex_call=$fx/codex-call" "$producer_skill start prints the runtime path the polls need"
  assert_contains "$start_out" "start_status=0" "$producer_skill start reports its status"
  assert_contains "$(cat "$fx/requests")" "--max-time 900" "$producer_skill hands the profile's max_time to the worker, above the 600 s Bash ceiling"
  # spectra-scenario: usage / A producer labels its request / A review
  assert_contains "$(cat "$fx/requests")" "--usage-task ${producer_skill#codex-} --usage-call-id ${producer_skill#codex-}-20010203T040506Z " "$producer_skill names its work and its result file in the usage record"
  # the folder name as codex-call accepts it: no space, no character outside ASCII, no leading dot or dash
  odd="$fx/-a b 資料.x"; mkdir -p "$odd"; rm -f "$fx/requests"
  ( cd "$odd" && CODEX_RUNTIME_ERROR="" CODEX_CALL="$fx/codex-call" MODEL=m EFFORT=e MAX_TIME=900 OUT="$fx/out.md" PROMPT_FILE="$fx/prompt.txt" bash "$fx/start.sh" >/dev/null 2>&1 )
  label=$(sed -n 's/.*--usage-project \([^ ]*\) .*/\1/p' "$fx/requests")
  if printf '%s' "$label" | LC_ALL=C grep -Eq '^repo:-a_b_+\.x\.[0-9a-f]{8}$'; then pass "$producer_skill names the project in characters that codex-call accepts"; else fail "$producer_skill names the project in characters that codex-call accepts (got '$label')"; fi
  rm -f "$fx/requests"; run_start >/dev/null
  assert_eq "RUNNING poll_status=0" "$(run_poll | tr '\n' ' ' | sed 's/ $//')" "$producer_skill first poll: still running"
  assert_eq "RUNNING poll_status=0" "$(run_poll | tr '\n' ' ' | sed 's/ $//')" "$producer_skill second poll: still running"
  assert_eq "DONE $fx/out.md poll_status=0" "$(run_poll | tr '\n' ' ' | sed 's/ $//')" "$producer_skill third poll: done, with the output path"
  assert_eq "1" "$(wc -l <"$fx/requests" | tr -d ' ')" "$producer_skill sends one request however many polls it takes"
  rm -f "$fx/polls"; printf 'FAILED 429 rate limit reached\n' >"$fx/states"
  assert_eq "FAILED 429 rate limit reached poll_status=2" "$(run_poll | tr '\n' ' ' | sed 's/ $//')" "$producer_skill poll reports a failure with its reason"
  rm -f "$fx/polls"; printf 'TIMEOUT\n' >"$fx/states"
  assert_eq "TIMEOUT poll_status=3" "$(run_poll | tr '\n' ' ' | sed 's/ $//')" "$producer_skill poll reports the worker's own timeout (the inner limit expired first)"
  # The outer limit expires first: the harness ends one poll call; the run is untouched and the next poll answers.
  rm -f "$fx/polls"; printf 'HANG\nDONE %s\n' "$fx/out.md" >"$fx/states"
  if command -v timeout >/dev/null 2>&1; then
    timeout 1 bash "$fx/poll.sh" "$fx/codex-call" "0123456789abcdef0123456789abcdef" >/dev/null 2>&1
    assert_eq "DONE $fx/out.md poll_status=0" "$(run_poll | tr '\n' ' ' | sed 's/ $//')" "$producer_skill: a poll ended by the harness loses nothing, the next poll answers"
    assert_eq "1" "$(wc -l <"$fx/requests" | tr -d ' ')" "$producer_skill: and no second request is sent"
  else
    skip "$producer_skill: a poll ended by the harness" "no timeout command on this machine"
  fi
  rm -f "$fx/requests"; : >"$fx/refuse-start"
  start_out=$(run_start)
  assert_contains "$start_out" "start_status=1" "$producer_skill: a start that fails reports a non-zero status"
  assert_contains "$start_out" "run_id=" "$producer_skill: and prints an empty run id, so nothing is polled"
  refute_contains "$start_out" "run_id=0123" "$producer_skill: no run id is invented for a failed start"
  rm -f "$fx/refuse-start" "$fx/requests"
  start_out=$(run_start package_corruption)
  assert_eq "" "$start_out" "$producer_skill: a runtime preflight error starts nothing"
  assert_no_file "$fx/requests" "$producer_skill: and sends nothing"
done
[ -n "$wait_fixture" ] && rm -rf "$wait_fixture"

# Build a controlled Darwin fixture. The wrapper copy receives a fixture-only
# expected hash; the committed wrapper remains pinned to the real snapshot.
make_wrapper_fixture() {
  local fixture_root="$1" runtime_body="$2"
  mkdir -p "$fixture_root/bin" "$fixture_root/stubs"
  printf '%s\n' "$runtime_body" > "$fixture_root/bin/codex-call"
  chmod +x "$fixture_root/bin/codex-call"

  # The production snapshot uses /usr/bin/swift in its shebang. Replace that
  # fixed interpreter in the wrapper copy with a controllable fixture path so
  # readiness tests do not accidentally pass via the maintainer's machine.
  local fixture_swift="$fixture_root/fixed-swift"
  printf '#!/bin/sh\nprintf "Swift version fixture\\n"\n' > "$fixture_swift"
  chmod +x "$fixture_swift"

  local fixture_sha
  fixture_sha=$(shasum -a 256 "$fixture_root/bin/codex-call" | awk '{print $1}')
  sed \
    -e "s/$PINNED_SHA256/$fixture_sha/g" \
    -e "s#/usr/bin/swift#$fixture_swift#g" \
    "$SOURCE_WRAPPER" > "$fixture_root/bin/codex-pro-call"
  chmod +x "$fixture_root/bin/codex-pro-call"

  ln -s "$(command -v bash)" "$fixture_root/stubs/bash"
  for tool in dirname shasum awk head; do
    if command -v "$tool" >/dev/null 2>&1; then
      ln -s "$(command -v "$tool")" "$fixture_root/stubs/$tool"
    fi
  done
  printf '#!/bin/sh\nprintf "Darwin\\n"\n' > "$fixture_root/stubs/uname"
  printf '#!/bin/sh\nprintf "Swift version fixture\\n"\n' > "$fixture_root/stubs/swift"
  chmod +x "$fixture_root/stubs/uname" "$fixture_root/stubs/swift"
}

run_wrapper_capture() {
  local wrapper="$1" fixture_path="$2"
  shift 2
  local status=0 output
  output=$(PATH="$fixture_path" "$wrapper" "$@" 2>&1) || status=$?
  printf '%s\n%s\n' "$status" "$output"
}

if ! RUNTIME_TMP_PARENT=$(cd "${TMPDIR:-/tmp}" 2>/dev/null && pwd -P) \
    || [ -z "$RUNTIME_TMP_PARENT" ] || [ "$RUNTIME_TMP_PARENT" = "/" ]; then
  echo "FATAL: runtime matrix requires a non-root temporary parent directory" >&2
  exit 2
fi
RUNTIME_MATRIX_ROOT=""

runtime_matrix_root_is_safe() {
  local candidate="$1" parent base
  [ -n "$candidate" ] || return 1
  parent=$(cd "$(dirname "$candidate")" 2>/dev/null && pwd -P) || return 1
  base=$(basename "$candidate")
  [ "$parent" = "$RUNTIME_TMP_PARENT" ] || return 1
  case "$base" in
    codex-runtime-matrix.*) return 0 ;;
    *) return 1 ;;
  esac
}

cleanup_runtime_matrix() {
  local candidate="${RUNTIME_MATRIX_ROOT:-}"
  [ -n "$candidate" ] || return 0
  if ! runtime_matrix_root_is_safe "$candidate"; then
    printf 'FATAL: refusing unsafe runtime matrix cleanup path: %s\n' "$candidate" >&2
    return 1
  fi
  if [ -e "$candidate" ]; then
    rm -rf -- "$candidate"
  fi
  RUNTIME_MATRIX_ROOT=""
}

# ── Wrapper controlled matrix (offline; no OAuth or network) ─────
if [ -x "$SOURCE_WRAPPER" ]; then
  matrix_root=""
  if ! matrix_root=$(mktemp -d "$RUNTIME_TMP_PARENT/codex-runtime-matrix.XXXXXX") \
      || [ -z "$matrix_root" ] || [ ! -d "$matrix_root" ] \
      || ! runtime_matrix_root_is_safe "$matrix_root"; then
    fail "wrapper controlled matrix creates an isolated temporary root"
  else
    RUNTIME_MATRIX_ROOT="$matrix_root"
    trap cleanup_runtime_matrix EXIT
    trap 'exit 130' HUP INT TERM
    pass "wrapper controlled matrix creates an isolated temporary root"

  # Unsupported platform stops before Swift/runtime checks.
  mkdir -p "$matrix_root/linux-stubs"
  ln -s "$(command -v bash)" "$matrix_root/linux-stubs/bash"
  if command -v dirname >/dev/null 2>&1; then
    ln -s "$(command -v dirname)" "$matrix_root/linux-stubs/dirname"
  fi
  printf '#!/bin/sh\nprintf "Linux\\n"\n' > "$matrix_root/linux-stubs/uname"
  chmod +x "$matrix_root/linux-stubs/uname"
  unsupported=$(run_wrapper_capture "$SOURCE_WRAPPER" "$matrix_root/linux-stubs" --check)
  unsupported_status=$(printf '%s\n' "$unsupported" | sed -n '1p')
  unsupported_output=$(printf '%s\n' "$unsupported" | sed '1d')
  if [ "$unsupported_status" -ne 0 ]; then
    pass "unsupported platform exits non-zero"
  else
    fail "unsupported platform exits non-zero"
  fi
  assert_prefix "$unsupported_output" "error=unsupported_platform" "unsupported platform is machine-readable"

  fixture="$matrix_root/path with spaces"
  make_wrapper_fixture "$fixture" '#!/usr/bin/env bash
printf "%s\\n" "$@" > "$CAPTURE_PATH"
exit "${RUNTIME_EXIT:-0}"'
  capture_path="$matrix_root/received-arguments"
  status=0
  PATH="$fixture/stubs" CAPTURE_PATH="$capture_path" RUNTIME_EXIT=37 \
    "$fixture/bin/codex-pro-call" "first" "two words" "--flag=value" >/dev/null 2>&1 || status=$?
  assert_eq "37" "$status" "wrapper preserves runtime exit status"
  if [ -r "$capture_path" ]; then
    received=$(<"$capture_path")
    assert_eq $'first\ntwo words\n--flag=value' "$received" "wrapper preserves ordered arguments exactly once"
  else
    fail "wrapper invokes fixture runtime exactly once (capture missing)"
  fi

  rm -f "$fixture/bin/codex-call"
  missing=$(run_wrapper_capture "$fixture/bin/codex-pro-call" "$fixture/stubs" --check)
  missing_status=$(printf '%s\n' "$missing" | sed -n '1p')
  missing_output=$(printf '%s\n' "$missing" | sed '1d')
  assert_nonzero_status "$missing_status" "missing runtime exits non-zero"
  assert_prefix "$missing_output" "error=runtime_missing" "missing runtime is machine-readable"

  printf '#!/bin/sh\nexit 0\n' > "$fixture/bin/codex-call"
  chmod 644 "$fixture/bin/codex-call"
  not_executable=$(run_wrapper_capture "$fixture/bin/codex-pro-call" "$fixture/stubs" --check)
  not_executable_status=$(printf '%s\n' "$not_executable" | sed -n '1p')
  not_executable_output=$(printf '%s\n' "$not_executable" | sed '1d')
  assert_nonzero_status "$not_executable_status" "non-executable runtime exits non-zero"
  assert_prefix "$not_executable_output" "error=runtime_not_executable" "non-executable runtime is machine-readable"

  chmod +x "$fixture/bin/codex-call"
  hash_mismatch=$(run_wrapper_capture "$fixture/bin/codex-pro-call" "$fixture/stubs" --check)
  hash_mismatch_status=$(printf '%s\n' "$hash_mismatch" | sed -n '1p')
  hash_mismatch_output=$(printf '%s\n' "$hash_mismatch" | sed '1d')
  assert_nonzero_status "$hash_mismatch_status" "runtime hash mismatch exits non-zero"
  assert_prefix "$hash_mismatch_output" "error=hash_mismatch" "runtime hash mismatch is machine-readable"

  # A symlink is not the packaged regular runtime, even when its target has the
  # expected bytes and executable mode.
  symlink_fixture="$matrix_root/runtime-symlink"
  make_wrapper_fixture "$symlink_fixture" '#!/usr/bin/env bash
exit 0'
  mv "$symlink_fixture/bin/codex-call" "$symlink_fixture/runtime-target"
  ln -s ../runtime-target "$symlink_fixture/bin/codex-call"
  runtime_symlink=$(run_wrapper_capture "$symlink_fixture/bin/codex-pro-call" "$symlink_fixture/stubs" --check)
  runtime_symlink_status=$(printf '%s\n' "$runtime_symlink" | sed -n '1p')
  runtime_symlink_output=$(printf '%s\n' "$runtime_symlink" | sed '1d')
  assert_nonzero_status "$runtime_symlink_status" "symlink runtime exits non-zero"
  assert_prefix "$runtime_symlink_output" "error=runtime_missing" "symlink runtime reports package corruption"

  # The wrapper must check the same fixed interpreter named by the runtime
  # snapshot. A different PATH swift must not make readiness succeed.
  swift_fixture="$matrix_root/fixed-swift-preflight"
  make_wrapper_fixture "$swift_fixture" "#!$swift_fixture/fixed-swift
exit 0"
  rm -f "$swift_fixture/fixed-swift"
  swift_missing=$(run_wrapper_capture "$swift_fixture/bin/codex-pro-call" "$swift_fixture/stubs" --check)
  swift_missing_status=$(printf '%s\n' "$swift_missing" | sed -n '1p')
  swift_missing_output=$(printf '%s\n' "$swift_missing" | sed '1d')
  assert_nonzero_status "$swift_missing_status" "missing fixed Swift exits non-zero"
  assert_prefix "$swift_missing_output" "error=swift_missing" "missing fixed Swift is machine-readable"

    if ! cleanup_runtime_matrix; then
      fail "wrapper controlled matrix cleans only its validated temporary root"
    fi
    trap - EXIT HUP INT TERM
  fi
else
  fail "wrapper controlled matrix runs (source wrapper unavailable)"
fi

# ── macOS offline release smoke ──────────────────────────────────
run_macos_smoke() {
  local executed=0 status=0 output
  if [ "$(uname -s)" != "Darwin" ]; then
    fail "macOS runtime smoke unavailable: error=unsupported_platform"
    return
  fi

  executed=$((executed + 1))
  output=$(swift --version 2>&1) || status=$?
  if [ "$status" -eq 0 ] && [ -n "$output" ]; then
    pass "macOS smoke executes swift --version"
  else
    fail "macOS smoke executes swift --version (exit=$status)"
  fi

  executed=$((executed + 1))
  status=0
  output=$("$REPO_ROOT/bin/codex-pro-call" --check 2>&1) || status=$?
  if [ "$status" -eq 0 ]; then
    assert_prefix "$output" "ok runtime=" "macOS smoke executes generated wrapper --check"
  else
    fail "macOS smoke executes generated wrapper --check (exit=$status output='$output')"
  fi

  executed=$((executed + 1))
  status=0
  output=$("$REPO_ROOT/bin/codex-call" \
    --selftest-error-extract '{"error":{"message":"offline self-test"}}' 2>&1) || status=$?
  if [ "$status" -eq 0 ]; then
    assert_eq "offline self-test" "$output" "macOS smoke executes vendored runtime offline self-test"
  else
    fail "macOS smoke executes vendored runtime offline self-test (exit=$status)"
  fi

  if [ "$executed" -gt 0 ]; then
    pass "macOS runtime smoke did not silently skip all checks"
  else
    fail "macOS runtime smoke executed zero checks"
  fi
}

[ "$TEST_MODE" != "--smoke" ] || run_macos_smoke

report_summary "codex-runtime"
