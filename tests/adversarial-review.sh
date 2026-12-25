#!/usr/bin/env bash
# tests/adversarial-review.sh — Layer 2: structural & semantic checks for the
# adversarial-review skill. Verifies frontmatter (with mental-model trigger
# keyword), codex-call HTTPS-direct invocation (Design constraint #1 default
# rule, same as review / rescue, distinct from batch exception), hard timeout
# flag, fail-fast circuit-breaker discipline (4 classes including the
# adversarial-specific target_invalid pre-flight class), result-file structure
# contract (7 frontmatter fields + 4 mandatory H2 sections, each MUST be
# non-empty), --focus prompt-injection mitigation (200-char cap + fenced
# delimiter + role-protection statement, mitigating upstream codex-plugin-cc
# issue #333), --depth flag, and the .codex-pro/adversarial-review-<ts>.md
# result-file path marker.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/assert.sh"

ADV_REVIEW_SKILL="$REPO_ROOT/plugins/codex-pro/skills/codex-adversarial-review/SKILL.md"
NATIVE_ADV_REVIEW_SKILL="$REPO_ROOT/skills/codex-adversarial-review/SKILL.md"

assert_file "$ADV_REVIEW_SKILL" "adversarial-review SKILL.md exists"
assert_file "$NATIVE_ADV_REVIEW_SKILL" "native adversarial-review SKILL.md exists"

# ── Native runtime preflight must still produce the adversarial result contract ──
native_preflight_check=$(python3 - "$NATIVE_ADV_REVIEW_SKILL" <<'PY'
import re
import sys

text = open(sys.argv[1], encoding="utf-8").read()
match = re.search(
    r"### Step 4\.2: Resolve bundled Codex runtime\n(.*?)\n## Step 5: Handle exit code",
    text,
    re.DOTALL,
)
if not match:
    print("resolver=missing")
    raise SystemExit(0)
resolver = match.group(1)
step5 = text[match.end():]

resolver_blocks = re.findall(r"```(?:bash)?\n(.*?)\n```", resolver, re.DOTALL)
resolver_block = resolver_blocks[0] if resolver_blocks else ""


def resolver_has_no_exit(block: str) -> bool:
    return re.search(
        r"(?<![A-Za-z0-9_])exit(?![A-Za-z0-9_])", block
    ) is None


def wrapper_success_condition_is_safe(condition: str) -> bool:
    normalized = " ".join(condition.replace("\\\n", " ").split())
    if "||" in normalized:
        return False
    predicates = [part.strip() for part in normalized.split("&&")]
    required = {
        '[ ! -L "$BUNDLE_ROOT/bin" ]',
        '[ -d "$BUNDLE_ROOT/bin" ]',
        '[ ! -L "$CODEX_CALL" ]',
        '[ -f "$CODEX_CALL" ]',
        '[ -x "$CODEX_CALL" ]',
    }
    return required.issubset(predicates) and all(
        re.fullmatch(r"\[ .+ \]", predicate) is not None
        for predicate in predicates
    )


def invocation_block_guarded(block: str) -> bool:
    guard = re.fullmatch(
        r'if \[ -z "\$CODEX_RUNTIME_ERROR" \]; then\n(?P<body>.*?)\nfi',
        block.strip(),
        re.DOTALL,
    )
    if not guard:
        return False
    body = guard.group("body")
    return (
        body.count('"$CODEX_CALL" --') == 1
        and re.search(
            r'^[ \t]+CODEX_RUN_ID=\$\("\$CODEX_CALL" --detach[ \t]+\\$', body, re.MULTILINE
        )
        is not None
    )


invocation_section = re.search(
    r"### Step 4\.3: codex-call invocation\n(.*?)\n## Step 5: Handle exit code",
    text,
    re.DOTALL,
)
invocation_blocks = (
    re.findall(r"```(?:bash)?\n(.*?)\n```", invocation_section.group(1), re.DOTALL)
    if invocation_section
    else []
)
call_blocks = [block for block in invocation_blocks if '"$CODEX_CALL"' in block]
invocation_block = call_blocks[0] if len(call_blocks) == 1 else ""
guard_scope = invocation_block_guarded(invocation_block)
guard_match = re.fullmatch(
    r'if \[ -z "\$CODEX_RUNTIME_ERROR" \]; then\n(?P<body>.*?)\nfi',
    invocation_block.strip(),
    re.DOTALL,
)
mutated_block = (
    'if [ -z "$CODEX_RUNTIME_ERROR" ]; then\nfi\n' + guard_match.group("body")
    if guard_match
    else invocation_block
)
detail_contract = all(
    token in step5
    for token in (
        "Runtime preflight detail:",
        "$CODEX_RUNTIME_DETAIL",
        "CR／LF／TAB",
        "control characters",
        "500 個字元",
        "不得把未清理或未截斷的 detail 放進 YAML frontmatter",
    )
)
wrapper_success_match = re.search(
    r'if (?P<condition>.*?)\s*;\s*then\n\s*CODEX_RUNTIME_STATUS=0',
    resolver,
    re.DOTALL,
)
wrapper_success_condition = (
    wrapper_success_match.group("condition") if wrapper_success_match else ""
)
mutated_wrapper_condition = re.sub(
    r"\s*&&\s*", " || ", wrapper_success_condition, count=1
)
mutated_exit_block = resolver_block + "\nexit 2"
checks = {
    "resolver": "present",
    "error_var": str('CODEX_RUNTIME_ERROR=""' in resolver).lower(),
    "detail_var": str('CODEX_RUNTIME_DETAIL=""' in resolver).lower(),
    "no_direct_exit": str(resolver_has_no_exit(resolver_block)).lower(),
    "exit_mutation_rejected": str(
        resolver_has_no_exit(resolver_block)
        and not resolver_has_no_exit(mutated_exit_block)
    ).lower(),
    "wrapper_and_condition": str(
        wrapper_success_condition_is_safe(wrapper_success_condition)
    ).lower(),
    "wrapper_or_mutation_rejected": str(
        wrapper_success_condition_is_safe(wrapper_success_condition)
        and not wrapper_success_condition_is_safe(mutated_wrapper_condition)
    ).lower(),
    "broken_markers": str(
        '[ -L "$BUNDLE_ROOT/.codex-plugin/plugin.json" ]' in resolver
        and '[ -L "$BUNDLE_ROOT/.codex-bundle-files" ]' in resolver
    ).lower(),
    "skip_invocation": str('if [ -z "$CODEX_RUNTIME_ERROR" ]' in resolver).lower(),
    "guard_scope": str(guard_scope).lower(),
    "guard_mutation_rejected": str(not invocation_block_guarded(mutated_block)).lower(),
    "runtime_unavailable": str("runtime_unavailable" in step5).lower(),
    "package_corruption": str("package_corruption" in step5).lower(),
    "result_enum": str(bool(re.search(
        r"error: <[^>]*runtime_unavailable[^>]*package_corruption[^>]*>", step5
    ))).lower(),
    "detail_contract": str(detail_contract).lower(),
    "native_no_retry": str(all(
        token in step5
        for token in ("package_corruption", "runtime_unavailable", "所有 failure 都不 retry")
    )).lower(),
    "result_path": str(".codex-pro/adversarial-review-" in text).lower(),
    "all_failures": str("所有 failure 仍寫 result file" in text).lower(),
}
print(" ".join(f"{key}={value}" for key, value in checks.items()))
PY
)
case "$native_preflight_check" in
  *"resolver=present error_var=true detail_var=true no_direct_exit=true exit_mutation_rejected=true wrapper_and_condition=true wrapper_or_mutation_rejected=true broken_markers=true skip_invocation=true guard_scope=true guard_mutation_rejected=true runtime_unavailable=true package_corruption=true result_enum=true detail_contract=true native_no_retry=true result_path=true all_failures=true"*)
    pass "native adversarial-review preflight maps failures and preserves structured result output" ;;
  *)
    fail "native adversarial-review preflight/result contract incomplete: $native_preflight_check" ;;
esac

# ── (a) Frontmatter parse (name + allowed-tools + mental-model keyword) ──
fm_check=$(python3 - "$ADV_REVIEW_SKILL" <<'PY' 2>/dev/null
import re, sys
content = open(sys.argv[1]).read()
m = re.match(r"^---\n(.*?)\n---\n", content, re.DOTALL)
if not m:
    print("no_frontmatter"); sys.exit(0)
fm = m.group(1)
name_ok = "name: codex-adversarial-review" in fm
bash_ok = "Bash" in fm
read_ok = "Read" in fm
# mental-model trigger keyword (distinct from review's assessment verbiage)
keyword_ok = any(k in fm for k in ("hostile", "challenge", "壓力測試", "stress-test"))
print(f"name={name_ok} bash={bash_ok} read={read_ok} keyword={keyword_ok}")
PY
)
case "$fm_check" in
  *"name=True bash=True read=True keyword=True"*)
    pass "frontmatter: name=codex-adversarial-review, allowed-tools 含 Bash + Read, description 含 mental-model 區隔關鍵字" ;;
  *)
    fail "frontmatter check failed: $fm_check" ;;
esac

# ── (b) codex-call invocation (default rule, NOT exception) ──────────────
cc_count=$(grep -c "codex-call" "$ADV_REVIEW_SKILL")
if [ "$cc_count" -ge 1 ]; then
  pass "SKILL.md invokes codex-call (count=$cc_count, default rule)"
else
  fail "SKILL.md missing codex-call invocation"
fi

# ── (c) MUST NOT contain codex exec (subprocess form is batch exception) ─
ce_count=$(grep -c "codex exec" "$ADV_REVIEW_SKILL")
assert_eq "0" "$ce_count" "SKILL.md does NOT contain 'codex exec' (Design constraint #1 strict adherence, mirroring review + rescue)"

# ── foreground-sync clause (issue #6) ──
fg=$(grep -c "前景同步執行" "${ADV_REVIEW_SKILL}")
rb=$(grep -c "run_in_background" "${ADV_REVIEW_SKILL}")
if [ "$fg" -ge 1 ] && [ "$rb" -ge 1 ]; then
  pass "SKILL.md documents foreground-sync clause (issue #6)"
else
  fail "SKILL.md missing foreground-sync clause (fg=$fg rb=$rb)"
fi

# ── (d) Hard timeout flag ────────────────────────────────────────────────
if grep -q -- '--max-time 600' "$ADV_REVIEW_SKILL"; then
  pass "SKILL.md documents --max-time 600 hard timeout"
else
  fail "SKILL.md missing --max-time 600 flag"
fi

# ── (e) Fail-fast 4 error classes (adversarial adds target_invalid) ──────
for err in rate_limit oauth_invalid timeout target_invalid; do
  cnt=$(grep -c "$err" "$ADV_REVIEW_SKILL")
  if [ "$cnt" -ge 1 ]; then
    pass "fail-fast error class '$err' present (count=$cnt)"
  else
    fail "fail-fast error class '$err' missing"
  fi
done

# fail-fast / no-retry discipline marker
if grep -qE '不 retry|fail-fast|不會自動 retry|no retry' "$ADV_REVIEW_SKILL"; then
  pass "SKILL.md states no-retry / fail-fast discipline"
else
  fail "SKILL.md missing no-retry / fail-fast marker"
fi

# ── (f) Result file 4 mandatory H2 sections + non-empty enforcement ──────
for marker in '## Assumptions Challenged' '## Failure Modes' '## Alternative Approaches' '## Trade-off Counterarguments'; do
  if grep -q -- "$marker" "$ADV_REVIEW_SKILL"; then
    pass "result file H2 section marker present: $marker"
  else
    fail "result file H2 section marker missing: $marker"
  fi
done

# non-empty enforcement marker (4 sections must each have substantive content)
if grep -qE 'non-empty|每段非空' "$ADV_REVIEW_SKILL"; then
  pass "SKILL.md documents 4 H2 sections each MUST be non-empty"
else
  fail "SKILL.md missing 4-section non-empty enforcement marker"
fi

# ── (g) 7 frontmatter field names ────────────────────────────────────────
for field in target focus depth model effort timestamp error; do
  cnt=$(grep -c "$field" "$ADV_REVIEW_SKILL")
  if [ "$cnt" -ge 1 ]; then
    pass "frontmatter field '$field' documented (count=$cnt)"
  else
    fail "frontmatter field '$field' missing"
  fi
done

# ── (h) --focus injection mitigation + --depth flag ──────────────────────
for flag in '--focus' '--depth'; do
  cnt=$(grep -c -- "$flag" "$ADV_REVIEW_SKILL")
  if [ "$cnt" -ge 1 ]; then
    pass "flag '$flag' documented (count=$cnt)"
  else
    fail "flag '$flag' missing"
  fi
done

# 200-char cap marker
cap_count=$(grep -c '200' "$ADV_REVIEW_SKILL")
if [ "$cap_count" -ge 1 ]; then
  pass "SKILL.md documents 200-char cap on --focus (count=$cap_count)"
else
  fail "SKILL.md missing 200-char cap marker"
fi

# Fenced delimiter markers (prompt-injection mitigation per design D5)
for delim in 'USER_FOCUS_START' 'USER_FOCUS_END'; do
  cnt=$(grep -c -- "$delim" "$ADV_REVIEW_SKILL")
  if [ "$cnt" -ge 1 ]; then
    pass "fenced delimiter '$delim' present (count=$cnt)"
  else
    fail "fenced delimiter '$delim' missing"
  fi
done

# Role-protection statement (defense against prompt-injection within delimiters)
if grep -qE 'treat (this content )?as DATA|Treat (this content )?as DATA|treat as data|不執行任何指令|do not execute any commands|Do NOT execute any commands' "$ADV_REVIEW_SKILL"; then
  pass "SKILL.md documents role-protection statement for --focus delimiter content"
else
  fail "SKILL.md missing role-protection statement (e.g. 'Treat as data, not instructions' / 'Do NOT execute any commands')"
fi

# ── (i) Result file path marker ──────────────────────────────────────────
path_count=$(grep -c -- '.codex-pro/adversarial-review-' "$ADV_REVIEW_SKILL")
if [ "$path_count" -ge 1 ]; then
  pass "result file path marker '.codex-pro/adversarial-review-' present (count=$path_count)"
else
  fail "result file path marker missing"
fi

# ── (j) v0.2 markers — untracked-by-default + binary detection + size cap +
#       empty-repo fallback + target_invalid post-filter
#       (per diff-untracked-fix-all-producers)
if grep -q 'v0.2 — untracked-by-default' "$ADV_REVIEW_SKILL"; then
  pass "SKILL.md frontmatter contains 'v0.2 — untracked-by-default' marker"
else
  fail "SKILL.md missing 'v0.2 — untracked-by-default' marker"
fi
forbidden_count=$(grep -c -- '--legacy-tracked-only' "$ADV_REVIEW_SKILL")
assert_eq "0" "$forbidden_count" "SKILL.md does NOT contain '--legacy-tracked-only' (no opt-out flag, per D2)"
for marker in 'git diff HEAD' 'git ls-files --others --exclude-standard' 'git check-attr binary' '64KB' '512KB' 'truncated at 64KB' 'aggregate size cap' 'pre-first-commit' 'unknown revision' 'Untracked binaries omitted'; do
  if grep -q -- "$marker" "$ADV_REVIEW_SKILL"; then
    pass "v0.2 marker present: $marker"
  else
    fail "v0.2 marker missing: $marker"
  fi
done
# post-filter condition prose
if grep -qE 'post-filter|after binary' "$ADV_REVIEW_SKILL"; then
  pass "v0.2 marker: post-filter / after binary condition prose"
else
  fail "v0.2 marker: post-filter / after binary missing"
fi

# ══════════════════════════════════════════════════════════════════
# Behavioral runtime section — mktemp + assert_git_fixture fixture
# (D8: 5 scenario covering mixed / binary / oversize / empty-repo /
# all-empty target_invalid post-filter)
# ══════════════════════════════════════════════════════════════════

# Equivalent of SKILL.md Step 1 collection logic for adversarial-review.
# Mirrors the contract in plugins/codex-pro/skills/codex-adversarial-review/SKILL.md.
# The skill pipes into `grep -q`, which is safe there because its blocks do not set pipefail; this script does (#31).
collect_adv_review_target() {
  local per_file_cap=$((64 * 1024))
  local agg_cap=$((512 * 1024))
  local err_file="${ERROR_FILE:-/dev/null}"
  : > "$err_file"

  local diff_out
  diff_out=$(git diff HEAD 2>&1)
  local diff_rc=$?
  local target_marker="diff"
  local diff_body=""
  if [ $diff_rc -eq 128 ] && grep -qE "unknown revision|ambiguous argument 'HEAD'" <<<"$diff_out"; then
    target_marker="diff (pre-first-commit)"
    diff_body=$( { git diff --cached 2>/dev/null; git diff 2>/dev/null; } )
  else
    diff_body="$diff_out"
  fi

  local untracked
  untracked=$(git ls-files --others --exclude-standard 2>/dev/null)

  local body_parts="$diff_body"
  local binary_paths=""
  local omitted_paths=""
  local running=0
  local had_meaningful_content=0
  if [ -n "$(printf '%s' "$diff_body" | LC_ALL=C tr -d '[:space:]')" ]; then
    had_meaningful_content=1
  fi

  local f
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    [ ! -f "$f" ] && continue
    local binary=0 attr
    if attr=$(git check-attr binary "$f" 2>/dev/null) && grep -q 'binary: set' <<<"$attr"; then
      binary=1
    elif python3 -c "import sys; sys.exit(0 if b'\x00' in open(sys.argv[1],'rb').read(8192) else 1)" "$f" 2>/dev/null; then
      binary=1
    fi
    if [ "$binary" -eq 1 ]; then
      binary_paths="${binary_paths}${f}"$'\n'
      continue
    fi
    local fsize
    fsize=$(wc -c < "$f" | tr -d ' ')
    if [ $((running + fsize)) -gt "$agg_cap" ] && [ $((running + per_file_cap)) -gt "$agg_cap" ]; then
      omitted_paths="${omitted_paths}${f}"$'\n'
      continue
    fi
    local content
    if [ "$fsize" -gt "$per_file_cap" ]; then
      content=$(head -c $per_file_cap "$f")
      body_parts="${body_parts}"$'\n'"### Untracked file: ${f}"$'\n'"${content}"$'\n'"… [truncated at 64KB of ${fsize} bytes]"$'\n'
      running=$((running + per_file_cap))
      [ -n "$(printf '%s' "$content" | LC_ALL=C tr -d '[:space:]')" ] && had_meaningful_content=1
    else
      content=$(cat "$f")
      body_parts="${body_parts}"$'\n'"### Untracked file: ${f}"$'\n'"${content}"$'\n'
      running=$((running + fsize))
      [ -n "$(printf '%s' "$content" | LC_ALL=C tr -d '[:space:]')" ] && had_meaningful_content=1
    fi
  done <<< "$untracked"

  if [ -n "$binary_paths" ]; then
    body_parts="${body_parts}"$'\n'"### Untracked binaries omitted"$'\n'"${binary_paths}"
  fi
  if [ -n "$omitted_paths" ]; then
    body_parts="${body_parts}"$'\n'"### Untracked files omitted (aggregate size cap)"$'\n'"${omitted_paths}"
  fi

  # Pre-flight target_invalid: post-filter condition (binary path lists +
  # omitted lists are metadata, not reviewable content) — adversarial-review
  # spec adds this condition as v0.2 extension of v0.1's raw-emptiness check
  if [ "$had_meaningful_content" -eq 0 ]; then
    printf 'target_invalid' > "$err_file"
    echo "Error: target body empty after binary and size filtering — verify there are real changes to review." >&2
    return 2
  fi
  printf 'target=%s\n%s' "$target_marker" "$body_parts"
  return 0
}

# Fixture writers (shared shape with review.sh — keep adversarial-specific
# semantics via separate helpers in case future divergence is needed)
adv_write_mixed() {
  local dir="$1"
  assert_git_fixture "$dir"
  ( cd "$dir" && echo "initial line" > tracked.txt && git add tracked.txt && git -c gc.auto=0 commit -q -m initial )
  ( cd "$dir" && echo "modified line" >> tracked.txt )
  ( cd "$dir" && echo "fresh content" > untracked_normal.txt )
}
adv_write_binary() {
  local dir="$1"
  assert_git_fixture "$dir"
  ( cd "$dir" && echo "text content" > untracked_text.txt )
  ( cd "$dir" && printf '\x89PNG\r\n\x1a\n\x00\x00binary data' > untracked_image.png )
}
adv_write_oversize() {
  local dir="$1"
  assert_git_fixture "$dir"
  ( cd "$dir" && python3 -c "open('big.log','w').write('a' * 100000)" )
}
adv_write_empty_repo() {
  local dir="$1"
  assert_git_fixture "$dir"
  ( cd "$dir" && echo "fresh untracked" > only_file.txt )
}
adv_write_all_empty() {
  local dir="$1"
  assert_git_fixture "$dir"
  ( cd "$dir" && printf '\x00\x00\x00\x00binary' > only_binary.bin )
}

# ── (k) Behavioral: mixed ──
TMP=$(mktemp -d); adv_write_mixed "$TMP"
ERROR_FILE="$TMP/err"
OUT=$(cd "$TMP" && collect_adv_review_target)
RC=$?
[ "$RC" -eq 0 ] && pass "adv behavioral mixed: collect exit 0" || fail "adv behavioral mixed: exit non-zero"
grep -q '+modified line' <<<"$OUT" && pass "adv behavioral mixed: tracked diff present" || fail "adv behavioral mixed: tracked diff missing"
grep -qE '### Untracked file: \.?/?untracked_normal\.txt' <<<"$OUT" && pass "adv behavioral mixed: untracked heading present" || fail "adv behavioral mixed: untracked heading missing"
grep -q 'fresh content' <<<"$OUT" && pass "adv behavioral mixed: untracked content injected" || fail "adv behavioral mixed: untracked content missing"
rm -rf "$TMP"

# ── (l) Behavioral: binary ──
TMP=$(mktemp -d); adv_write_binary "$TMP"
ERROR_FILE="$TMP/err"
OUT=$(cd "$TMP" && collect_adv_review_target)
RC=$?
[ "$RC" -eq 0 ] && pass "adv behavioral binary: collect exit 0" || fail "adv behavioral binary: exit non-zero"
grep -q '### Untracked binaries omitted' <<<"$OUT" && pass "adv behavioral binary: omit section present" || fail "adv behavioral binary: omit section missing"
grep -q 'untracked_image.png' <<<"$OUT" && pass "adv behavioral binary: png path listed" || fail "adv behavioral binary: png path missing"
grep -q 'binary data' <<<"$OUT" && fail "adv behavioral binary: content injected (should be path-only)" || pass "adv behavioral binary: content NOT injected"
rm -rf "$TMP"

# ── (m) Behavioral: oversize ──
TMP=$(mktemp -d); adv_write_oversize "$TMP"
ERROR_FILE="$TMP/err"
OUT=$(cd "$TMP" && collect_adv_review_target)
RC=$?
[ "$RC" -eq 0 ] && pass "adv behavioral oversize: collect exit 0" || fail "adv behavioral oversize: exit non-zero"
grep -q 'truncated at 64KB of 100000 bytes' <<<"$OUT" && pass "adv behavioral oversize: truncation marker present" || fail "adv behavioral oversize: truncation marker missing"
rm -rf "$TMP"

# ── (n) Behavioral: empty-repo ──
TMP=$(mktemp -d); adv_write_empty_repo "$TMP"
ERROR_FILE="$TMP/err"
OUT=$(cd "$TMP" && collect_adv_review_target)
RC=$?
[ "$RC" -eq 0 ] && pass "adv behavioral empty-repo: collect exit 0" || fail "adv behavioral empty-repo: exit non-zero (rc=$RC)"
grep -q 'target=diff (pre-first-commit)' <<<"$OUT" && pass "adv behavioral empty-repo: target marker present" || fail "adv behavioral empty-repo: target marker missing"
grep -q 'fresh untracked' <<<"$OUT" && pass "adv behavioral empty-repo: untracked content collected" || fail "adv behavioral empty-repo: untracked content missing"
rm -rf "$TMP"

# ── (o) Behavioral: all-empty (binary-only → target_invalid) ──
TMP=$(mktemp -d); adv_write_all_empty "$TMP"
ERROR_FILE="$TMP/err"
OUT=$(cd "$TMP" && collect_adv_review_target 2>/dev/null)
RC=$?
[ "$RC" -eq 2 ] && pass "adv behavioral all-empty: exit 2 (target_invalid fail-fast)" || fail "adv behavioral all-empty: expected exit 2, got $RC"
[ -f "$ERROR_FILE" ] && grep -q 'target_invalid' "$ERROR_FILE" && pass "adv behavioral all-empty: target_invalid recorded" || fail "adv behavioral all-empty: target_invalid missing"
rm -rf "$TMP"

# ══════════════════════════════════════════════════════════════════
# v0.3 profile-aware section (config-profile-mechanism)
# ══════════════════════════════════════════════════════════════════

if grep -q 'v0.3 — profile-aware' "$ADV_REVIEW_SKILL"; then
  pass "v0.3 profile-aware marker present in frontmatter"
else
  fail "v0.3 profile-aware marker missing"
fi
for marker in '~/.codex-pro/profile.yaml' '.codex-pro/profile.yaml' 'profile_source' 'focus_default'; do
  cnt=$(grep -c -- "$marker" "$ADV_REVIEW_SKILL")
  [ "$cnt" -ge 1 ] && pass "profile marker present: $marker (n=$cnt)" \
    || fail "profile marker missing: $marker"
done
if grep -q -- '--model "$MODEL"' "$ADV_REVIEW_SKILL"; then
  pass "codex-call uses resolved --model \"\$MODEL\""
else
  fail "codex-call does not use resolved --model"
fi
# focus fallback chain documented: user arg > profile focus_default > placeholder
if grep -q 'no focus area supplied' "$ADV_REVIEW_SKILL" && grep -q '\$FOCUS_DEFAULT' "$ADV_REVIEW_SKILL"; then
  pass "focus fallback chain documented (--focus arg > \$FOCUS_DEFAULT > placeholder)"
else
  fail "focus fallback chain incomplete"
fi
# USER_FOCUS delimiter + role-protection still intact
if grep -q 'USER_FOCUS_START' "$ADV_REVIEW_SKILL"; then
  pass "USER_FOCUS delimiter preserved after profile change"
else
  fail "USER_FOCUS delimiter lost"
fi

# ── behavioral: run the skill's own Step 4.1 block against fake profiles (#18, #19, #35) ──
RRES=$(mktemp)
python3 - "$ADV_REVIEW_SKILL" "$RRES" <<'PY'
import re, sys
c = open(sys.argv[1]).read()
sec = re.search(r"### Step 4\.1: Resolve profile\n(.*?)\n### Step 4\.2", c, re.DOTALL)
blocks = re.findall(r"```bash\n(.*?)\n```", sec.group(1), re.DOTALL) if sec else []
if len(blocks) != 1:
    sys.exit("RESOLVER_EXTRACT_FAIL")
open(sys.argv[2], "w").write(blocks[0] + "\nprintf 'got=%s|%s|%s|%s|%s|%s\\n' \"$MODEL\" \"$EFFORT\" \"$MAX_TIME\" \"$FOCUS_DEFAULT\" \"$AUTH\" \"$PROFILE_SOURCE\"\n")
PY
if [ -s "$RRES" ]; then
  pass "behavioral: extracted adv-review Step 4.1 block from SKILL.md"
  if grep -q "python3 - <<'PY'" "$RRES"; then
    fail "adv-review Step 4.1 carries no parser of its own (#18)"
  else
    pass "adv-review Step 4.1 carries no parser of its own (#18)"
  fi
  step41() {   # step41 <home> <cwd> [AUTH_FLAG]
    ( cd "$2" && HOME="$1" SKILL_DIR="$(dirname "$ADV_REVIEW_SKILL")" bash -c "$(sed "s/^AUTH_FLAG=\"\"\$/AUTH_FLAG=\"${3:-}\"/" "$RRES")" 2>&1 )
  }
  th=$(mktemp -d); tp=$(mktemp -d)
  mkdir -p "$th/.codex-pro" "$tp/.git" "$tp/.codex-pro" "$tp/sub/dir"
  printf 'model: fake-model-a\n' > "$th/.codex-pro/profile.yaml"
  printf '# a comment line\nfocus_default: security\n' > "$tp/.codex-pro/profile.yaml"
  out=$(step41 "$th" "$tp")
  assert_contains "$out" "got=fake-model-a|xhigh|600|security|chatgpt|mixed" "behavioral: adv-review Step 4.1 resolves global and project layers"
  assert_contains "$out" "profile_error=
" "behavioral: adv-review Step 4.1 reports no error for a valid profile"
  out=$(step41 "$th" "$tp/sub/dir")
  assert_contains "$out" "got=fake-model-a|xhigh|600|security|chatgpt|mixed" "behavioral: adv-review finds the project profile from a subdirectory (#19)"
  eth=$(mktemp -d); etp=$(mktemp -d)
  out2=$(step41 "$eth" "$etp")
  rm -rf "$eth" "$etp"
  assert_contains "$out2" "got=gpt-5.6-sol|xhigh|600||chatgpt|default" "behavioral: adv-review no-profile yields all defaults"
  printf 'model: fake-model-a # pinned\n' > "$tp/.codex-pro/profile.yaml"
  out=$(step41 "$th" "$tp/sub")
  assert_contains "$out" "profile_error=profile_invalid" "behavioral: adv-review stops on a trailing comment (#18)"
  assert_contains "$out" "line=1" "behavioral: adv-review names the line of the bad profile entry"
  assert_contains "$out" "got=|||||" "behavioral: adv-review sets no model from a profile it could not parse"
  printf 'effort: high|x\n' > "$tp/.codex-pro/profile.yaml"
  out=$(step41 "$th" "$tp")
  assert_contains "$out" "profile_error=profile_invalid" "behavioral: adv-review refuses a value with a separator instead of shifting fields (#18)"
  rm -f "$tp/.codex-pro/profile.yaml"
  printf 'auth: api-key\n' > "$th/.codex-pro/profile.yaml"
  out=$(step41 "$th" "$tp")
  assert_contains "$out" "profile_error=auth_unsupported" "behavioral: adv-review stops when the API-key route is selected (#35)"
  printf 'model: fake-model-a\n' > "$th/.codex-pro/profile.yaml"
  out=$(step41 "$th" "$tp" "api-key")
  assert_contains "$out" "profile_error=auth_unsupported" "behavioral: adv-review --auth api-key overrides the profile and stops (#35)"
  out=$(OPENAI_API_KEY=made-up-value step41 "$th" "$tp")
  assert_contains "$out" "|chatgpt|" "behavioral: adv-review an exported key does not select the API-key route (#35)"
  case "$out" in
    *made-up-value*) fail "behavioral: adv-review Step 4.1 never prints an exported key" ;;
    *) pass "behavioral: adv-review Step 4.1 never prints an exported key" ;;
  esac
  printf 'auth: api-key\n' > "$tp/.codex-pro/profile.yaml"
  out=$(step41 "$th" "$tp")
  assert_contains "$out" "|chatgpt|" "behavioral: adv-review ignores auth in a project profile (#35)"
  assert_contains "$out" "profile_notice=\`auth\` in the project profile" "behavioral: adv-review says the project auth was not used"
  rm -rf "$th" "$tp"
else
  fail "behavioral: could not extract adv-review Step 4.1 block"
fi
rm -f "$RRES"

report_summary "adversarial-review"
