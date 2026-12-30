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

# run_fixture_case <layer> <its exit status> <label> : the layer fails. $output keeps what the dispatcher printed.
run_fixture_case() {
  local layer="$1" expected_exit="$2" label="$3" status=0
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

# A call to a helper that does not exist is a check that did not run (#63). bash 4 and later end the layer; with bash 3.2
# (the second fixture, on every bash) the layer goes on to its summary, and the dispatcher reads the message of the shell.
# spectra-scenario: tests / A helper that does not exist fails its layer
if [ "${BASH_VERSINFO[0]}" -ge 4 ]; then
  printf '%s\n' '#!/usr/bin/env bash' "source $(printf %q "$SCRIPT_DIR/lib/assert.sh")" 'pass "one"' \
    '( assert_nothing_like_this a b >/dev/null )' 'report_summary "missing-helper"' \
    > "$DISPATCHER_TEST_ROOT/missing-helper.sh"
  run_fixture_case missing-helper 143 "a call to a helper that does not exist"
else
  skip "a call to a helper that does not exist ends the layer" "bash ${BASH_VERSION} has no command_not_found_handle"
fi
printf '%s\n' '#!/usr/bin/env bash' 'unset -f command_not_found_handle' '( assert_nothing_like_this a b >/dev/null )' \
  'echo "fixture summary: 1 pass / 0 fail / 1 total"' > "$DISPATCHER_TEST_ROOT/missing-helper-old-bash.sh"
run_fixture_case missing-helper-old-bash 0 "a helper that does not exist, in a layer that goes on"
assert_contains "$output" "missing-helper-old-bash.sh: line 3: assert_nothing_like_this: command not found" \
  "the dispatcher names the helper and the line"
if [ "${BASH_VERSINFO[0]}" -ge 4 ]; then
  printf '%s\n' '#!/usr/bin/env bash' "source $(printf %q "$SCRIPT_DIR/lib/assert.sh")" "trap '' TERM" 'pass "one"' \
    'assert_nothing_like_this a b' 'report_summary "ignores-term"' > "$DISPATCHER_TEST_ROOT/ignores-term.sh"
  run_fixture_case ignores-term 0 "a helper that does not exist, in a layer that ignores SIGTERM"
fi
# The helpers for texts take three arguments: a call where two of them were joined compares something else.
for helper in assert_eq assert_contains refute_contains; do
  out=$(source "$SCRIPT_DIR/lib/assert.sh"; PASS_COUNT=0 FAIL_COUNT=0; "$helper" "a" "b and its message"; echo "$PASS_COUNT $FAIL_COUNT")
  assert_contains "$out" "$helper takes 3 arguments and got 2" "$helper refuses a call with two arguments"
  assert_eq "0 1" "$(tail -1 <<<"$out")" "$helper counts such a call as a failure"
done
# Without a temporary directory "$WORK/..." names a path in the root directory: the layer has to stop before its first check.
# spectra-scenario: tests / A layer without a temporary directory stops
mkdir -p "$DISPATCHER_TEST_ROOT/no-mktemp"
printf '%s\n' '#!/bin/sh' 'echo "mktemp: no" >&2' 'exit 1' > "$DISPATCHER_TEST_ROOT/no-mktemp/mktemp"
chmod +x "$DISPATCHER_TEST_ROOT/no-mktemp/mktemp"
printf '%s\n' '#!/usr/bin/env bash' "PATH=$(printf %q "$DISPATCHER_TEST_ROOT/no-mktemp"):\$PATH" \
  "source $(printf %q "$SCRIPT_DIR/lib/assert.sh")" 'pass "a check of this layer"' 'report_summary "no-temporary-directory"' \
  > "$DISPATCHER_TEST_ROOT/no-temporary-directory.sh"
run_fixture_case no-temporary-directory 1 "a layer without a temporary directory"
assert_contains "$output" "FATAL: no temporary directory" "the layer says that it has no temporary directory"
refute_contains "$output" "a check of this layer" "and runs none of its checks"
# In a git hook the variables of git name the repository of the caller, and fixtures were committed there.
# spectra-scenario: tests / Fixtures stay out of the caller's repository
git init -q "$DISPATCHER_TEST_ROOT/caller"
printf '%s\n' '#!/usr/bin/env bash' "source $(printf %q "$SCRIPT_DIR/lib/assert.sh")" 'work=$(mktemp -d)' \
  'assert_git_fixture "$work"; git -C "$work" commit -q --allow-empty -m fixture' \
  'assert_eq "fixture" "$(git -C "$work" log --format=%s)" "the fixture has its commit"; rm -rf "$work"' \
  'report_summary "git-variables"' > "$DISPATCHER_TEST_ROOT/git-variables.sh"
status=0
output=$(GIT_DIR="$DISPATCHER_TEST_ROOT/caller/.git" GIT_WORK_TREE="$DISPATCHER_TEST_ROOT/caller" \
  CODEX_PRO_RUN_FIXTURE_DIR="$DISPATCHER_TEST_ROOT" CODEX_PRO_RUN_FIXTURE_LAYERS=git-variables bash "$DISPATCHER" 2>&1) || status=$?
assert_eq 0 "$status" "a layer makes its fixture repository also in a git hook"
assert_eq "" "$(git -C "$DISPATCHER_TEST_ROOT/caller" log --all --format=%s 2>/dev/null)" "nothing is committed to the repository of the caller"
assert_eq "" "$(git -C "$DISPATCHER_TEST_ROOT/caller" config --local user.name)" "and its settings stay as they were"
# A program that a check runs may print the same words; only a line of the layer's own scripts counts.
printf '%s\n' '#!/usr/bin/env bash' 'echo "/x/block.sh: line 3: python3: command not found"' \
  'echo "fixture summary: 1 pass / 0 fail / 1 total"' > "$DISPATCHER_TEST_ROOT/quoted-message.sh"
status=0
output=$(CODEX_PRO_RUN_FIXTURE_DIR="$DISPATCHER_TEST_ROOT" CODEX_PRO_RUN_FIXTURE_LAYERS=quoted-message \
  bash "$DISPATCHER" 2>&1) || status=$?
assert_eq 0 "$status" "the message of another script does not fail the layer"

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
