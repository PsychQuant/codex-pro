#!/usr/bin/env bash
# tests/run-dispatcher.sh — regression for dispatcher exit-status handling.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DISPATCHER="$SCRIPT_DIR/run.sh"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/assert.sh"

if ! DISPATCHER_TMP_PARENT=$(cd "${TMPDIR:-/tmp}" 2>/dev/null && pwd -P) \
    || [ -z "$DISPATCHER_TMP_PARENT" ] || [ "$DISPATCHER_TMP_PARENT" = "/" ]; then
  echo "FATAL: dispatcher regression requires a non-root temporary parent" >&2
  exit 2
fi
DISPATCHER_TEST_ROOT=""

dispatcher_test_root_is_safe() {
  local candidate="$1" parent base
  [ -n "$candidate" ] || return 1
  parent=$(cd "$(dirname "$candidate")" 2>/dev/null && pwd -P) || return 1
  base=$(basename "$candidate")
  [ "$parent" = "$DISPATCHER_TMP_PARENT" ] || return 1
  case "$base" in
    codex-run-dispatcher-tests.*) return 0 ;;
    *) return 1 ;;
  esac
}

cleanup_dispatcher_test_root() {
  local candidate="${DISPATCHER_TEST_ROOT:-}"
  [ -n "$candidate" ] || return 0
  if ! dispatcher_test_root_is_safe "$candidate"; then
    printf 'FATAL: refusing unsafe dispatcher fixture cleanup path: %s\n' "$candidate" >&2
    return 1
  fi
  if [ -e "$candidate" ]; then
    rm -rf -- "$candidate"
  fi
  DISPATCHER_TEST_ROOT=""
}

if ! DISPATCHER_TEST_ROOT=$(mktemp -d \
    "$DISPATCHER_TMP_PARENT/codex-run-dispatcher-tests.XXXXXX") \
    || [ -z "$DISPATCHER_TEST_ROOT" ] || [ ! -d "$DISPATCHER_TEST_ROOT" ] \
    || ! dispatcher_test_root_is_safe "$DISPATCHER_TEST_ROOT"; then
  echo "FATAL: could not create a safe dispatcher fixture root" >&2
  exit 2
fi
trap cleanup_dispatcher_test_root EXIT
trap 'exit 130' HUP INT TERM

printf '%s\n' \
  '#!/usr/bin/env bash' \
  'echo "fixture fatal: no summary" >&2' \
  'exit 17' \
  > "$DISPATCHER_TEST_ROOT/fatal-no-summary.sh"

printf '%s\n' \
  '#!/usr/bin/env bash' \
  'printf "fixture summary: 1 pass / 0 fail / 1 total\n"' \
  'exit 23' \
  > "$DISPATCHER_TEST_ROOT/passing-summary-nonzero.sh"

printf '%s\n' \
  '#!/usr/bin/env bash' \
  'echo "fixture completed without an assertion report"' \
  'exit 0' \
  > "$DISPATCHER_TEST_ROOT/zero-no-summary.sh"

run_fixture_case() {
  local layer="$1" expected_exit="$2" label="$3" status=0 output
  output=$(CODEX_PRO_RUN_FIXTURE_DIR="$DISPATCHER_TEST_ROOT" \
    CODEX_PRO_RUN_FIXTURE_LAYERS="$layer" \
    bash "$DISPATCHER" 2>&1) || status=$?

  if [ "$status" -ne 0 ]; then
    pass "$label makes dispatcher aggregate exit non-zero"
  else
    fail "$label makes dispatcher aggregate exit non-zero (actual=0; false-green)"
  fi
  assert_contains "$output" "exit=$expected_exit" \
    "$label preserves the original layer exit status"
  assert_contains "$output" "Layers:     0 pass / 1 fail" \
    "$label counts the fixture as a failed layer"
}

run_fixture_case fatal-no-summary 17 "fatal layer without summary"
run_fixture_case passing-summary-nonzero 23 "zero-failure summary followed by non-zero exit"
run_fixture_case zero-no-summary 0 "zero-exit layer without summary"

# spectra-scenario: tests / Some layers are named on the command line
# Layer names on the command line pick from the list; a name that is not in it stops the run before any layer.
printf '%s\n' '#!/usr/bin/env bash' 'echo "ran good"' 'echo "good summary: 1 pass / 0 fail / 1 total"' \
  > "$DISPATCHER_TEST_ROOT/good.sh"
run_named() {
  CODEX_PRO_RUN_FIXTURE_DIR="$DISPATCHER_TEST_ROOT" CODEX_PRO_RUN_FIXTURE_LAYERS="good fatal-no-summary" \
    bash "$DISPATCHER" "$@" 2>&1
}
status=0; output=$(run_named good) || status=$?
assert_eq 0 "$status" "a named layer decides the exit status alone"
assert_contains "$output" "Layers:     1 pass / 0 fail" "only the named layer runs"
printf '%s\n' '#!/usr/bin/env bash' 'echo "ran second"' 'echo "second summary: 1 pass / 0 fail / 1 total"' \
  > "$DISPATCHER_TEST_ROOT/second.sh"
output=$(CODEX_PRO_RUN_FIXTURE_DIR="$DISPATCHER_TEST_ROOT" CODEX_PRO_RUN_FIXTURE_LAYERS="good second" \
  bash "$DISPATCHER" second good 2>&1)
assert_eq "ran second ran good" "$(printf '%s\n' "$output" | sed -n 's/^.*\(ran [a-z]*\)$/\1/p' | tr '\n' ' ' | sed 's/ $//')" \
  "named layers run in the order given"
for unknown in nope "" "good fatal-no-summary" "good fatal-no-summary x"; do
  status=0; output=$(run_named good "$unknown") || status=$?
  assert_eq 2 "$status" "the unknown layer '$unknown' stops the run"
  assert_contains "$output" "unknown layer: '$unknown'" "the message names the unknown layer '$unknown'"
  case "$output" in
    *"ran good"*) fail "no layer runs when '$unknown' is unknown" ;;
    *) pass "no layer runs when '$unknown' is unknown" ;;
  esac
done

if ! cleanup_dispatcher_test_root; then
  fail "dispatcher regression cleans only its validated temporary root"
fi
trap - EXIT HUP INT TERM

report_summary "run-dispatcher"
exit $?
