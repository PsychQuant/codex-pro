#!/usr/bin/env bash
# tests/status.sh — Layer 2: checks for the status skill. The structural section
# reads SKILL.md: frontmatter, read-only prose, no Codex call, and the shape of its
# one bash block. The behavioral section runs that block, taken from the shipped
# SKILL.md, in directories below mktemp and compares all it prints.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/assert.sh"

STATUS_SKILL="$REPO_ROOT/plugins/codex-pro/skills/codex-status/SKILL.md"

# ══════════════════════════════════════════════════════════════════
# Structural section
# ══════════════════════════════════════════════════════════════════

assert_file "$STATUS_SKILL" "status SKILL.md exists"

# ── (a) Frontmatter parse ────────────────────────────────────────
fm_check=$(python3 - "$STATUS_SKILL" <<'PY' 2>/dev/null
import re, sys
content = open(sys.argv[1]).read()
m = re.match(r"^---\n(.*?)\n---\n", content, re.DOTALL)
if not m:
    print("no_frontmatter"); sys.exit(0)
fm = m.group(1)
name_ok = "name: codex-status" in fm
bash_ok = "Bash" in fm
read_ok = "Read" in fm
keyword_ok = any(k in fm for k in ("list result files", "review history", "過去結果", "observability", "list .codex-pro"))
kw_line = next((l for l in fm.split("\n") if "Trigger keywords" in l), "")
tokens = [x.strip() for x in kw_line.split(":", 1)[-1].split(",")] if kw_line else []
bare_generic = any(x in ("狀態", "status", "查看") for x in tokens)  # token-level: qualified phrases pass, bare generics bite (issue #4, from #2 verify)
print(f"name={name_ok} bash={bash_ok} read={read_ok} keyword={keyword_ok} bare={bare_generic}")
PY
)
case "$fm_check" in
  *"name=True bash=True read=True keyword=True bare=False"*)
    pass "frontmatter: name=codex-status, allowed-tools 含 Bash + Read, description 含 mental-model keyword" ;;
  *)
    fail "frontmatter check failed: $fm_check" ;;
esac

# ── (b) Read-only invariants ─────────────────────────────────────
for forbidden in 'codex-call' 'codex exec' 'mkdir'; do
  cnt=$(grep -c "$forbidden" "$STATUS_SKILL")
  assert_eq "0" "$cnt" "SKILL.md does NOT contain '$forbidden' (read-only consumer invariant)"
done

# ── (c) Read-only / consumer prose ───────────────────────────────
ro_count=$(grep -cE 'read-only|consumer' "$STATUS_SKILL")
if [ "$ro_count" -ge 2 ]; then
  pass "SKILL.md documents read-only consumer category (count=$ro_count)"
else
  fail "SKILL.md missing read-only consumer prose"
fi

# ── (d) Argument parsing markers ─────────────────────────────────
skill_count=$(grep -c -- '--skill' "$STATUS_SKILL")
if [ "$skill_count" -ge 1 ]; then
  pass "SKILL.md documents --skill <name> filter (count=$skill_count)"
else
  fail "SKILL.md missing --skill filter documentation"
fi

# ── (e) one block does everything ────────────────────────────────
# -I -B: no module from the user's directory, no __pycache__. -X utf8: the same text in any locale.
assert_eq 2 "$(grep -c '^ *```' "$STATUS_SKILL")" "SKILL.md holds one fenced block"
assert_eq '```bash
SKILL_FILTER='\'\''
python3 -I -B -X utf8 - "$SKILL_FILTER" <<'\''PY'\''' "$(grep -A 2 '^```bash$' "$STATUS_SKILL")" \
  "the block starts with the --skill value and then an isolated python3 in UTF-8"

# ── (f) setup comparison + read-only category 定位 ──────────────
if grep -q 'setup' "$STATUS_SKILL"; then
  pass "SKILL.md references setup skill (read-only category sibling)"
else
  fail "SKILL.md missing setup comparison"
fi

# ══════════════════════════════════════════════════════════════════
# Behavioral runtime section
# ══════════════════════════════════════════════════════════════════

# The block of the shipped SKILL.md, without its first line: a copy of the program in this file hid that the shipped
# one printed no row, and code here that joined several blocks hid what went wrong between them (#56).
STATUS_BODY=$(sed -n '/^```bash$/,/^```$/p' "$STATUS_SKILL" | sed -e '1,2d' -e '$d')

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
WROTE=""

# status_case <label> <directory> <--skill value> <exit code> <stdout> [stderr]: run the block in the directory.
# WROTE collects the labels of the runs that made, changed or removed something.
status_case() {
  local before out rc
  before=$(state_of "$2")
  out=$(cd "$2" && bash -c "SKILL_FILTER='$3'
$STATUS_BODY" 2>"$WORK/stderr"); rc=$?
  assert_eq "$4|$5|${6:-}" "$rc|$out|$(cat "$WORK/stderr")" "behavioral: $1"
  [ "$before" = "$(state_of "$2")" ] || WROTE="$WROTE $1;"
}
state_of() { find "$1" -exec ls -ld {} + && find "$1" -type f -exec cksum {} +; }

# ── (g) no table: missing, empty, only a dotfile ─────────────────
MISSING_NOTE='.codex-pro/ not yet created — any producer skill (/codex-pro:codex-review, /codex-pro:codex-rescue, /codex-pro:codex-adversarial-review) creates it on first run.'
EMPTY_NOTE='No result files found in .codex-pro/.
Run /codex-pro:codex-review, /codex-pro:codex-rescue, or /codex-pro:codex-adversarial-review to produce one.'
mkdir -p "$WORK/missing" "$WORK/empty/.codex-pro" "$WORK/dotfile/.codex-pro"
printf 'x\n' >"$WORK/dotfile/.codex-pro/.hidden.md"
# spectra-scenario: status / Missing .codex-pro/ directory is informational
status_case "a missing .codex-pro/ is a note, not an error" "$WORK/missing" "" 0 "$MISSING_NOTE"
# spectra-scenario: status / Empty .codex-pro/ directory is informational
status_case "an empty .codex-pro/ is a note, not an error" "$WORK/empty" "" 0 "$EMPTY_NOTE"
status_case "a .codex-pro/ with only a dotfile is empty" "$WORK/dotfile" "" 0 "$EMPTY_NOTE"

# ── (h) the table ────────────────────────────────────────────────
TABLE='| filename | skill type | target / task | outcome summary | timestamp | error |
| --- | --- | --- | --- | --- | --- |'
FULL="$WORK/full"
mkdir -p "$FULL/.codex-pro"
cat >"$FULL/.codex-pro/review-20260601T120000Z.md" <<'F'
---
target: diff
findings_count: 5
model: gpt-5.6-sol
timestamp: 2026-06-01T12:00:00+08:00
---

# Review
F
cat >"$FULL/.codex-pro/rescue-20260601T123000Z.md" <<'F'
---
task_description: 修復 .codex/auth.json TCC 問題
session_id: null
outcome: completed
---

# Rescue
F
printf -- '---\ntarget: diff\nfocus: ""\ndepth: deep\n---\n' >"$FULL/.codex-pro/adversarial-review-20260601T130000Z.md"
# spectra-scenario: status / Populated .codex-pro/ produces a markdown table / heterogeneous frontmatter rendering
status_case "three producers, three rows in the order of their names" "$FULL" "" 0 "$TABLE
| adversarial-review-20260601T130000Z.md | adversarial-review | diff | 4/4 sections | 2026-06-01 13:00 | — |
| rescue-20260601T123000Z.md | rescue | 修復 .codex/auth.json TCC 問題 | completed | 2026-06-01 12:30 | — |
| review-20260601T120000Z.md | review | diff | 5 findings | 2026-06-01 12:00 | — |"

printf 'no frontmatter\n' | tee "$FULL/.codex-pro/reviewed.md" >"$FULL/.codex-pro/review-20260601T140000Z.md"
printf -- '---\noutcome: rejected\ntarget: src\nerror: check_failed\n---\n' >"$FULL/.codex-pro/verified-20261216T080000Z.md"
printf -- '---\ntarget: 12 images (sequence)\nagreement_rate: 0.917\n---\n' >"$FULL/.codex-pro/visual-xval-20261007T120000Z.md"
ROWS='| adversarial-review-20260601T130000Z.md | adversarial-review | diff | 4/4 sections | 2026-06-01 13:00 | — |
| rescue-20260601T123000Z.md | rescue | 修復 .codex/auth.json TCC 問題 | completed | 2026-06-01 12:30 | — |
| review-20260601T120000Z.md | review | diff | 5 findings | 2026-06-01 12:00 | — |
| review-20260601T140000Z.md | review | — | (unparseable frontmatter) | — | — |
| reviewed.md | — | — | (unparseable frontmatter) | — | — |
| verified-20261216T080000Z.md | verified | src | rejected | 2026-12-16 08:00 | check\_failed |
| visual-xval-20261007T120000Z.md | visual-xval | 12 images (sequence) | 91.7% agreement | 2026-10-07 12:00 | — |'
status_case "all five producers, a file without frontmatter and a file of no producer" "$FULL" "" 0 "$TABLE
$ROWS"
for skill in review rescue adversarial-review visual-xval verified; do
  status_case "--skill $skill lists its files and no other" "$FULL" "$skill" 0 "$TABLE
$(grep "^| $skill-" <<<"$ROWS")"
done
status_case "an unknown --skill value is an error with the accepted names" "$FULL" bogus 2 "" \
  "Error: --skill must be one of: review, rescue, adversarial-review, visual-xval, verified"

# spectra-scenario: status / Modules of the project are not loaded / four module names
for module in json re os enum; do
  printf 'raise SystemExit("the project file was imported")\n' >"$FULL/$module.py"
done
status_case "files of the project named like modules change nothing" "$FULL" "" 0 "$TABLE
$ROWS"

# ── (i) which files count ────────────────────────────────────────
# .codex-pro is a symbolic link here. The process that opens the FIFO keeps a program that reads it from waiting forever.
ONLY="$WORK/only"
mkdir -p "$ONLY/real/directory.md"
ln -s real "$ONLY/.codex-pro"
printf -- '---\ntarget: diff\nfindings_count: 1\n---\n' | tee "$ONLY/outside.md" >"$ONLY/real/review-20260601T120000Z.md"
ln -s ../outside.md "$ONLY/real/link.md"
printf 'x\n' | tee "$ONLY/real/.hidden.md" >"$ONLY/real/notes.txt"
mkfifo "$ONLY/real/fifo.md"
{ : >"$ONLY/real/fifo.md"; } 2>/dev/null & FIFO_WRITER=$!
# spectra-scenario: status / Only result files have a row / a directory with other entries
status_case "only regular files get a row, also through a linked .codex-pro" "$ONLY" "" 0 "$TABLE
| review-20260601T120000Z.md | review | diff | 1 findings | 2026-06-01 12:00 | — |"
kill "$FIFO_WRITER" 2>/dev/null; wait "$FIFO_WRITER" 2>/dev/null
# spectra-scenario: status / A filter without a match is informational / no file of one producer
status_case "a filter without a match names itself" "$ONLY" verified 0 \
  "No verified result files in .codex-pro/. Run /codex-pro:codex-verified to produce one."

# ── (j) what a file and its name can hold ────────────────────────
# row_case <label> <file name> <frontmatter> <row>: the row of that file; the row of the next file has to follow it
row_case() {
  rm -rf "$WORK/row"
  mkdir -p "$WORK/row/.codex-pro"
  printf -- '---\n%s\n---\n' "$3" >"$WORK/row/.codex-pro/$2"
  printf -- '---\noutcome: accepted\n---\n' >"$WORK/row/.codex-pro/verified-9.md"
  status_case "$1" "$WORK/row" "" 0 "$TABLE
$4
| verified-9.md | verified | — | accepted | — | — |"
}
# spectra-scenario: status / Contents and names cannot change the table / escaped cells
row_case "a pipe in a value" review-1.md 'target: a | 0 findings | b' \
  '| review-1.md | review | a \| 0 findings \| b | — | — | — |'
row_case "a backslash before a pipe" rescue-1.md 'task_description: grep "a\|b"' \
  '| rescue-1.md | rescue | grep "a\\\|b" | — | — | — |'
row_case "control characters in a value, and a space at its end" review-1.md $'target: a\033[2Jb\302\205c ' \
  '| review-1.md | review | a \[2Jb c | — | — | — |'
row_case "a byte that is not UTF-8 and a line separator in a value" review-1.md $'target: a\377b\342\200\250c' \
  '| review-1.md | review | a b c | — | — | — |'
row_case "a paragraph separator, and several such characters in a row, are one space" review-1.md $'target: a\342\200\251\001\002b' \
  '| review-1.md | review | a b | — | — | — |'
row_case "a pipe in a file name" 'review-a|b.md' 'findings_count: 2' \
  '| review-a\|b.md | review | — | 2 findings | — | — |'
row_case "a newline in a file name" $'review-1\n.md' 'findings_count: 2' \
  '| review-1 .md | review | — | 2 findings | — | — |'
if (: >"$WORK/"$'\xff') 2>/dev/null; then
  row_case "a file name that is not UTF-8" $'review-\xff.md' 'findings_count: 2' \
    '| review- .md | review | — | 2 findings | — | — |'
else
  skip "behavioral: a file name that is not UTF-8" "this file system refuses such a name"
fi
row_case "50 characters are counted before the escaping" rescue-1.md \
  'task_description: |123456789|123456789|123456789|123456789|123456789|cut' \
  '| rescue-1.md | rescue | \|123456789\|123456789\|123456789\|123456789\|123456789 | — | — | — |'
row_case "a target is not cut, and nothing below the frontmatter is read as a field or stops the row" review-1.md \
  $'target: a target with more than fifty characters, printed whole\nfindings_count: 3\n---\nerror: timeout \377' \
  '| review-1.md | review | a target with more than fifty characters, printed whole | 3 findings | — | — |'
# spectra-scenario: status / Markdown in values and names is literal
row_case "dunder paths and formatting in a file name" 'review-__name__-**x**.md' 'target: file:src/__init__.py' \
  '| review-\_\_name\_\_-\*\*x\*\*.md | review | file:src/\_\_init\_\_.py | — | — | — |'
row_case "backticks do not turn escaped backslashes into code" 'review-`foo`.md' 'target: `C:\src\file` | ~~old~~' \
  '| review-\`foo\`.md | review | \`C:\\src\\file\` \| \~\~old\~\~ | — | — | — |'
row_case "links, images, tags and entities" review-1.md 'target: [a](file) ![b](https://example.com) <b>hi</b> &gt;' \
  '| review-1.md | review | \[a](file) !\[b](https\://example.com) \<b>hi\</b> \&gt; | — | — | — |'
row_case "bare addresses in a description, whatever their case" rescue-1.md 'task_description: <a@example.com> www.example.com WWW.example.com' \
  '| rescue-1.md | rescue | \<a\@example.com> www\.example.com WWW\.example.com | — | — | — |'
row_case "two dollar signs are no formula" review-1.md 'target: file:app/$post/$id.tsx' \
  '| review-1.md | review | file:app/\$post/\$id.tsx | — | — | — |'
row_case "a field is read only at the start of its line" review-1.md $'old_target: x\nfindings_count: 3' \
  '| review-1.md | review | — | 3 findings | — | — |'
# A file that cannot be read costs its own row and no other: here it is the first of two.
unreadable_case() {   # unreadable_case <label>, with the file as standard input
  rm -rf "$WORK/row"
  mkdir -p "$WORK/row/.codex-pro"
  cat >"$WORK/row/.codex-pro/visual-xval-1.md"
  printf -- '---\nagreement_rate: 0.5\n---\n' >"$WORK/row/.codex-pro/visual-xval-2.md"
  status_case "$1" "$WORK/row" "" 0 "$TABLE
| visual-xval-1.md | visual-xval | — | (unparseable frontmatter) | — | — |
| visual-xval-2.md | visual-xval | — | 50.0% agreement | — | — |"
}
# spectra-scenario: status / Malformed frontmatter in single file does not abort
unreadable_case "a value that is no number does not stop the other rows" <<<$'---\nagreement_rate: 1.2.3\n---'
unreadable_case "a block of fields that does not start the file is not its frontmatter" \
  <<<$'a first line\n---\nagreement_rate: 0.9\n---'
# spectra-scenario: status / Contents and names cannot change the table / an empty field
row_case "an empty field does not take the next line" review-1.md $'target:\nfindings_count: 3\nerror: \nmodel: other' \
  '| review-1.md | review | — | 3 findings | — | — |'

assert_eq "" "$WROTE" "behavioral: no run made, changed or removed a file"

report_summary "status"
