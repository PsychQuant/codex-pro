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
  stat -f '%OLp' "$1" 2>/dev/null || stat -c '%a' "$1" 2>/dev/null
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
  # --json-schema (#29), and the background flags the producer skills wait with (#26).
  for runtime_flag in '--json-schema FILE' '--detach' '--poll' '--abort'; do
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
    '"$CODEX_CALL" \'; do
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
    '"$CODEX_CALL" \'; do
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
