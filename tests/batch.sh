#!/usr/bin/env bash
# tests/batch.sh — Layer 2: structural & semantic checks for the batch skill.
# Verifies the explicit-exception markers in SKILL.md and the parallel
# orchestration markers inside the bundled script-template.sh, runs scripts
# generated from the template against a stand-in codex (#11, #38), and checks
# the pinned sha256 (independent of the static layer check).

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/assert.sh"

BATCH_SKILL="$REPO_ROOT/plugins/codex-pro/skills/codex-batch/SKILL.md"
BATCH_TEMPLATE="$REPO_ROOT/plugins/codex-pro/skills/codex-batch/references/script-template.sh"
BATCH_TEMPLATE_SHA256="ecff509b2782686519054d37011e6f7e2f294b8d4eb6e426397693d04e047787"

assert_file "$BATCH_SKILL" "batch SKILL.md exists"
assert_file "$BATCH_TEMPLATE" "batch script-template.sh exists"

# ── SKILL.md explicit-exception markers ──────────────────────────
ex_count=$(grep -c -i "exception" "$BATCH_SKILL" 2>/dev/null || true)
con_count=$(grep -c -i "constraint" "$BATCH_SKILL" 2>/dev/null || true)
[ -z "$ex_count" ] && ex_count=0
[ -z "$con_count" ] && con_count=0
if [ "$ex_count" -ge 1 ]; then
  pass "SKILL.md contains 'exception' (count=$ex_count)"
else
  fail "SKILL.md missing 'exception' marker"
fi
if [ "$con_count" -ge 1 ]; then
  pass "SKILL.md contains 'constraint' (count=$con_count)"
else
  fail "SKILL.md missing 'constraint' marker"
fi
if grep -q "Design constraint #1" "$BATCH_SKILL"; then
  pass "SKILL.md explicitly names 'Design constraint #1'"
else
  fail "SKILL.md does not name 'Design constraint #1'"
fi

# ── script-template.sh: codex invocation ─────────────────────────
# Accept either the literal `codex exec` or the variable expansion
# `"$CODEX" exec` — both are semantically equivalent to "spawn codex
# exec" per the upstream codex-batch design.
if grep -E -q '("\$CODEX" exec|codex exec)' "$BATCH_TEMPLATE"; then
  pass "script-template invokes codex exec (literal or via \$CODEX)"
else
  fail "script-template missing codex exec invocation"
fi

if grep -q -- '--full-auto' "$BATCH_TEMPLATE"; then
  pass "script-template uses --full-auto flag"
else
  fail "script-template missing --full-auto flag"
fi

# ── script-template.sh: parallel orchestration markers ──────────
# Background job spawning ('&' at end of a command line)
if grep -E -q '[^&]& *$' "$BATCH_TEMPLATE"; then
  pass "script-template contains background job marker '&'"
else
  fail "script-template missing background job marker '&'"
fi

# wait — synchronisation
if grep -E -q '^\s*wait\s*$' "$BATCH_TEMPLATE"; then
  pass "script-template contains 'wait' synchronisation"
else
  fail "script-template missing 'wait' synchronisation"
fi

# ── Values are data, never shell source (#11, #38) ──────────────
if grep -Eq '(^|[^A-Za-z_])eval([^A-Za-z_]|$)' <(grep -v '^[[:space:]]*#' "$BATCH_TEMPLATE"); then
  fail "script-template has no eval outside comments"
else
  pass "script-template has no eval outside comments"
fi
if grep -Eq '<<-?[[:space:]]*[A-Za-z_"]' "$BATCH_TEMPLATE"; then
  fail "script-template has no heredoc (the prompt is read from a file)"
else
  pass "script-template has no heredoc (the prompt is read from a file)"
fi
if grep -Eq '^[A-Z_]+="[^"$]*__[A-Z_]+__' "$BATCH_TEMPLATE"; then
  fail "script-template has no placeholder inside double quotes"
else
  pass "script-template has no placeholder inside double quotes"
fi

batch_tmp=$(mktemp -d "${TMPDIR:-/tmp}/codex-batch-test.XXXXXX") || batch_tmp=""
if [ -z "$batch_tmp" ] || [ ! -d "$batch_tmp" ]; then
  fail "temporary directory for the batch script cases"
else
  trap 'rm -rf "$batch_tmp"' EXIT
  # A stand-in for codex: copies its stdin to the file named after -o.
  cat >"$batch_tmp/fake-codex" <<'FAKE'
#!/usr/bin/env bash
out=""
while [ $# -gt 0 ]; do
  if [ "$1" = "-o" ]; then out="$2"; shift; fi
  shift
done
cat >"$out"
FAKE
  chmod +x "$batch_tmp/fake-codex"

  # fill_batch_case <dir> <ref> <pattern> <chunks...> — fills the template the
  # way the skill is told to: every value single-quoted, ' written as '\''.
  # Chunk names come from the environment variable CHUNK_NAME_PAIRS (id=name lines).
  fill_batch_case() {
    python3 -I - "$BATCH_TEMPLATE" "$batch_tmp/fake-codex" "$@" <<'PY_FILL'
import os
import sys
from pathlib import Path
template, codex, out_dir, ref, pattern, *chunks = sys.argv[1:]
q = lambda value: value.replace("'", "'\\''")
text = Path(template).read_text(encoding="utf-8")
pairs = [line.split("=", 1) for line in os.environ.get("CHUNK_NAME_PAIRS", "").splitlines() if line]
for token, value in (
    ("__REF_FILE__", q(ref)), ("__MODEL__", q("model-$(touch PWNED-model)")),
    ("__REASONING__", q("xhigh")), ("__OUTPUT_PATTERN__", q(pattern)),
    ("__ALL_CHUNKS__", " ".join(f"'{q(c)}'" for c in chunks)),
    ("__CHUNK_NAMES__", "\n".join(f"'{q(k)}' '{q(v)}'" for k, v in pairs)),
):
    assert token in text, token
    text = text.replace(token, value)
codex_line = 'CODEX="/opt/homebrew/bin/codex"'
assert text.count(codex_line) == 1
text = text.replace(codex_line, "CODEX='" + q(codex) + "'")
Path(out_dir, "generate.sh").write_text(text, encoding="utf-8")
PY_FILL
  }

  # 1. A LaTeX prompt with shell syntax reaches codex unchanged; nothing in it runs.
  case1="$batch_tmp/case1"; mkdir -p "$case1"
  printf 'reference\n' >"$case1/ref's \$(touch PWNED-ref).tex"
  cat >"$case1/prompt-template.txt" <<'PROMPT'
Solve Chapter ${ch} (${chunk_name}). Keep $x$ and $$y^2$$ and \frac{a}{b} and \\ as written.
Do not run $(touch PWNED-prompt) or `touch PWNED-backtick` or ${HOME} or $HOME.
PROMPT_EOF
"quoted" 'single' & done; ${ch} again.
PROMPT
  CHUNK_NAME_PAIRS="2=R&D's \$(touch PWNED-name) \`x\`" \
    fill_batch_case "$case1" "$case1/ref's \$(touch PWNED-ref).tex" 'ch${ch}_$(touch PWNED-pattern)`id`.tex' 2
  ( cd "$case1" && bash generate.sh >run.out 2>&1 ); case1_exit=$?
  assert_eq "0" "$case1_exit" "generated script runs with shell syntax in every value (exit 0)"
  expected_prompt="$batch_tmp/expected1"
  cat >"$expected_prompt" <<'EXPECTED'
Solve Chapter 2 (R&D's $(touch PWNED-name) `x`). Keep $x$ and $$y^2$$ and \frac{a}{b} and \\ as written.
Do not run $(touch PWNED-prompt) or `touch PWNED-backtick` or ${HOME} or $HOME.
PROMPT_EOF
"quoted" 'single' & done; 2 again.
EXPECTED
  case1_out="$case1/ch2_\$(touch PWNED-pattern)\`id\`.tex"
  if [ -f "$case1_out" ] && cmp -s "$case1_out" "$expected_prompt"; then
    pass "the prompt reaches codex byte for byte, with only \${ch} and \${chunk_name} replaced"
  else
    fail "the prompt reaches codex byte for byte, with only \${ch} and \${chunk_name} replaced (output: $(ls "$case1" | tr '\n' ' '))"
  fi
  pwned=$(find "$batch_tmp" -name 'PWNED-*' | wc -l | tr -d ' ')
  assert_eq "0" "$pwned" "no command substitution in a prompt, pattern, name, model or path was run"

  # 2. A pattern that leaves the output directory is refused before any chunk starts.
  case2="$batch_tmp/case2"; mkdir -p "$case2/out"
  printf 'reference\n' >"$case2/out/ref.tex"; printf 'p ${ch}\n' >"$case2/out/prompt-template.txt"
  fill_batch_case "$case2/out" "$case2/out/ref.tex" '../escaped_${ch}.tex' 2 3
  ( cd "$case2/out" && bash generate.sh >run.out 2>&1 ); case2_exit=$?
  if [ "$case2_exit" -ne 0 ] && [ ! -e "$case2/escaped_2.tex" ] && [ ! -e "$case2/escaped_3.tex" ] \
      && grep -q "is not a file name inside" "$case2/out/run.out"; then
    pass "an output pattern with a directory part is refused and writes nothing outside"
  else
    fail "an output pattern with a directory part is refused and writes nothing outside (exit=$case2_exit)"
  fi

  # 3. A chunk id given on the command line cannot carry a path or shell syntax.
  case3="$batch_tmp/case3"; mkdir -p "$case3/out"
  printf 'reference\n' >"$case3/out/ref.tex"; printf 'p ${ch}\n' >"$case3/out/prompt-template.txt"
  fill_batch_case "$case3/out" "$case3/out/ref.tex" 'ch${ch}.tex' 2
  for bad_id in '../../escaped' '$(touch PWNED-id)' 'a b' '..'; do
    ( cd "$case3/out" && bash generate.sh "$bad_id" >run.out 2>&1 ); bad_exit=$?
    if [ "$bad_exit" -ne 0 ] && grep -q "chunk id" "$case3/out/run.out" \
        && [ -z "$(find "$case3" -name '*.tex' ! -name ref.tex)" ]; then
      pass "chunk id '$bad_id' is refused before any chunk starts"
    else
      fail "chunk id '$bad_id' is refused before any chunk starts (exit=$bad_exit)"
    fi
  done
  pwned=$(find "$batch_tmp" -name 'PWNED-*' | wc -l | tr -d ' ')
  assert_eq "0" "$pwned" "no chunk id was run as a command"

  # 4. An output file that is a symbolic link is refused.
  case4="$batch_tmp/case4"; mkdir -p "$case4/out"
  printf 'reference\n' >"$case4/out/ref.tex"; printf 'p ${ch}\n' >"$case4/out/prompt-template.txt"
  ln -s "$case4/target.tex" "$case4/out/ch2.tex"
  fill_batch_case "$case4/out" "$case4/out/ref.tex" 'ch${ch}.tex' 2
  ( cd "$case4/out" && bash generate.sh >run.out 2>&1 ); case4_exit=$?
  if [ "$case4_exit" -ne 0 ] && [ ! -e "$case4/target.tex" ]; then
    pass "an output file that is a symbolic link is refused"
  else
    fail "an output file that is a symbolic link is refused (exit=$case4_exit)"
  fi

  # 5. A missing prompt file stops the run.
  case5="$batch_tmp/case5"; mkdir -p "$case5"
  printf 'reference\n' >"$case5/ref.tex"
  fill_batch_case "$case5" "$case5/ref.tex" 'ch${ch}.tex' 2
  ( cd "$case5" && bash generate.sh >run.out 2>&1 ); case5_exit=$?
  if [ "$case5_exit" -ne 0 ] && grep -q "Prompt template not found" "$case5/run.out"; then
    pass "a missing prompt-template.txt stops the run"
  else
    fail "a missing prompt-template.txt stops the run (exit=$case5_exit)"
  fi
fi

# ── Pinned sha256 (independent verification) ────────────────────
assert_sha256 "$BATCH_TEMPLATE" "$BATCH_TEMPLATE_SHA256" "batch template sha256 (independent of static layer)"

report_summary "batch"
