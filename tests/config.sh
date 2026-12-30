#!/usr/bin/env bash
# tests/config.sh — Layer 2: structural + behavioral runtime checks for the
# config skill. Structural section verifies SKILL.md frontmatter, read-only
# consumer invariants (no Codex HTTP wrapper / subprocess / mkdir literals),
# the v0.1 schema (4 fields + defaults), and the markdown table contract.
# Behavioral section EXTRACTS the inline python3 resolver from SKILL.md and
# runs it against fake-HOME + fake-project fixtures across 5 profile states
# (no-profile / global-only / project-only / mixed / project-overrides-global).
# Extracting the real resolver (rather than re-implementing it) verifies the
# exact code Claude executes — closing the SKILL.md -> runtime drift gap for
# the resolution algorithm itself.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/assert.sh"

CONFIG_SKILL="$REPO_ROOT/plugins/codex-pro/skills/codex-config/SKILL.md"

# ══════════════════════════════════════════════════════════════════
# Structural section
# ══════════════════════════════════════════════════════════════════

assert_file "$CONFIG_SKILL" "config SKILL.md exists"

# ── (a) Frontmatter parse ────────────────────────────────────────
fm_check=$(python3 - "$CONFIG_SKILL" <<'PY' 2>/dev/null
import re, sys
content = open(sys.argv[1]).read()
m = re.match(r"^---\n(.*?)\n---\n", content, re.DOTALL)
if not m:
    print("no_frontmatter"); sys.exit(0)
fm = m.group(1)
name_ok = "name: codex-config" in fm
bash_ok = "Bash" in fm
read_ok = "Read" in fm
keyword_ok = any(k in fm for k in ("codex profile", "codex config", "codex-pro profile", "which model"))
kw_line = next((l for l in fm.split("\n") if "Trigger keywords" in l), "")
tokens = [x.strip() for x in kw_line.split(":", 1)[-1].split(",")] if kw_line else []
bare_generic = any(x in ("設定", "配置", "config", "settings", "profile") for x in tokens)  # token-level: qualified phrases pass, bare generics bite (issue #4, from #2 verify)
print(f"name={name_ok} bash={bash_ok} read={read_ok} keyword={keyword_ok} bare={bare_generic}")
PY
)
case "$fm_check" in
  *"name=True bash=True read=True keyword=True bare=False"*)
    pass "frontmatter: name=codex-config, allowed-tools has Bash + Read, profile/config keyword present" ;;
  *)
    fail "frontmatter check failed: $fm_check" ;;
esac

# ── (b) Read-only consumer invariants (no Codex / no mkdir) ──────
for forbidden in 'codex-call' 'codex exec' 'mkdir'; do
  cnt=$(grep -c "$forbidden" "$CONFIG_SKILL")
  assert_eq "0" "$cnt" "read-only invariant: SKILL body has zero '$forbidden'"
done

# ── (c) read-only consumer category prose ───────────────────────
rc=$(grep -c 'read-only consumer' "$CONFIG_SKILL")
[ "$rc" -ge 1 ] && pass "SKILL declares read-only consumer category (n=$rc)" \
  || fail "SKILL missing 'read-only consumer' category marker"

# ── (d) v0.1 schema: 4 fields + 4 defaults ──────────────────────
for field in model effort max_time focus_default auth api_key_helper; do
  cnt=$(grep -c "$field" "$CONFIG_SKILL")
  [ "$cnt" -ge 1 ] && pass "schema field documented: $field (n=$cnt)" \
    || fail "schema field missing: $field"
done
for dflt in 'gpt-5.6-sol' 'xhigh' '600'; do
  cnt=$(grep -c "$dflt" "$CONFIG_SKILL")
  [ "$cnt" -ge 1 ] && pass "hardcoded default documented: $dflt (n=$cnt)" \
    || fail "hardcoded default missing: $dflt"
done

# ── (e) focus_default scoped to adversarial-review only ─────────
if grep -q 'adversarial-review only' "$CONFIG_SKILL"; then
  pass "focus_default scoped to adversarial-review only"
else
  fail "focus_default applicability note missing"
fi

# ── (f) output format markers ───────────────────────────────────
if grep -q 'field | resolved value | source' "$CONFIG_SKILL"; then
  pass "output table column header documented"
else
  fail "output table column header missing"
fi
for marker in '(default)' 'Global profile:' 'Project profile:'; do
  cnt=$(grep -c -- "$marker" "$CONFIG_SKILL")
  [ "$cnt" -ge 1 ] && pass "output marker present: $marker (n=$cnt)" \
    || fail "output marker missing: $marker"
done

# (PyYAML-absence is checked against the EXTRACTED resolver code below — the
#  prose deliberately mentions `import yaml` to explain it is NOT used, so
#  scanning the whole SKILL.md would false-positive.)

# ══════════════════════════════════════════════════════════════════
# Behavioral section — run the SKILL's own Step 4 block (the shared
# resolver, #18) against profile states using a fake HOME + fake cwd.
# ══════════════════════════════════════════════════════════════════

RESOLVER_PY="$REPO_ROOT/plugins/codex-pro/references/resolve_profile.py"
assert_file "$RESOLVER_PY" "shared profile resolver exists"
STEP4=$(python3 - "$CONFIG_SKILL" <<'PY'
import re, sys
content = open(sys.argv[1]).read()
sec = re.search(r"## Step 4: Run the shared resolver\n(.*?)\n## Step 5", content, re.DOTALL)
blocks = re.findall(r"```bash\n(.*?)\n```", sec.group(1), re.DOTALL) if sec else []
print(blocks[0] if len(blocks) == 1 else "")
PY
)
if [ -n "$STEP4" ]; then
  pass "behavioral: extracted the Step 4 block from SKILL.md"
else
  fail "behavioral: could not extract the Step 4 block from SKILL.md"
fi
case "$STEP4" in
  *resolve_profile.py*"--format table"*) pass "Step 4 runs the shared resolver and holds no parser of its own (#18)" ;;
  *) fail "Step 4 runs the shared resolver and holds no parser of its own (#18)" ;;
esac

yz=$(grep -c 'yaml.safe_load\|import yaml' "$RESOLVER_PY")
assert_eq "0" "$yz" "resolver code does not depend on PyYAML (import yaml absent)"
wz=$(grep -cE "open\([^)]*['\"][wa]b?['\"]|os\.(remove|unlink|mkdir|makedirs|rename|system)|subprocess" "$RESOLVER_PY")
assert_eq "0" "$wz" "resolver writes no file and runs no command"

# five skills call the one resolver; none carries the old inline parser
for sk in codex-review codex-rescue codex-adversarial-review codex-visual-xval codex-config; do
  f="$REPO_ROOT/plugins/codex-pro/skills/$sk/SKILL.md"
  if grep -q 'references/resolve_profile.py' "$f" && ! grep -q 'def parse' "$f"; then
    pass "$sk resolves the profile through the shared resolver"
  else
    fail "$sk resolves the profile through the shared resolver"
  fi
done

# run_resolver <global_yaml_or_empty> <project_yaml_or_empty> [subdir] -> sets RESOLVER_OUT, RESOLVER_RC
# The project fixture is a repository root (it holds .git); [subdir] runs from below it.
run_resolver() {
  local global_yaml="$1" project_yaml="$2" sub="${3:-}"
  local th tp
  th=$(mktemp -d); tp=$(mktemp -d)
  mkdir -p "$tp/.git" "$tp/$sub"
  if [ -n "$global_yaml" ]; then
    mkdir -p "$th/.codex-pro"; printf '%s' "$global_yaml" > "$th/.codex-pro/profile.yaml"
  fi
  if [ -n "$project_yaml" ]; then
    mkdir -p "$tp/.codex-pro"; printf '%s' "$project_yaml" > "$tp/.codex-pro/profile.yaml"
  fi
  RESOLVER_RC=0
  RESOLVER_OUT=$(cd "$tp/$sub" && HOME="$th" SKILL_DIR="$(dirname "$CONFIG_SKILL")" bash -c "$STEP4" 2>&1) || RESOLVER_RC=$?
  rm -rf "$th" "$tp"
}
# must_resolve <the same arguments>: for profiles that are fine. When the resolver fails, what it printed is shown here and
# does not count in the checks.
must_resolve() {
  run_resolver "$@"
  [ "$RESOLVER_RC" -ne 0 ] || return 0
  printf '    the resolver printed: %s\n' "$RESOLVER_OUT"
  RESOLVER_OUT="(the resolver ended with exit $RESOLVER_RC)"
}

# ── Scenario 1: no profile → all defaults + both "does not exist" ──
must_resolve "" ""
grep -qE '^\| model +\| gpt-5.6-sol +\| \(default\) +\|' <<<"$RESOLVER_OUT" \
  && pass "no-profile: model=gpt-5.6-sol (default)" || fail "no-profile: model row wrong: $RESOLVER_OUT"
grep -qE '^\| max_time +\| 600 +\| \(default\) +\|' <<<"$RESOLVER_OUT" \
  && pass "no-profile: max_time=600 (default)" || fail "no-profile: max_time row wrong"
grep -qE '^\| auth +\| chatgpt +\| \(default\) +\|' <<<"$RESOLVER_OUT" \
  && pass "no-profile: auth=chatgpt (default) (#35)" || fail "no-profile: auth row wrong"
grep -q 'Global profile:  ~/.codex-pro/profile.yaml (does not exist)' <<<"$RESOLVER_OUT" \
  && pass "no-profile: global file reported as not existing" || fail "no-profile: global existence wrong"
grep -q 'Project profile: .codex-pro/profile.yaml (does not exist; looked from the working directory up to ' <<<"$RESOLVER_OUT" \
  && pass "no-profile: project line says where it looked (#19)" || fail "no-profile: project existence wrong"

# ── Scenario 2: global-only {model: gpt-5.0} → model=global, rest default ──
must_resolve $'model: gpt-5.0\n' ""
grep -qE '^\| model +\| gpt-5.0 +\| global +\|' <<<"$RESOLVER_OUT" \
  && pass "global-only: model=gpt-5.0 source=global" || fail "global-only: model row wrong: $RESOLVER_OUT"
grep -qE '^\| effort +\| xhigh +\| \(default\) +\|' <<<"$RESOLVER_OUT" \
  && pass "global-only: effort still default" || fail "global-only: effort row wrong"

# ── Scenario 3: project-only {max_time: 1200} → max_time=project, rest default ──
must_resolve "" $'max_time: 1200\n'
grep -qE '^\| max_time +\| 1200 +\| project +\|' <<<"$RESOLVER_OUT" \
  && pass "project-only: max_time=1200 source=project" || fail "project-only: max_time row wrong: $RESOLVER_OUT"
grep -qE '^\| model +\| gpt-5.6-sol +\| \(default\) +\|' <<<"$RESOLVER_OUT" \
  && pass "project-only: model still default" || fail "project-only: model row wrong"

# ── Scenario 4: mixed (global model + project max_time) ──
must_resolve $'model: gpt-5.0\n' $'max_time: 900\n'
grep -qE '^\| model +\| gpt-5.0 +\| global +\|' <<<"$RESOLVER_OUT" \
  && pass "mixed: model from global" || fail "mixed: model row wrong: $RESOLVER_OUT"
grep -qE '^\| max_time +\| 900 +\| project +\|' <<<"$RESOLVER_OUT" \
  && pass "mixed: max_time from project" || fail "mixed: max_time row wrong"

# ── Scenario 5: project overrides global for same field ──
must_resolve $'model: gpt-5.0\n' $'model: gpt-4.5\n'
grep -qE '^\| model +\| gpt-4.5 +\| project +\|' <<<"$RESOLVER_OUT" \
  && pass "override: project model wins over global" || fail "override: model row wrong: $RESOLVER_OUT"
rowcount=$(echo "$RESOLVER_OUT" | grep -cE '^\| (model|effort|max_time|focus_default|auth|api_key_helper) ')
assert_eq "6" "$rowcount" "exactly 6 schema rows emitted"

# ── Scenario 6 (#19): the project profile is found from a subdirectory ──
must_resolve "" $'max_time: 1200\n' "plugins/inner"
grep -qE '^\| max_time +\| 1200 +\| project +\|' <<<"$RESOLVER_OUT" \
  && pass "subdirectory: the profile at the repository root applies (#19)" || fail "subdirectory: max_time row wrong: $RESOLVER_OUT"
grep -q 'Project profile: ../../.codex-pro/profile.yaml (exists)' <<<"$RESOLVER_OUT" \
  && pass "subdirectory: the file that was found is printed" || fail "subdirectory: found file not printed: $RESOLVER_OUT"

# ── Scenario 7 (#18): strict parsing stops, names layer, file and line ──
strict() {   # strict <label> <project yaml> <expected text>
  run_resolver "" "$2"
  if [ "$RESOLVER_RC" -eq 3 ] && grep -q 'error=profile_invalid layer=project file=.codex-pro/profile.yaml' <<<"$RESOLVER_OUT" \
     && grep -qF -- "$3" <<<"$RESOLVER_OUT" && ! grep -q '^| model' <<<"$RESOLVER_OUT"; then
    pass "strict: $1 is refused with file and line, and no table is printed"
  else
    fail "strict: $1 (rc=$RESOLVER_RC): $RESOLVER_OUT"
  fi
}
strict "a quoted value" $'model: "fake-model-a"\n' "line=1"
strict "a comment after a value" $'# ok\nmodel: fake-model-a # pinned\n' "line=2"
strict "an unknown key" $'model: fake-model-a\nfuture_field: foo\n' "line=2"
strict "a key set twice" $'model: fake-model-a\nmodel: fake-model-b\n' "line=2"
strict "a non-integer max_time" $'max_time: abc\n' "line=1"
strict "a zero max_time" $'max_time: 0\n' "line=1"
strict "a value holding a separator" $'effort: high|low\n' "line=1"
strict "an indented line" $'  model: fake-model-a\n' "line=1"
strict "a line that is not key: value" $'this is not valid: : yaml\n' "line=1"
strict "an unknown auth value" $'model: fake-model-a\nauth: apikey\n' "line=2"
run_resolver $'max_time: abc\n' ""
case "$RESOLVER_OUT" in
  *"layer=global file=~/.codex-pro/profile.yaml line=1"*) pass "strict: a bad global profile is named as the global layer" ;;
  *) fail "strict: a bad global profile is named as the global layer: $RESOLVER_OUT" ;;
esac
must_resolve "" $'\n# a comment\n\nmodel: fake-model-a\nfocus_default:\n'
grep -qE '^\| model +\| fake-model-a +\| project +\|' <<<"$RESOLVER_OUT" \
  && pass "strict: blank lines, whole-line comments and an empty focus_default are accepted" \
  || fail "strict: valid file refused: $RESOLVER_OUT"

# ── Scenario 8 (#35): auth is global-only and never switches by itself ──
must_resolve $'auth: api-key\napi_key_helper: print-my-key --quiet\n' ""
grep -qE '^\| auth +\| api-key +\| global +\|' <<<"$RESOLVER_OUT" \
  && pass "auth: api-key in the global profile is the route" || fail "auth: global route wrong: $RESOLVER_OUT"
must_resolve "" $'auth: api-key\n'
grep -qE '^\| auth +\| chatgpt +\| \(default\) +\|' <<<"$RESOLVER_OUT" \
  && pass "auth: a project profile cannot select the route" || fail "auth: project route was used: $RESOLVER_OUT"
grep -q '^Notice: `auth` in the project profile' <<<"$RESOLVER_OUT" \
  && pass "auth: the ignored project setting is said in one line" || fail "auth: no notice: $RESOLVER_OUT"
th=$(mktemp -d); tp=$(mktemp -d)
env_rc=0
env_out=$(cd "$tp" && HOME="$th" OPENAI_API_KEY=made-up-key-value CODEX_API_KEY=made-up-key-value python3 "$RESOLVER_PY" --format json 2>&1) || env_rc=$?
rm -rf "$th" "$tp"
case "$env_rc $env_out" in
  *made-up-key-value*) fail "auth: an exported key is never printed" ;;
  "0 "*'"auth": "chatgpt"'*) pass "auth: an exported key neither selects the route nor is printed" ;;
  *) fail "auth: unexpected output with an exported key: exit $env_rc, $env_out" ;;
esac

# ── Scenario 9: outside a repository only the working directory is looked at ──
th=$(mktemp -d); tp=$(mktemp -d); mkdir -p "$tp/.codex-pro" "$tp/child"
printf 'model: fake-model-a\n' > "$tp/.codex-pro/profile.yaml"
out=$(cd "$tp/child" && HOME="$th" python3 "$RESOLVER_PY" --format lines 2>&1) && out=$(head -1 <<<"$out") || out="the resolver failed: $out"
rm -rf "$th" "$tp"
assert_eq "gpt-5.6-sol" "$out" "outside a repository a profile in a parent directory is not taken"

# ── Scenario 10: the home directory as working directory is one layer, the global one ──
th=$(mktemp -d); mkdir -p "$th/.codex-pro"; printf 'model: fake-model-a\n' > "$th/.codex-pro/profile.yaml"
out=$(cd "$th" && HOME="$th" python3 "$RESOLVER_PY" --format lines 2>&1) && out=$(sed -n 6p <<<"$out") || out="the resolver failed: $out"
rm -rf "$th"
assert_eq "global" "$out" "the global profile is not counted a second time as the project layer"

report_summary "config"
