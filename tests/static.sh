#!/usr/bin/env bash
# tests/static.sh — Layer 1: structural invariants for codex-pro artifacts.
# Verifies manifest schemas, SKILL.md frontmatter, shell syntax,
# template sha256 pin, and namespace consistency.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/assert.sh"

# Known-good invariants (locked by add-test-scenarios D5)
BATCH_TEMPLATE_SHA256="ecff509b2782686519054d37011e6f7e2f294b8d4eb6e426397693d04e047787"
PLUGIN_NAME="codex-pro"
NAMESPACE_PREFIX="/codex-pro:"
OBSOLETE_NAMESPACE="/codex-pro-setup"
OBSOLETE_PLUGIN_NAME="codex-pro-setup"

# ── Prerequisites ────────────────────────────────────────────────
if ! command -v python3 >/dev/null 2>&1; then
  echo "FATAL: python3 not on PATH (install Xcode Command Line Tools)" >&2
  exit 2
fi

# ── 1. Manifest JSON parse + name alignment ─────────────────────
parse_json_field() {
  # parse_json_field <file> <python-expr-on-d>
  python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print($2)" "$1" 2>/dev/null
}

mp="$REPO_ROOT/.claude-plugin/marketplace.json"
sp="$REPO_ROOT/plugins/$PLUGIN_NAME/.claude-plugin/plugin.json"
assert_file "$mp" "marketplace.json exists"
assert_file "$sp" "plugin.json exists"

mp_name=$(parse_json_field "$mp" "d['name']" || true)
mp_plugin_name=$(parse_json_field "$mp" "d['plugins'][0]['name']" || true)
mp_plugin_source=$(parse_json_field "$mp" "d['plugins'][0]['source']" || true)
sp_name=$(parse_json_field "$sp" "d['name']" || true)
assert_eq "$PLUGIN_NAME" "$mp_name" "marketplace.name == codex-pro"
assert_eq "$PLUGIN_NAME" "$mp_plugin_name" "marketplace.plugins[0].name == codex-pro"
assert_eq "./plugins/$PLUGIN_NAME" "$mp_plugin_source" "marketplace.plugins[0].source aligned"
assert_eq "$PLUGIN_NAME" "$sp_name" "plugin.name == codex-pro"

# ── 2. SKILL.md frontmatter parse ───────────────────────────────
parse_skill_frontmatter() {
  # parse_skill_frontmatter <path> <field>
  python3 - "$1" "$2" <<'PY' 2>/dev/null
import sys, re
path, field = sys.argv[1], sys.argv[2]
content = open(path).read()
m = re.match(r"^---\n(.*?)\n---\n", content, re.DOTALL)
if not m:
    sys.exit(1)
# Naive YAML field lookup (no nested structures)
for line in m.group(1).splitlines():
    if line.startswith(field + ":"):
        print(line[len(field)+1:].strip())
        break
PY
}

for skill_dir in "$REPO_ROOT/plugins/$PLUGIN_NAME/skills/"*/; do
  skill_name=$(basename "$skill_dir")
  skill_md="${skill_dir}SKILL.md"
  assert_file "$skill_md" "SKILL.md exists for skill '$skill_name'"
  fm_name=$(parse_skill_frontmatter "$skill_md" "name")
  assert_eq "$skill_name" "$fm_name" "SKILL.md frontmatter name matches dir '$skill_name'"
  # allowed-tools containment check (handles single-line list "Bash, Read, ..."
  # or YAML block list). Extract frontmatter (between the first two `---`
  # delimiters), then grep inside for "Bash".
  if fm_block=$(awk '/^---$/{count++; next} count==1' "$skill_md") && grep -q "Bash" <<<"$fm_block"; then
    pass "SKILL.md '$skill_name' allowed-tools contains Bash"
  else
    fail "SKILL.md '$skill_name' allowed-tools missing Bash"
  fi
done

# Inline Python must be isolated from the project that invokes a skill (#55, #69).
# Include new skills and reference examples without maintaining a list of names.
check_inline_python() {
  find "$1" -type f \( -name SKILL.md -o -path '*/references/*.md' \) \
    -exec python3 -I -B "$SCRIPT_DIR/lib/inline_python.py" {} +
}
if inline_out=$(check_inline_python "$REPO_ROOT/plugins/$PLUGIN_NAME" 2>&1); then
  pass "inline Python in skills and reference examples uses -I -B"
else
  fail "inline Python requires -I -B before the program: $inline_out"
fi

inline_root=$(mktemp -d "${TMPDIR:-/tmp}/codex-pro-inline.XXXXXX") || exit 1
mkdir -p "$inline_root/skills/extra skill" "$inline_root/references"
skill_example="$inline_root/skills/extra skill/SKILL.md"
ref_example="$inline_root/references/example.md"
printf '%s\n' '```sh' 'python3 -I -B - "$RUN" <<PY' 'PY' '```' >"$skill_example"
printf '%s\n' '```bash' 'python3 -I -B -c "import json"' '```' >"$ref_example"
check_inline_python "$inline_root"
assert_eq 0 "$?" "inline Python: both examples are accepted with both flags"
sed 's/-I -B - /- -I -B /' "$skill_example" >"$inline_root/changed"
mv "$inline_root/changed" "$skill_example"
sed 's/-I -B //' "$ref_example" >"$inline_root/changed"
mv "$inline_root/changed" "$ref_example"
inline_out=$(check_inline_python "$inline_root" 2>&1); inline_status=$?
assert_eq 1 "$inline_status" "inline Python: the same check rejects unsafe programs"
assert_contains "$inline_out" "$skill_example:2: python3 - -I -B" "inline Python: flags after stdin are arguments"
assert_contains "$inline_out" "$ref_example:2: python3 -c" "inline Python: missing flags in a reference are reported"
rm -rf -- "$inline_root"

# ── 3. bash -n on test scripts and batch template ───────────────
for sh in "$SCRIPT_DIR"/*.sh "$SCRIPT_DIR/lib"/*.sh \
          "$REPO_ROOT/plugins/$PLUGIN_NAME/skills/codex-batch/references/script-template.sh"; do
  [ -e "$sh" ] || continue
  if bash -n "$sh" 2>/dev/null; then
    pass "bash -n ok: ${sh#$REPO_ROOT/}"
  else
    fail "bash -n failed: ${sh#$REPO_ROOT/}"
  fi
done

# ── 4. Batch template pinned by sha256 ──────────────────────────
template="$REPO_ROOT/plugins/$PLUGIN_NAME/skills/codex-batch/references/script-template.sh"
assert_sha256 "$template" "$BATCH_TEMPLATE_SHA256" "batch template sha256 matches reference"

# ── No check pipes into a quiet grep (#31) ───────────────────────
# Under pipefail, `grep -q` ends at its first match and the writer gets SIGPIPE, so a match can read as "no match".
# tests/lib/pipe_grep.py finds such pipes; the spec's table says which forms it knows (#43: the forms it does not).
# A script that it cannot read to its end fails this section too: what was not looked at is not clean.
pipe_grep() { python3 -I -B "$SCRIPT_DIR/lib/pipe_grep.py" "$1" 2>&1; }
pipe_out=$(pipe_grep "$REPO_ROOT"); pipe_rc=$?
case "$pipe_rc" in
  0) pass "no check in tests/ pipes into a quiet grep" ;;
  1) fail "a check in tests/ pipes into a quiet grep; write grep -q PATTERN <<<\"\$text\" instead:
$pipe_out" ;;
  *) fail "the scan for pipes into a quiet grep did not finish (exit $pipe_rc):
$pipe_out" ;;
esac

pipe_root=$(mktemp -d "${TMPDIR:-/tmp}/codex-pro-pipe-grep.XXXXXX") || { echo "FATAL: no temporary directory for the scan of quiet greps" >&2; exit 1; }
trap 'rm -rf -- "$pipe_root"' EXIT
# The rows are read from the spec itself: from the change that holds them while it is open, then from the main spec.
# spectra-scenario: tests / A pipe into a quiet grep fails the static layer / forms the scan knows
pipe_spec=""
for f in "$REPO_ROOT"/openspec/changes/*/specs/tests/spec.md "$REPO_ROOT/openspec/specs/tests/spec.md"; do
  if grep -qF '##### Example: forms the scan knows' "$f" 2>/dev/null; then pipe_spec="$f"; break; fi
done
mkdir -p "$pipe_root/rows/tests"
# pipe_rows <spec file> <directory>: write one script per row, print what the scan has to print for the caught ones.
pipe_rows() {
  python3 -I - "$1" "$2" <<'PIPE_ROWS'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
table = text.split("##### Example: forms the scan knows\n", 1)[1].lstrip("\n").split("\n\n", 1)[0].splitlines()
rows = [re.fullmatch(r"\| `(.+)` \| (caught|not caught) \|", line) for line in table[2:]]
if table[0] != "| Line of a test script | Result |" or None in rows \
        or {row.group(2) for row in rows} != {"caught", "not caught"}:
    sys.exit("the table of the spec cannot be read")
for number, row in enumerate(rows, 1):
    code = row.group(1).replace("\\|", "|")
    with open("%s/row-%02d.sh" % (sys.argv[2], number), "w", encoding="utf-8") as script:
        script.write(code + "\n")
    if row.group(2) == "caught":
        print("tests/row-%02d.sh:1: %s" % (number, code))
PIPE_ROWS
}
pipe_want=$(pipe_rows "$pipe_spec" "$pipe_root/rows/tests"); pipe_rc=$?
assert_eq 0 "$pipe_rc" "quiet grep scan: the table of the spec is readable"
pipe_out=$(pipe_grep "$pipe_root/rows"); pipe_rc=$?
if [ "$pipe_rc" -eq 1 ] && [ "$pipe_out" = "$pipe_want" ]; then
  pass "quiet grep scan: every row marked caught is reported, and no row marked not caught"
else
  fail "quiet grep scan: every row marked caught is reported, and no row marked not caught (exit $pipe_rc; < expected, > reported):
$(diff <(printf '%s\n' "$pipe_want") <(printf '%s\n' "$pipe_out"))"
fi

# spectra-scenario: tests / A pipe into a quiet grep fails the static layer / two pipes on one line
mkdir -p "$pipe_root/two/tests/lib"
printf '%s\n' ':' 'echo a | grep -q b && echo c | grep -q d' >"$pipe_root/two/tests/lib/two.sh"
pipe_out=$(pipe_grep "$pipe_root/two"); pipe_rc=$?
pipe_want='tests/lib/two.sh:2: echo a | grep -q b && echo c | grep -q d'
assert_eq "1:$pipe_want
$pipe_want" "$pipe_rc:$pipe_out" "quiet grep scan: two pipes on one line are two reports"

# spectra-scenario: tests / A pipe into a quiet grep fails the static layer / a pipe over two lines
mkdir -p "$pipe_root/split/tests"
printf '%s\n' ':' 'echo a | \' '  grep -q b' 'echo c |' '  grep -q d' >"$pipe_root/split/tests/split.sh"
pipe_out=$(pipe_grep "$pipe_root/split"); pipe_rc=$?
assert_eq '1:tests/split.sh:2: echo a | \
tests/split.sh:4: echo c |' "$pipe_rc:$pipe_out" "quiet grep scan: a pipe over two lines is reported where it starts"

# spectra-scenario: tests / A pipe into a quiet grep fails the static layer / text that is not code
mkdir -p "$pipe_root/text/tests"
cat >"$pipe_root/text/tests/text.sh" <<'PIPE_TEXT'
x='first
a | grep -q b'
y="$(echo "it's" # a "quote"
)
a | grep -q b"
z=$'it\'s | grep -q b' w="${x#'"'} | grep -q b" v="`echo "it's | grep -q b"`"
cat <<'END' >/dev/null
it's | grep -q b
END
echo a | grep -q b
PIPE_TEXT
pipe_out=$(pipe_grep "$pipe_root/text"); pipe_rc=$?
assert_eq "1:tests/text.sh:10: echo a | grep -q b" "$pipe_rc:$pipe_out" \
  "quiet grep scan: quoted text and a here-document are not code, and the code after them still is"

# spectra-scenario: tests / A script that was not looked at fails the static layer / scripts the scan refuses
pipe_refused() {   # pipe_refused <entry under tests/> <what the scan names>
  pipe_out=$(pipe_grep "$pipe_root/refused"); pipe_rc=$?
  assert_eq 2 "$pipe_rc" "quiet grep scan: exit 2 for tests/$1 ($2)"
  assert_contains "$pipe_out" "tests/$1: $2" "quiet grep scan: and tests/$1 is named"
  rm -f -- "$pipe_root/refused/tests/$1"
}
mkdir -p "$pipe_root/refused/tests"
ln -s "$pipe_root/two/tests/lib/two.sh" "$pipe_root/refused/tests/link.sh"
pipe_refused link.sh "not a regular file"
ln -s "$pipe_root/two/tests/lib" "$pipe_root/refused/tests/link"
pipe_refused link "not a regular file"
printf 'echo \377\n' >"$pipe_root/refused/tests/bytes.sh"
pipe_refused bytes.sh "UnicodeDecodeError"
printf 'echo "open\n' >"$pipe_root/refused/tests/open.sh"
pipe_refused open.sh "ends inside a quote"
printf 'cat <<EOF\nno end\n' >"$pipe_root/refused/tests/here.sh"
pipe_refused here.sh "ends inside a here-document"

# What the rule is for: a text that is larger than a pipe holds. The old form's failures are printed and not asserted,
# because they depend on the system's pipe and shell.
# spectra-scenario: tests / The size of a text does not change a check / 256 KB behind the match
if [[ -o pipefail ]]; then pass "pipefail is on in this script"; else fail "pipefail is on in this script"; fi
pipe_text="match line
$(python3 -I -c 'print("x" * 262144)')"
pipe_right=0 pipe_old=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  if grep -q match <<<"$pipe_text"; then pipe_right=$((pipe_right + 1)); fi
  if ! grep -q match <<<"$pipe_text"; then :; else pipe_right=$((pipe_right + 1)); fi
  if echo "$pipe_text" | grep -q match; then :; else pipe_old=$((pipe_old + 1)); fi # pipe-grep: allowed (shows the old form)
done 2>/dev/null
assert_eq 262155 "${#pipe_text}" "the text of this test has 256 KB behind the match"
assert_eq 40 "$pipe_right" "256 KB behind the match: every here-string check gives the right answer"
printf '  - the same check as a pipe missed the match in %s of 20 runs on this system (not asserted)\n' "$pipe_old"

# What tests/e2e.sh does with the result file needs no Codex: a stand-in for `claude` writes the file, or none (#31).
# The stand-ins are functions, because a program in a temporary directory is passed over for the real one when that
# directory allows no programs or its name holds a colon. "$BASH": another version of bash may not take the functions.
# spectra-scenario: e2e-tests / Result file path verified at fixture-local path
# spectra-scenario: e2e-tests / Missing required heading fails the run
e2e_with() (   # e2e_with <body that the stand-in writes> [unreadable] : the exit code, then what was printed
  claude() {   # the file of another skill is always there and must not be taken for the result
    mkdir -p .codex-pro && echo other >.codex-pro/rescue-20260101T000000Z.md
    [ -z "$E2E_BODY" ] || printf "$E2E_BODY" >.codex-pro/review-20260101T000000Z.md
  }
  timeout() { shift; "$@"; }   # macOS has none
  cat() { case "$*" in *"/.codex-pro/"*) [ -z "$E2E_UNREADABLE" ] || return 1 ;; esac; command cat "$@"; }
  export -f claude timeout cat
  export E2E_BODY="$1" E2E_UNREADABLE="${2:-}"
  # A startup file could name another claude. In a git hook the variables of git name the repository of the caller.
  unset BASH_ENV $(git rev-parse --local-env-vars)
  [ "$("$BASH" -c 'type -t claude')" = function ] || { printf 'the stand-in for claude is not used'; exit; }
  rc=0; out=$("$BASH" "$REPO_ROOT/tests/e2e.sh" --skill review --scenario mixed 2>&1) || rc=$?
  printf '%s %s' "$rc" "$out"
)
# spectra-scenario: e2e-tests / tests/run.sh does not invoke e2e.sh
assert_eq "" "$(sed '/^[[:space:]]*#/d; s/Manual e2e checklist//' "$REPO_ROOT/tests/run.sh" | grep -E '(^|[^[:alnum:]_-])e2e([^[:alnum:]_-]|$)')" \
  "e2e: tests/run.sh does not start it"
assert_eq "yes" "$(sed -n '2,/^[^#]/p' "$REPO_ROOT/tests/run.sh" | tr '[:upper:]\n' '[:lower:] ' | grep -c 'layer 3.*opt-in' | sed 's/^1$/yes/')" \
  "e2e: the header of tests/run.sh says that Layer 3 is opt-in"
e2e_both='## Summary\nfine\n## Findings\nnone\n'
assert_eq "0 " "$(e2e_with "$e2e_both" | head -c 2)" "e2e: a result file with both headings passes"
e2e_out=$(e2e_with '')
assert_eq "5 " "${e2e_out:0:2}" "e2e: no result file ends with exit code 5"
assert_contains "$e2e_out" "FAIL: result file not found" "e2e: and it is said that there is none"
e2e_out=$(e2e_with "$e2e_both" unreadable)
assert_eq "5 " "${e2e_out:0:2}" "e2e: a result file that cannot be read ends with exit code 5"
assert_contains "$e2e_out" "cannot be read" "e2e: and it is said that it cannot be read"
e2e_out=$(e2e_with '## Summary\nfine\n')
assert_eq "6 " "${e2e_out:0:2}" "e2e: a missing heading fails the run"
assert_contains "$e2e_out" "review/mixed: '## Findings' heading" "e2e: and it is named with the skill and the scenario"
assert_contains "$(e2e_with '## Findings\nnone\n')" "review/mixed: '## Summary' heading" "e2e: so is the other one"
e2e_out=$(e2e_with '\n')
assert_eq "6 " "${e2e_out:0:2}" "e2e: a result file without text fails the run"

# ── CI workflow (#60) ────────────────────────────────────────────
# The workflow itself runs on GitHub. Here it is compared with the text that has the required properties, comments and
# blank lines aside: a filter, a condition or a permission can be written in too many ways to look for each of them.
# To change the workflow, change this text too, with the requirement at hand (openspec/specs/tests, "Continuous
# integration runs the automated layers").
ci_workflow="$REPO_ROOT/.github/workflows/tests.yml"
ci_root=$(mktemp -d "${TMPDIR:-/tmp}/codex-pro-ci.XXXXXX") || { echo "FATAL: no temporary directory for the workflow check" >&2; exit 1; }
cat >"$ci_root/expected.yml" <<'YML'
name: tests
on:
  push:
    branches: [main]
  pull_request:
  workflow_dispatch:
permissions:
  contents: read
concurrency:
  group: tests-${{ github.event.pull_request.number || github.run_id }}
  cancel-in-progress: true
jobs:
  suite:
    runs-on: ubuntu-latest
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v6
        with:
          persist-credentials: false
      - name: Show the tools the suite uses
        run: bash --version | head -1; python3 --version; git --version
      - name: Layers 1 and 2
        run: bash tests/run.sh
  macos:
    runs-on: macos-latest
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v6
        with:
          persist-credentials: false
      - name: Show the tools of the system
        run: /bin/bash --version | head -1; /usr/bin/python3 --version; python3 --version; /usr/bin/swift --version
      - name: The layers for the bash and the Python of the system
        run: PATH=/usr/bin:/bin:/usr/sbin:/sbin bash tests/run.sh static codex-plugin setup codex-runtime batch review rescue adversarial-review status result config verified
      - name: visual-xval with the Python of the runner (it needs 3.10)
        if: ${{ !cancelled() }}
        run: bash tests/run.sh visual-xval
      - name: Runtime smoke test (offline)
        if: ${{ !cancelled() }}
        run: bash tests/codex-runtime.sh --smoke
YML
# ci_check <file> : prints the lines that differ, "-" for a lost one and "+" for an added one
ci_check() {
  [ -r "$1" ] || { echo "the workflow file is missing"; return 1; }
  diff -u "$ci_root/expected.yml" <(sed -E '/^[[:space:]]*(#|$)/d' "$1") | sed -n '3,$p' | grep '^[-+]'
  return "${PIPESTATUS[0]}"
}
ci_out=$(ci_check "$ci_workflow" 2>&1); ci_rc=$?
assert_eq "0:" "$ci_rc:$ci_out" "CI workflow: it is the text with every required property"
# A "#" line inside a command of several lines ("run: |", "run: >-") belongs to the command: it can switch the command
# off, and ci_check would take it for a comment. So every command stands on one line.
assert_eq "" "$(grep -nE '[|>][-+0-9]*$' "$ci_root/expected.yml")" "CI workflow: no command spans several lines"
# spectra-scenario: tests / A weakened workflow fails the static layer / properties of the workflow
# ci_broken <what the check must name> <sed program> : the check fails on the changed copy and names it
ci_broken() {
  sed -E "$2" "$ci_workflow" > "$ci_root/tests.yml"
  if cmp -s "$ci_workflow" "$ci_root/tests.yml"; then fail "CI workflow: the change for '$1' changed nothing"; return; fi
  ci_out=$(ci_check "$ci_root/tests.yml" 2>&1); ci_rc=$?
  assert_eq 1 "$ci_rc" "CI workflow: a copy that breaks '$1' is refused"
  assert_contains "$ci_out" "$1" "CI workflow: and the check names '$1'"
}
ci_broken "macos-latest" 's/^    runs-on: macos-latest$/    runs-on: ubuntu-latest/'
ci_broken "ubuntu-latest" 's/^    runs-on: ubuntu-latest$/    runs-on: self-hosted/'
ci_broken "pull_request" 's/^  pull_request:/  pull_request_target:/'
ci_broken "contents: read" 's/^  contents: read/  contents: write/'
ci_broken "secrets" 's/^( +)run: bash tests\/run\.sh$/\1run: TOKEN=${{ secrets.TOKEN }} bash tests\/run.sh/'
ci_broken "tests/e2e.sh" 's/^( +)run: bash --version.*/\1run: bash tests\/e2e.sh/'
ci_broken "tests/run.sh" '/run: bash tests\/run\.sh$/d'
ci_broken "verified" 's/ config verified$/ config/'
ci_broken "tests/run.sh visual-xval" '/tests\/run\.sh visual-xval$/d'
ci_broken "PATH=/usr/bin" 's/PATH=[^ ]+ //'
ci_broken "--smoke" '/--smoke$/d'
ci_broken "if: github.event_name == 'push'" "s/^( +)run: bash tests\\/run\\.sh\$/\\1if: github.event_name == 'push'/"
ci_broken "continue-on-error" 's/^    timeout-minutes: 30$/    continue-on-error: true/'
ci_broken "paths" 's/^    branches: \[main\]$/    paths: ["plugins\/**"]/'
ci_out=$(ci_check "$ci_root/none.yml" 2>&1); ci_rc=$?
assert_eq 1 "$ci_rc" "CI workflow: a missing file is refused"
assert_contains "$ci_out" "missing" "CI workflow: and the check says that it is missing"
rm -rf -- "$ci_root"

# ── Model names outside the role registry (#22) ─────────────────
# roles.yaml is the one place that names a model. Every other name in a tracked file must be
# on the allow-list (tests/model-literals.allow.json): either a copy of the default role's
# model, or a frozen name tied to its line. tests/lib/model_literals.py states the rules.
# This file holds no model name itself: the cases below put theirs together at run time.
model_names_problems() {
  # model_names_problems <root> -- prints "status <n>" and then one problem per line.
  # The file list is git's when <root> is the root of a work tree, and every file otherwise.
  local root="$1" listing status
  listing="$(mktemp "${TMPDIR:-/tmp}/codex-pro-static-names.XXXXXX")" || return 1
  if [ "$(git -C "$root" rev-parse --show-prefix 2>/dev/null; printf x)" = "$(printf '\nx')" ] \
      && git -C "$root" ls-files -z >"$listing" 2>/dev/null; then
    :
  else
    ( cd "$root" && find . -type f -print0 ) | python3 -c '
import sys
data = sys.stdin.buffer.read().split(b"\0")
sys.stdout.buffer.write(b"\0".join(p[2:] for p in data if p.startswith(b"./")) + b"\0")
' >"$listing"
  fi
  python3 "$SCRIPT_DIR/lib/model_literals.py" --root "$root" <"$listing"
  status=$?
  rm -f "$listing"
  printf 'status %s\n' "$status"
}

model_names_out="$(model_names_problems "$REPO_ROOT")"
if [ "$model_names_out" = "status 0" ]; then
  pass "model names: every name outside roles.yaml is a current mirror or a frozen entry"
else
  fail "model names (allow-list: tests/model-literals.allow.json): $(printf '%s' "$model_names_out" | tr '\n' ';')"
fi

# The check itself, on a made-up tree: a registry whose default is <family>-7.1-test, one
# listed file and one frozen entry.
MODEL_NAMES_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/codex-pro-static-names.XXXXXX")"
model_family="gpt"
model_default="$model_family-7.1-test"
model_old="$model_family-7.0"
model_names_fixture() {
  # model_names_fixture <name> -- a fresh tree under $MODEL_NAMES_ROOT/<name>; prints its path
  local root="$MODEL_NAMES_ROOT/$1"
  mkdir -p "$root/plugins/codex-pro/references" "$root/tests" "$root/docs"
  printf 'default:\n  model: %s\n  effort: xhigh\n' "$model_default" \
    >"$root/plugins/codex-pro/references/roles.yaml"
  printf '{"mirror":[{"path":"docs/listed.md","reason":"case"}],"frozen":[{"path":"docs/listed.md","literal":"%s","anchor":"needed CLI","reason":"case"}]}\n' \
    "$model_old" >"$root/tests/model-literals.allow.json"
  printf 'The default is %s.\n| 400 | %s needed CLI 1.2 |\n' "$model_default" "$model_old" \
    >"$root/docs/listed.md"
  printf 'no model here\n' >"$root/docs/other.md"
  printf '%s' "$root"
}
model_names_case() {
  # model_names_case <root> <expected output> <message>
  local out
  out="$(model_names_problems "$1")"
  if [ "$out" = "$2" ]; then
    pass "$3"
  else
    fail "$3 (got: $(printf '%s' "$out" | tr '\n' ';'))"
  fi
}

mn_root="$(model_names_fixture clean)"
model_names_case "$mn_root" "status 0" \
  "model names: a current mirror and a frozen name with its anchor pass"

mn_root="$(model_names_fixture unlisted)"
printf 'first line\nrun it on %s xhigh\n' "$(printf '%s' "$model_old" | tr '[:lower:]' '[:upper:]')" \
  >"$mn_root/docs/other.md"
model_names_case "$mn_root" \
  "docs/other.md:2: $model_old is in a file the allow-list does not list
status 1" \
  "model names: an upper-case name in an unlisted file is reported with file and line"

mn_root="$(model_names_fixture stale-mirror)"
printf 'The default is %s.\n| 400 | %s needed CLI 1.2 |\n' "$model_family-6.9" "$model_old" \
  >"$mn_root/docs/listed.md"
model_names_case "$mn_root" \
  "docs/listed.md:1: $model_family-6.9 differs from roles.default.model ($model_default) and no frozen entry matches the line
status 1" \
  "model names: a name in a listed file that is not the default is reported"

mn_root="$(model_names_fixture no-anchor)"
printf 'The default is %s.\n| 400 | %s needed CLI 1.2 |\ntry -m %s\n' \
  "$model_default" "$model_old" "$model_old" >"$mn_root/docs/listed.md"
model_names_case "$mn_root" \
  "docs/listed.md:3: $model_old differs from roles.default.model ($model_default) and no frozen entry matches the line
status 1" \
  "model names: a frozen name on a line without its anchor is held to the default"

mn_root="$(model_names_fixture history)"
mkdir -p "$mn_root/changelog" "$mn_root/openspec/specs" "$mn_root/skills"
printf 'moved from %s\n' "$model_old" >"$mn_root/CHANGELOG.md"
printf 'moved from %s\n' "$model_old" >"$mn_root/changelog/0.1.md"
printf 'moved from %s\n' "$model_old" >"$mn_root/openspec/specs/spec.md"
printf 'generated copy naming %s\n' "$model_old" >"$mn_root/skills/copy.md"
printf 'skills/copy.md\n' >"$mn_root/.codex-bundle-files"
model_names_case "$mn_root" "status 0" \
  "model names: history files and the generated files of the inventory are not scanned"

mn_root="$(model_names_fixture no-registry)"
rm -f "$mn_root/plugins/codex-pro/references/roles.yaml"
model_names_case "$mn_root" \
  "the role registry could not be read: FileNotFoundError
status 2" \
  "model names: a missing registry is an error, not a pass"

mn_root="$(model_names_fixture bad-allow)"
printf '{"mirror":[{"path":"docs/listed.md"}]}\n' >"$mn_root/tests/model-literals.allow.json"
model_names_case "$mn_root" \
  'a mirror entry needs a path and a reason: {"path": "docs/listed.md"}
status 2' \
  "model names: an allow-list entry without a reason is an error"

rm -rf "$MODEL_NAMES_ROOT"

# ── 5. Namespace consistency ────────────────────────────────────
# Check no obsolete namespace appears in user-facing artifacts
count_matches() {
  # count_matches <pattern> <file> -- prints N (or 0 on no-match / error)
  local out
  out=$(grep -c "$1" "$2" 2>/dev/null || true)
  [ -z "$out" ] && out=0
  printf '%s\n' "$out"
}

for f in "$REPO_ROOT/CLAUDE.md" "$REPO_ROOT/README.md" \
         "$REPO_ROOT/openspec/specs/setup/spec.md" \
         "$REPO_ROOT/openspec/specs/batch/spec.md"; do
  [ -r "$f" ] || continue
  rel="${f#$REPO_ROOT/}"
  count=$(count_matches "$OBSOLETE_NAMESPACE" "$f")
  assert_eq "0" "$count" "no obsolete namespace '$OBSOLETE_NAMESPACE' in $rel"
done

# manifests must not carry the obsolete plugin name
for f in "$REPO_ROOT/.claude-plugin/marketplace.json" \
         "$REPO_ROOT/plugins/$PLUGIN_NAME/.claude-plugin/plugin.json"; do
  count=$(count_matches "$OBSOLETE_PLUGIN_NAME" "$f")
  assert_eq "0" "$count" "no obsolete plugin name in ${f#$REPO_ROOT/}"
done

# Canonical namespace must appear in user-facing docs
for f in "$REPO_ROOT/CLAUDE.md" "$REPO_ROOT/README.md"; do
  if grep -q "$NAMESPACE_PREFIX" "$f"; then
    pass "canonical namespace '$NAMESPACE_PREFIX' present in ${f#$REPO_ROOT/}"
  else
    fail "canonical namespace '$NAMESPACE_PREFIX' missing in ${f#$REPO_ROOT/}"
  fi
done

# Per-skill namespace presence: every skill under plugins/codex-pro/skills/
# must have its `/codex-pro:codex-<skill>` namespace mentioned in CLAUDE.md and
# README.md, plus its main spec OR the in-progress change's delta spec.
for skill_dir in "$REPO_ROOT/plugins/$PLUGIN_NAME/skills/"*/; do
  skill_name=$(basename "$skill_dir")
  ns="/$PLUGIN_NAME:$skill_name"
  # Option A (rename-skills-codex-prefix): skill dirs carry the codex- prefix,
  # but the openspec/specs/<cap>/ dirs keep their bare capability names. Strip
  # the prefix to locate the matching spec (codex-review skill → specs/review/).
  spec_name="${skill_name#codex-}"
  for f in "$REPO_ROOT/CLAUDE.md" "$REPO_ROOT/README.md"; do
    rel="${f#$REPO_ROOT/}"
    count=$(count_matches "$ns" "$f")
    if [ "$count" -ge 1 ]; then
      pass "namespace '$ns' present in $rel (count=$count)"
    else
      fail "namespace '$ns' missing in $rel"
    fi
  done
  # Spec: prefer main spec, fall back to any in-progress change delta spec
  spec_main="$REPO_ROOT/openspec/specs/$spec_name/spec.md"
  if [ -r "$spec_main" ]; then
    count=$(count_matches "$ns" "$spec_main")
    if [ "$count" -ge 1 ]; then
      pass "namespace '$ns' present in main spec openspec/specs/$spec_name/spec.md (count=$count)"
    else
      fail "namespace '$ns' missing in main spec openspec/specs/$spec_name/spec.md"
    fi
  else
    # Look for delta spec under any active change directory
    delta_spec=$(find "$REPO_ROOT/openspec/changes" -maxdepth 4 -type f \
                  -path "*/specs/$spec_name/spec.md" -not -path "*/archive/*" 2>/dev/null | head -1)
    if [ -n "$delta_spec" ] && [ -r "$delta_spec" ]; then
      count=$(count_matches "$ns" "$delta_spec")
      rel="${delta_spec#$REPO_ROOT/}"
      if [ "$count" -ge 1 ]; then
        pass "namespace '$ns' present in delta spec $rel (count=$count, main spec not yet synced)"
      else
        fail "namespace '$ns' missing in delta spec $rel"
      fi
    else
      fail "namespace '$ns' has no spec file (neither main nor delta found)"
    fi
  fi
done

# ── IDD run paths (#33, #39): ignored by the tracked .gitignore, not only per clone ──
# A throwaway repository that holds only this .gitignore stands for a fresh clone: it has no
# .git/info/exclude entry, and `check-ignore -v` names the file whose rule matched.
gitignore_probe=$(mktemp -d)
if git init -q "$gitignore_probe" >/dev/null 2>&1 \
    && cp "$REPO_ROOT/.gitignore" "$gitignore_probe/.gitignore"; then
  for idd_path in \
      .claude/.idd/local.json \
      .claude/.idd/state/run.json \
      .claude/.idd/tree-lock \
      .claude/worktrees/run/file; do
    gitignore_rule=$(git -C "$gitignore_probe" check-ignore -v -- "$idd_path" 2>/dev/null || true)
    case "$gitignore_rule" in
      .gitignore:*) pass ".gitignore ignores $idd_path" ;;
      *) fail ".gitignore ignores $idd_path (no rule in the tracked .gitignore matched)" ;;
    esac
  done
else
  fail "could not build the throwaway repository for the .gitignore check"
fi
rm -rf -- "$gitignore_probe"

# ── Role registry (#20): the one place that names a model per kind of request ──
# role_registry_check <references-dir> — prints one line per check: "ok", or what is wrong.
# When the registry cannot be read at all it prints nothing.
role_registry_check() {
  python3 - "$1" <<'ROLES'
import json, os, re, sys
root = sys.argv[1]
path = os.path.join(root, "roles.yaml")
if not os.path.exists(path):
    print("roles.yaml is missing"); sys.exit(0)
roles, current = {}, None
for line in open(path, encoding="utf-8"):
    if not line.strip() or line.lstrip().startswith("#"):
        continue
    top = re.fullmatch(r"([a-z][a-z-]*):\s*", line.rstrip("\n"))
    field = re.fullmatch(r"  ([a-z_]+): (\S+)\s*", line.rstrip("\n"))
    if top:
        # A role name appears once, and a field appears once in a role (contract section 5, #34).
        # A repeat is almost always an editing mistake, and readers disagree on which copy wins.
        if top.group(1) in roles:
            print("role %s appears twice" % top.group(1)); sys.exit(0)
        role_name = top.group(1)
        current = roles.setdefault(role_name, {})
    elif field and current is not None:
        if field.group(1) in current:
            print("%s.%s appears twice" % (role_name, field.group(1))); sys.exit(0)
        current[field.group(1)] = field.group(2)
    else:
        print("cannot read line: %r" % line); sys.exit(0)
d = json.load(open(os.path.join(root, "defaults.json"), encoding="utf-8"))
problems = []
for key in ("model", "effort", "max_time"):
    if str(d.get(key)) != roles.get("default", {}).get(key):
        problems.append("default.%s differs from defaults.json" % key)
for key in ("model", "effort", "service_tier"):
    if not roles.get("proof-hard", {}).get(key):
        problems.append("proof-hard has no %s" % key)
print("; ".join(problems) or "ok")
# Second line (#32): proof-hard-ultrafast is proof-hard on the Ultrafast tier — the same model
# and effort, a different service_tier. When proof-hard moves to another model, this fails
# until this role moves with it.
ultra, base = roles.get("proof-hard-ultrafast", {}), roles.get("proof-hard", {})
ultra_problems = []
for key in ("model", "effort", "service_tier"):
    if not ultra.get(key):
        ultra_problems.append("proof-hard-ultrafast has no %s" % key)
if ultra.get("service_tier") not in (None, "ultrafast"):
    ultra_problems.append("proof-hard-ultrafast.service_tier is %s, not ultrafast" % ultra["service_tier"])
for key in ("model", "effort"):
    if ultra.get(key) and ultra[key] != base.get(key):
        ultra_problems.append("proof-hard-ultrafast.%s differs from proof-hard" % key)
print("; ".join(ultra_problems) or "ok")
ROLES
}
# The message of each check when it does not pass. An empty line means the Python block stopped
# before printing it: the registry could not be read, or an earlier line already reported why.
role_base_message() {
  printf 'roles.yaml: %s' "${1:-the registry could not be read}"
}
# role_ultra_message <second line> <first line> — when the second line is empty, the first line
# tells why: empty too when the registry could not be read, otherwise the first check found a
# problem (such as a repeated role or field) and stopped before the second check.
role_ultra_message() {
  if [ -n "$1" ]; then
    printf 'roles.yaml: %s' "$1"
  elif [ -n "$2" ]; then
    printf 'roles.yaml: %s' "proof-hard-ultrafast was not checked (the first check stopped early)"
  else
    printf 'roles.yaml: %s' "proof-hard-ultrafast was not checked (the registry could not be read)"
  fi
}
role_check=$(role_registry_check "$REPO_ROOT/plugins/codex-pro/references")
role_check_base=$(printf '%s\n' "$role_check" | sed -n '1p')
role_check_ultra=$(printf '%s\n' "$role_check" | sed -n '2p')
if [ "$role_check_base" = "ok" ]; then
  pass "roles.yaml: default equals defaults.json, proof-hard names model, effort and service_tier"
else
  fail "$(role_base_message "$role_check_base")"
fi
if [ "$role_check_ultra" = "ok" ]; then
  pass "roles.yaml: proof-hard-ultrafast is proof-hard on the ultrafast tier (same model and effort)"
else
  fail "$(role_ultra_message "$role_check_ultra" "$role_check_base")"
fi

# Rejections of the role check (#34). Each mutation is applied to a copy of the registry, the
# first check is seen failing with its message, and the copy is discarded.
role_fixture_root=$(mktemp -d)
# role_mutation_message <name> [second] — copy the registry to a fresh directory, run the
# function `mutate_registry` on the copy, and print the message the first check would fail with
# ("passed" when it would pass). With `second`, print the second check's message instead.
role_mutation_message() {
  local dir="$role_fixture_root/$1" check first second
  mkdir -p "$dir"
  cp "$REPO_ROOT/plugins/codex-pro/references/roles.yaml" \
    "$REPO_ROOT/plugins/codex-pro/references/defaults.json" "$dir/" || return 1
  mutate_registry "$dir" || return 1
  check=$(role_registry_check "$dir" 2>/dev/null)
  first=$(printf '%s\n' "$check" | sed -n '1p')
  second=$(printf '%s\n' "$check" | sed -n '2p')
  if [ "${2:-}" = "second" ]; then
    if [ "$second" = "ok" ]; then
      printf 'passed'
    else
      role_ultra_message "$second" "$first"
    fi
  elif [ "$first" = "ok" ]; then
    printf 'passed'
  else
    role_base_message "$first"
  fi
}

mutate_registry() { :; }
assert_eq "passed" "$(role_mutation_message unchanged)" \
  "roles.yaml: an unchanged copy of the registry passes the first check"

mutate_registry() {
  printf '\nproof-hard:\n  model: other-model\n  effort: low\n  service_tier: fast\n' >> "$1/roles.yaml"
}
assert_eq "roles.yaml: role proof-hard appears twice" "$(role_mutation_message repeated-role)" \
  "roles.yaml: a role name written a second time is rejected by name"
assert_eq "roles.yaml: proof-hard-ultrafast was not checked (the first check stopped early)" \
  "$(role_mutation_message repeated-role-second second)" \
  "roles.yaml: after a repeated role the second check says the first check stopped early"

mutate_registry() {
  python3 - "$1/roles.yaml" <<'MUTATE'
import sys
path = sys.argv[1]
lines = open(path, encoding="utf-8").read().split("\n")
at = lines.index("proof-hard:") + 1
lines.insert(at + 1, "  model: other-model")
open(path, "w", encoding="utf-8").write("\n".join(lines))
MUTATE
}
assert_eq "roles.yaml: proof-hard.model appears twice" "$(role_mutation_message repeated-field)" \
  "roles.yaml: a field written a second time in one role is rejected by name"

mutate_registry() { rm -f -- "$1/roles.yaml" && mkdir "$1/roles.yaml"; }
assert_eq "roles.yaml: the registry could not be read" "$(role_mutation_message not-a-file)" \
  "roles.yaml: a registry that cannot be opened is reported as unreadable"
assert_eq "roles.yaml: proof-hard-ultrafast was not checked (the registry could not be read)" \
  "$(role_mutation_message not-a-file-second second)" \
  "roles.yaml: after an unreadable registry the second check says the registry could not be read"

mutate_registry() { rm -f -- "$1/defaults.json"; }
assert_eq "roles.yaml: the registry could not be read" "$(role_mutation_message no-defaults)" \
  "roles.yaml: a missing defaults.json is reported as unreadable"

mutate_registry() { chmod 000 "$1/roles.yaml"; }
if [ "$(id -u)" -eq 0 ]; then
  skip "roles.yaml: a registry without read permission is reported as unreadable" \
    "the superuser can read a file of mode 000"
else
  assert_eq "roles.yaml: the registry could not be read" "$(role_mutation_message no-permission)" \
    "roles.yaml: a registry without read permission is reported as unreadable"
fi
unset -f mutate_registry
chmod -R u+rwX "$role_fixture_root" 2>/dev/null
rm -rf -- "$role_fixture_root"

# ── Summary ─────────────────────────────────────────────────────
report_summary "static"
exit_code=$?
exit "$exit_code"
