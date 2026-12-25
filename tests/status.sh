#!/usr/bin/env bash
# tests/status.sh — Layer 2: structural + behavioral runtime checks for
# the status skill. Structural section verifies SKILL.md frontmatter,
# read-only category prose, absence of Codex HTTP wrapper / subprocess /
# mkdir literals, presence of --skill filter / table header / 4/4 sections
# marker / not-yet-created + No-result-files-found markers. Behavioral
# section uses mktemp + fake .codex-pro/ fixture (D5 behavioral runtime
# test pattern) to exercise actual scan + frontmatter parse + markdown
# table output across the missing / empty / populated states, including
# heterogeneous producer schemas (review / rescue / adversarial-review)
# and a malformed-YAML row.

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

# ── (e) Markdown table header marker ─────────────────────────────
if grep -q '| filename | skill type' "$STATUS_SKILL"; then
  pass "SKILL.md documents markdown table header"
else
  fail "SKILL.md missing markdown table header"
fi

# ── (f) heterogeneous schema markers ─────────────────────────────
if grep -q '4/4 sections' "$STATUS_SKILL"; then
  pass "SKILL.md documents adversarial-review '4/4 sections' summary"
else
  fail "SKILL.md missing '4/4 sections' marker"
fi

# ── (g) Missing / empty .codex-pro/ informational handling ───────
if grep -q 'not yet created' "$STATUS_SKILL"; then
  pass "SKILL.md documents missing .codex-pro/ informational message"
else
  fail "SKILL.md missing 'not yet created' marker"
fi
if grep -q 'No result files found' "$STATUS_SKILL"; then
  pass "SKILL.md documents empty .codex-pro/ informational message"
else
  fail "SKILL.md missing 'No result files found' marker"
fi

# ── (h) setup comparison + read-only category 定位 ──────────────
if grep -q 'setup' "$STATUS_SKILL"; then
  pass "SKILL.md references setup skill (read-only category sibling)"
else
  fail "SKILL.md missing setup comparison"
fi

# ══════════════════════════════════════════════════════════════════
# Behavioral runtime section (D5: mktemp + fake .codex-pro/ fixture)
# ══════════════════════════════════════════════════════════════════

# The scan, the filter, the program that prints the rows, the table header and the two messages all come from the
# shipped SKILL.md. A copy of them here hid that the shipped program printed no row (#56).
# status_part <heading prefix> <info string> <n>: the n-th (1-based) fenced block with that info string in the section
status_part() {
  python3 -I -B - "$STATUS_SKILL" "$1" "$2" "$3" <<'PY'
import re, sys
path, heading, info, n = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
section, blocks, block = False, [], None
for line in open(path, encoding="utf-8").read().split("\n"):
    if block is None and line.startswith("## "):
        section = line.startswith("## " + heading)
    fence = re.match(r"^```(.*)$", line)
    if fence and block is None:
        block, wanted = [], section and fence.group(1).strip() == info
    elif fence:
        if wanted:
            blocks.append("\n".join(block))
        block = None
    elif block is not None:
        block.append(line)
if not 1 <= n <= len(blocks):
    sys.exit("SKILL.md: no %s block %d under %s" % (info or "plain", n, heading))
print(blocks[n - 1])
PY
}
STATUS_PARTS_OK=1
STATUS_SCAN=$(status_part "Step 1" bash 1) || STATUS_PARTS_OK=0
STATUS_FILTER=$(status_part "Step 1" bash 2) || STATUS_PARTS_OK=0
STATUS_ROWS=$(status_part "Step 2" bash 1) || STATUS_PARTS_OK=0
STATUS_HEADER=$(status_part "Step 3" "" 1) || STATUS_PARTS_OK=0
STATUS_HEADER=$(printf '%s\n' "$STATUS_HEADER" | sed '/^<rows from Step 2>$/d')
STATUS_MISSING=$(status_part "Step 4" "" 1) || STATUS_PARTS_OK=0
STATUS_EMPTY=$(status_part "Step 4" "" 2) || STATUS_PARTS_OK=0
assert_eq 1 "$STATUS_PARTS_OK" "SKILL.md holds every part that the runs below take from it"

# run_status [filter]: what the skill prints in the current directory
run_status() {
  SKILL_FILTER="${1:-}" STATUS_HEADER="$STATUS_HEADER" STATUS_MISSING="$STATUS_MISSING" STATUS_EMPTY="$STATUS_EMPTY" \
    bash -c "$STATUS_SCAN
$STATUS_FILTER
case \"\$STATE\" in
  missing) printf '%s\\n' \"\$STATUS_MISSING\" ;;
  empty) printf '%s\\n' \"\$STATUS_EMPTY\" ;;
  populated)
    printf '%s\\n' \"\$STATUS_HEADER\"
$STATUS_ROWS
    ;;
esac"
}

# Fixture helper — writes 3 valid producer files + 1 malformed
write_fixture() {
  local dir="$1"
  mkdir -p "$dir/.codex-pro"
  cat > "$dir/.codex-pro/review-20260601T120000Z.md" <<'F'
---
target: diff
findings_count: 5
model: gpt-5.6-sol
effort: xhigh
timestamp: 2026-06-01T12:00:00+08:00
---

# Review
F
  cat > "$dir/.codex-pro/rescue-20260601T123000Z.md" <<'F'
---
task_description: 修復 .codex/auth.json TCC 問題
session_id: null
model: gpt-5.6-sol
effort: xhigh
timestamp: 2026-06-01T12:30:00+08:00
outcome: completed
---

# Rescue
F
  cat > "$dir/.codex-pro/adversarial-review-20260601T130000Z.md" <<'F'
---
target: diff
focus: ""
depth: deep
model: gpt-5.6-sol
effort: xhigh
timestamp: 2026-06-01T13:00:00+08:00
---

# Adversarial Review
F
  cat > "$dir/.codex-pro/visual-xval-20261007T120000Z.md" <<'F'
---
skill: visual-xval
target: 12 images (sequence)
model: gpt-5.6-sol
effort: xhigh
timestamp: 2026-10-07T20:00:00+08:00
agreement_rate: 0.917
---

# Visual cross-validation
F
  mkdir -p "$dir/.codex-pro/visual-xval-run-20261007T120000Z"   # a run directory is not a result file
  cat > "$dir/.codex-pro/review-20260601T140000Z.md" <<'F'
this is not yaml frontmatter at all
no leading triple-dash
F
}

# ── (h2) visual-xval is a producer prefix in the SKILL.md itself (#23) ──
# These checks read the text of the SKILL.md; the behavioral cases below run its blocks.
for token in 'review|rescue|adversarial-review|visual-xval|verified)' \
             'must be one of: review, rescue, adversarial-review, visual-xval, verified' \
             'fname.startswith("visual-xval-")' \
             '% agreement'; do
  if grep -qF -- "$token" "$STATUS_SKILL"; then
    pass "SKILL.md carries the visual-xval case: $token"
  else
    fail "SKILL.md carries the visual-xval case: $token"
  fi
done

# ── (i) Missing .codex-pro/ — informational + exit 0 ─────────────
TMP_MISSING=$(mktemp -d)
trap 'rm -rf "$TMP_MISSING"' EXIT
( cd "$TMP_MISSING" && out=$(run_status); rc=$?
  echo "$out" | grep -q 'not yet created' && [ "$rc" -eq 0 ] \
    && echo "PASS_MISSING_OK" || echo "FAIL_MISSING out='$out' rc=$rc"
) > "$TMP_MISSING/result"
if grep -q PASS_MISSING_OK "$TMP_MISSING/result"; then
  pass "behavioral: missing .codex-pro/ prints 'not yet created' + exit 0"
else
  fail "behavioral: missing .codex-pro/ check failed ($(cat "$TMP_MISSING/result"))"
fi

# ── (j) Empty .codex-pro/ — informational + exit 0 ──────────────
TMP_EMPTY=$(mktemp -d)
mkdir -p "$TMP_EMPTY/.codex-pro"
( cd "$TMP_EMPTY" && out=$(run_status); rc=$?
  echo "$out" | grep -q 'No result files found' && [ "$rc" -eq 0 ] \
    && echo "PASS_EMPTY_OK" || echo "FAIL_EMPTY out='$out' rc=$rc"
) > "$TMP_EMPTY/result"
if grep -q PASS_EMPTY_OK "$TMP_EMPTY/result"; then
  pass "behavioral: empty .codex-pro/ prints 'No result files found' + exit 0"
else
  fail "behavioral: empty .codex-pro/ check failed ($(cat "$TMP_EMPTY/result"))"
fi
rm -rf "$TMP_EMPTY"

# ── (k) Populated .codex-pro/ — markdown table + 3 producer rows + malformed handling ──
TMP_POP=$(mktemp -d)
write_fixture "$TMP_POP"
POP_OUT=$(cd "$TMP_POP" && run_status)
POP_RC=$?
assert_eq '| filename | skill type | target / task | outcome summary | timestamp | error |' "$(sed -n 1p <<<"$POP_OUT")" \
  "behavioral: the table starts with the six column headers in order"
# spectra-scenario: status / Populated .codex-pro/ produces a markdown table / heterogeneous frontmatter rendering
for row in '| review-20260601T120000Z.md | review | diff | 5 findings | 2026-06-01 12:00 | — |' \
           '| rescue-20260601T123000Z.md | rescue | 修復 .codex/auth.json TCC 問題 | completed | 2026-06-01 12:30 | — |' \
           '| adversarial-review-20260601T130000Z.md | adversarial-review | diff | 4/4 sections | 2026-06-01 13:00 | — |'; do
  assert_eq 1 "$(printf '%s\n' "$POP_OUT" | grep -cxF -- "$row")" "behavioral: the shipped blocks print exactly this row once: $row"
done
assert_eq 7 "$(printf '%s\n' "$POP_OUT" | wc -l | tr -d ' ')" "behavioral: two header lines and one row for each of the five files, nothing else"
review_rows=$(echo "$POP_OUT" | grep -c 'review-20260601T120000Z.md')
rescue_rows=$(echo "$POP_OUT" | grep -c 'rescue-20260601T123000Z.md')
adv_rows=$(echo "$POP_OUT" | grep -c 'adversarial-review-20260601T130000Z.md')
if [ "$review_rows" -eq 1 ] && [ "$rescue_rows" -eq 1 ] && [ "$adv_rows" -eq 1 ]; then
  pass "behavioral: populated .codex-pro/ shows one row per valid producer file"
else
  fail "behavioral: producer rows: review=$review_rows rescue=$rescue_rows adversarial=$adv_rows"
fi
if echo "$POP_OUT" | grep -q '(unparseable frontmatter)'; then
  pass "behavioral: malformed YAML file renders as '(unparseable frontmatter)'"
else
  fail "behavioral: malformed YAML row missing"
fi
if echo "$POP_OUT" | grep -q '4/4 sections'; then
  pass "behavioral: adversarial-review row shows '4/4 sections' outcome summary"
else
  fail "behavioral: '4/4 sections' summary missing"
fi
if echo "$POP_OUT" | grep -q '5 findings'; then
  pass "behavioral: review row shows '5 findings' outcome summary"
else
  fail "behavioral: '5 findings' summary missing"
fi
if echo "$POP_OUT" | grep -q 'completed'; then
  pass "behavioral: rescue row shows 'completed' outcome enum"
else
  fail "behavioral: 'completed' outcome missing"
fi
[ "$POP_RC" -eq 0 ] && pass "behavioral: populated .codex-pro/ exit 0" \
  || fail "behavioral: populated .codex-pro/ exit non-zero (rc=$POP_RC)"

# ── (l) --skill filter behavioral test ───────────────────────────
FILTER_OUT=$(cd "$TMP_POP" && run_status rescue)
FILTER_RC=$?
if echo "$FILTER_OUT" | grep -q 'rescue-20260601T123000Z.md' && \
   ! echo "$FILTER_OUT" | grep -q 'review-20260601T120000Z.md' && \
   ! echo "$FILTER_OUT" | grep -q 'adversarial-review-20260601T130000Z.md'; then
  pass "behavioral: --skill rescue filters to rescue rows only"
else
  fail "behavioral: --skill rescue filter incorrect"
fi
FILTER_OUT=$(cd "$TMP_POP" && run_status review)
assert_eq "review-20260601T120000Z.md review-20260601T140000Z.md " \
  "$(sed -n 's/^| \([^ ]*\.md\) |.*/\1/p' <<<"$FILTER_OUT" | tr '\n' ' ')" \
  "behavioral: --skill review lists the review files and not the adversarial-review one"
[ "$FILTER_RC" -eq 0 ] && pass "behavioral: --skill rescue exit 0" \
  || fail "behavioral: --skill rescue exit non-zero (rc=$FILTER_RC)"

# Invalid --skill value
INVALID_OUT=$(cd "$TMP_POP" && run_status bogus 2>&1)
INVALID_RC=$?
if echo "$INVALID_OUT" | grep -q 'must be one of: review, rescue, adversarial-review' && [ "$INVALID_RC" -eq 2 ]; then
  pass "behavioral: invalid --skill value rejected with usage hint + exit 2"
else
  fail "behavioral: invalid --skill value handling wrong (out='$INVALID_OUT' rc=$INVALID_RC)"
fi

rm -rf "$TMP_POP"

# ── (m) what a file or a directory can do to the table (#56, review round 1) ──
TMP_ODD=$(mktemp -d)
mkdir -p "$TMP_ODD/real" "$TMP_ODD/linked" "$TMP_ODD/dot/.codex-pro" "$TMP_ODD/cells/.codex-pro"
printf -- '---\ntarget: diff\nfindings_count: 1\n---\n' >"$TMP_ODD/real/review-20260601T120000Z.md"
printf 'x\n' >"$TMP_ODD/real/.hidden.md"
ln -s ../real "$TMP_ODD/linked/.codex-pro"
assert_eq '| review-20260601T120000Z.md | review | diff | 1 findings | 2026-06-01 12:00 | — |' \
  "$(cd "$TMP_ODD/linked" && run_status | sed -n '3,$p')" "behavioral: a .codex-pro that is a symbolic link is listed, without its dotfile"
printf 'x\n' >"$TMP_ODD/dot/.codex-pro/.hidden.md"
assert_contains "$(cd "$TMP_ODD/dot" && run_status)" "No result files found" "behavioral: a directory with only a dotfile is empty"
# a value cannot add a cell, and a control character does not reach the terminal
printf -- '---\ntarget: a | 0 findings\033[2J | b\nfindings_count: 9\n---\n' >"$TMP_ODD/cells/.codex-pro/review-20260601T120000Z.md"
assert_eq '| review-20260601T120000Z.md | review | a \| 0 findings [2J \| b | 9 findings | 2026-06-01 12:00 | — |' \
  "$(cd "$TMP_ODD/cells" && run_status | sed -n '3,$p')" "behavioral: a pipe or a control character in a value does not change the row"
# Each Bash call is a new shell: without the list of the scan the program stops instead of printing no row.
SPLIT_OUT=$(cd "$TMP_ODD/cells" && env -u FILES bash -c "$STATUS_ROWS" 2>&1); SPLIT_RC=$?
if [ "$SPLIT_RC" -ne 0 ] && grep -qF 'Step 1' <<<"$SPLIT_OUT"; then
  pass "behavioral: the rows without the scan in the same Bash call are an error that names Step 1"
else
  fail "behavioral: the rows without the scan in the same Bash call are an error that names Step 1 (rc=$SPLIT_RC '$SPLIT_OUT')"
fi
rm -rf "$TMP_ODD"

# ── (v) visual-xval rows and filter (#23) ────────────────────────
TMP_VX=$(mktemp -d)
write_fixture "$TMP_VX"
VX_OUT=$(cd "$TMP_VX" && run_status)
if echo "$VX_OUT" | grep -qF '| visual-xval-20261007T120000Z.md | visual-xval | 12 images (sequence) | 91.7% agreement | 2026-10-07 12:00 | — |'; then
  pass "behavioral: a visual-xval row shows its agreement rate"
else
  fail "behavioral: visual-xval row wrong ($(echo "$VX_OUT" | grep visual-xval))"
fi
case "$VX_OUT" in
  *visual-xval-run-*) fail "behavioral: the run directory is not listed as a result" ;;
  *) pass "behavioral: the run directory is not listed as a result" ;;
esac
VX_FILTER=$(cd "$TMP_VX" && run_status visual-xval)
if [ "$(echo "$VX_FILTER" | grep -c '^| visual-xval-')" = "1" ] && ! echo "$VX_FILTER" | grep -q '^| review-'; then
  pass "behavioral: --skill visual-xval lists only visual-xval files"
else
  fail "behavioral: --skill visual-xval filter wrong"
fi
VX_BOGUS=$(cd "$TMP_VX" && run_status bogus 2>&1)
if echo "$VX_BOGUS" | grep -qF 'review, rescue, adversarial-review, visual-xval, verified'; then
  pass "behavioral: an invalid --skill lists the four accepted values"
else
  fail "behavioral: invalid --skill hint wrong ($VX_BOGUS)"
fi
rm -rf "$TMP_VX"

report_summary "status"

