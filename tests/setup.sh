#!/usr/bin/env bash
# tests/setup.sh — Layer 2: behavioral simulation of the setup skill's
# checks (OAuth token / bundled producer runtime / plugin manifest self-check /
# visual-xval prerequisites) in isolated environments, plus the read-only
# discipline verification. The runtime, manifest and visual-xval checks run the
# code blocks of the skill itself, taken from SKILL.md, not a copy of them.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/assert.sh"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/isolate.sh"

if ! SETUP_TMP_PARENT=$(cd "${TMPDIR:-/tmp}" 2>/dev/null && pwd -P) \
    || [ -z "$SETUP_TMP_PARENT" ] || [ "$SETUP_TMP_PARENT" = "/" ]; then
  echo "FATAL: setup tests require a non-root temporary parent directory" >&2
  exit 2
fi
SETUP_TEST_ROOT=""

setup_test_root_is_safe() {
  local candidate="$1" parent base
  [ -n "$candidate" ] || return 1
  parent=$(cd "$(dirname "$candidate")" 2>/dev/null && pwd -P) || return 1
  base=$(basename "$candidate")
  [ "$parent" = "$SETUP_TMP_PARENT" ] || return 1
  case "$base" in
    codex-setup-tests.*) return 0 ;;
    *) return 1 ;;
  esac
}

cleanup_setup_test_root() {
  local candidate="${SETUP_TEST_ROOT:-}"
  [ -n "$candidate" ] || return 0
  if ! setup_test_root_is_safe "$candidate"; then
    printf 'FATAL: refusing unsafe setup test cleanup path: %s\n' "$candidate" >&2
    return 1
  fi
  if [ -e "$candidate" ]; then
    rm -rf -- "$candidate"
  fi
  SETUP_TEST_ROOT=""
}

if ! SETUP_TEST_ROOT=$(mktemp -d "$SETUP_TMP_PARENT/codex-setup-tests.XXXXXX") \
    || [ -z "$SETUP_TEST_ROOT" ] || [ ! -d "$SETUP_TEST_ROOT" ] \
    || ! setup_test_root_is_safe "$SETUP_TEST_ROOT"; then
  echo "FATAL: could not create a safe isolated setup test root" >&2
  exit 2
fi
trap cleanup_setup_test_root EXIT
trap 'exit 130' HUP INT TERM

# ── Check 1: OAuth token state ───────────────────────────────────
# Re-implements the body of the SKILL Check 1 so we can drive it under
# isolation. Stays semantically identical to plugins/codex-pro/skills/codex-setup/SKILL.md.
oauth_check() {
  if [ -r "$HOME/.codex/auth.json" ]; then
    local mode
    mode=$(stat -c '%a' "$HOME/.codex/auth.json" 2>/dev/null \
        || stat -f '%OLp' "$HOME/.codex/auth.json" 2>/dev/null)
    echo "readable mode=$mode"
  elif [ -e "$HOME/.codex/auth.json" ]; then
    echo "exists_but_not_readable"
  else
    echo "missing"
  fi
}

# skill_block <SKILL.md> <heading> <n> — the n-th fenced bash block (1-based)
# under the given heading line, up to the next heading of the same or a higher level.
# tests/lib/md_fences.py reads the fences the way CommonMark does: a fence of four or
# more backticks or of tildes, and a heading-like line inside a block, are handled (#53).
MD_FENCES="$SCRIPT_DIR/lib/md_fences.py"
INLINE_PYTHON="$SCRIPT_DIR/lib/inline_python.py"
skill_block() {
  python3 -I -B "$MD_FENCES" block "$1" "$2" bash "$3"
}
skill_block_count() {
  python3 -I -B "$MD_FENCES" count "$1" "$2" bash
}

# ── Codex-only runtime resolver check ───────────────────────────
# codex_runtime_check <skill dir> — Check 2 of the generated $codex-setup skill, taken from its SKILL.md.
codex_check2_block="$SETUP_TEST_ROOT/codex-check2.sh"
skill_block "$REPO_ROOT/skills/codex-setup/SKILL.md" "### Check 2: Codex producer runtime" 1 >"$codex_check2_block"
codex_runtime_check() {
  SKILL_DIR="$1" /bin/bash "$codex_check2_block" </dev/null 2>&1
}

# Export the function so that it survives into subshell wrappers
export -f oauth_check

# ── Tests ────────────────────────────────────────────────────────

# OAuth missing → "missing"
out=$(with_empty_home bash -c 'oauth_check')
assert_eq "missing" "$out" "OAuth check reports 'missing' under HOME=/nonexistent"

# OAuth present with mode 600
fake_home="$SETUP_TEST_ROOT/fake-home"
mkdir -p "$fake_home/.codex"
printf '{"fake":"token"}\n' > "$fake_home/.codex/auth.json"
chmod 600 "$fake_home/.codex/auth.json"
out=$(HOME="$fake_home" bash -c 'oauth_check')
assert_contains "$out" "readable mode=600" "OAuth check reports readable mode=600 for fake token"

# The same through the shipped block, not the copy above: the mode is the whole answer, on macOS and on Linux (#60).
# spectra-scenario: setup / The mode is reported alone / GNU and BSD stat
oauth_block=$(skill_block "$REPO_ROOT/plugins/codex-pro/skills/codex-setup/SKILL.md" "### Check 1: OAuth token" 1)
for oauth_mode in 600 644; do
  chmod "$oauth_mode" "$fake_home/.codex/auth.json"
  out=$(HOME="$fake_home" bash -c "$oauth_block" 2>&1)
  assert_eq "readable mode=$oauth_mode" "$out" "the shipped OAuth check prints only the mode of a $oauth_mode token file"
done
chmod 600 "$fake_home/.codex/auth.json"

# ── Check 2 of the Claude Code skill: the bundled runtime (#15) ──
# The block is taken from the source SKILL.md and run against fixture plugins.
source_setup="$REPO_ROOT/plugins/codex-pro/skills/codex-setup/SKILL.md"
claude_block="$SETUP_TEST_ROOT/claude-check2.sh"
skill_block "$source_setup" "### Check 2: Codex producer runtime" 1 >"$claude_block"
if [ -s "$claude_block" ] && bash -n "$claude_block" 2>/dev/null; then
  pass "source setup Check 2 holds one runnable bash block"
else
  fail "source setup Check 2 holds one runnable bash block"
fi
claude_root="$SETUP_TEST_ROOT/claude plugin"
mkdir -p "$claude_root/skills/codex-setup" "$claude_root/runtime" "$claude_root/.claude-plugin" "$SETUP_TEST_ROOT/claude-path"
claude_root=$(cd "$claude_root" && pwd -P)
printf '{"name":"codex-pro"}\n' >"$claude_root/.claude-plugin/plugin.json"
: >"$claude_root/skills/codex-setup/SKILL.md"
cat >"$SETUP_TEST_ROOT/claude-path/codex-call" <<'STUB'
#!/usr/bin/env bash
printf invoked >"$PATH_STUB_MARKER"
STUB
chmod +x "$SETUP_TEST_ROOT/claude-path/codex-call"
claude_marker="$SETUP_TEST_ROOT/claude-path-invoked"
run_claude_check2() {
  SKILL_DIR="$claude_root/skills/codex-setup" PATH_STUB_MARKER="$claude_marker" \
    PATH="$SETUP_TEST_ROOT/claude-path:/usr/bin:/bin" bash "$claude_block" 2>&1
}
cat >"$claude_root/runtime/codex-pro-call" <<'STUB'
#!/usr/bin/env bash
if [ "${1:-}" = "--check" ]; then
  printf 'ok runtime=%s sha256=fixture swift=fixture\n' "$0"
  exit 0
fi
exit 99
STUB
chmod +x "$claude_root/runtime/codex-pro-call"
out=$(run_claude_check2)
assert_contains "$out" "bundled path=$claude_root/runtime/codex-pro-call ok runtime=" "Claude setup uses the plugin's own runtime/codex-pro-call"
assert_no_file "$claude_marker" "Claude setup does not run a codex-call from PATH when the bundled runtime is present"

printf '#!/usr/bin/env bash\nprintf "error=hash_mismatch expected=a actual=b\\n"\nexit 2\n' >"$claude_root/runtime/codex-pro-call"
out=$(run_claude_check2)
assert_contains "$out" "package corruption source=bundled error=hash_mismatch" "Claude setup reports a hash mismatch as package corruption"

printf '#!/usr/bin/env bash\nprintf "error=swift_missing\\n"\nexit 2\n' >"$claude_root/runtime/codex-pro-call"
out=$(run_claude_check2)
assert_contains "$out" "unavailable source=bundled error=swift_missing" "Claude setup reports missing Swift as producer unavailable"

rm -f "$claude_root/runtime/codex-pro-call"
out=$(run_claude_check2)
assert_contains "$out" "package corruption path=$claude_root/runtime/codex-pro-call error=wrapper_missing_or_not_executable" \
  "a Claude plugin with a manifest and no wrapper fails closed"
assert_no_file "$claude_marker" "a corrupt Claude plugin does not fall back to a codex-call on PATH"

ln -s "$SETUP_TEST_ROOT/claude-path/codex-call" "$claude_root/runtime/codex-pro-call"
out=$(run_claude_check2)
assert_contains "$out" "package corruption" "a wrapper that is a symbolic link is not accepted"
assert_no_file "$claude_marker" "a symbolic-link wrapper is not run"
rm -f "$claude_root/runtime/codex-pro-call"

rm -f "$claude_root/.claude-plugin/plugin.json"
# A copy without a manifest that has an executable wrapper of its own is not a legacy mirror.
printf '#!/usr/bin/env bash\nprintf "error=hash_mismatch expected=a actual=b\\n"\nexit 2\n' >"$claude_root/runtime/codex-pro-call"
chmod +x "$claude_root/runtime/codex-pro-call"
out=$(run_claude_check2)
assert_eq "package corruption source=bundled error=hash_mismatch expected=a actual=b" "$out" \
  "without a manifest, a wrapper that fails its integrity check is package corruption and PATH is not used"
chmod 644 "$claude_root/runtime/codex-pro-call"
assert_eq "legacy PATH fallback path=$SETUP_TEST_ROOT/claude-path/codex-call" "$(run_claude_check2)" \
  "without a manifest, a wrapper that may not be executed is no wrapper of its own, and PATH may be used"
rm -f "$claude_root/runtime/codex-pro-call"
out=$(run_claude_check2)
assert_contains "$out" "legacy PATH fallback path=$SETUP_TEST_ROOT/claude-path/codex-call" \
  "only a copy without a plugin manifest may use a codex-call from PATH"
out=$(SKILL_DIR="$claude_root/skills/codex-setup" PATH="/usr/bin:/bin" bash "$claude_block" 2>&1)
assert_contains "$out" "unavailable error=runtime_unavailable" "no bundled runtime and nothing on PATH is unavailable"

# Without its own directory the check cannot tell which copy it is, so it uses nothing from PATH (#84).
# spectra-scenario: setup / The skill's own directory cannot be found
mkdir -p "$SETUP_TEST_ROOT/not a skill"
for version in claude codex; do
  check2_block="$SETUP_TEST_ROOT/$version-check2.sh"
  for wrong_dir in "" "$SETUP_TEST_ROOT/no such directory" "$SETUP_TEST_ROOT/not a skill"; do
    out=$(cd "$SETUP_TEST_ROOT" && SKILL_DIR="$wrong_dir" PATH_STUB_MARKER="$claude_marker" \
      PATH="$SETUP_TEST_ROOT/claude-path:/usr/bin:/bin" bash "$check2_block" </dev/null 2>&1)
    assert_eq "skill directory not found path=$wrong_dir" "$out" \
      "the $version version uses no codex-call from PATH when its own directory is '${wrong_dir##*/}'"
  done
  out=$(env -u SKILL_DIR PATH="$SETUP_TEST_ROOT/claude-path:/usr/bin:/bin" bash "$check2_block" </dev/null 2>&1)
  assert_eq "skill directory not found path=" "$out" "the $version version says so when SKILL_DIR is not set"
  assert_no_file "$claude_marker" "the $version version runs no codex-call without its own directory"
done
for setup_skill in "$source_setup" "$REPO_ROOT/skills/codex-setup/SKILL.md"; do
  grep -qF -- '| `skill directory not found path=...` | ✗ |' "$setup_skill" \
    && pass "the table of ${setup_skill#"$REPO_ROOT"/} has a row for a directory that is not found" \
    || fail "the table of ${setup_skill#"$REPO_ROOT"/} has a row for a directory that is not found"
done

# ── Check 4: visual-xval prerequisites (#25) ────────────────────
vx_block="$SETUP_TEST_ROOT/vx-check.sh"
vx_image_block="$SETUP_TEST_ROOT/vx-image.sh"
skill_block "$source_setup" "### Check 4: visual-xval 前置需求" 1 >"$vx_block"
skill_block "$source_setup" "### Check 4: visual-xval 前置需求" 2 >"$vx_image_block"
if [ -s "$vx_block" ] && bash -n "$vx_block" 2>/dev/null && [ -s "$vx_image_block" ] && bash -n "$vx_image_block" 2>/dev/null; then
  pass "source setup Check 4 holds two runnable bash blocks"
else
  fail "source setup Check 4 holds two runnable bash blocks"
fi
vx_bin="$SETUP_TEST_ROOT/vx-bin"
vx_home="$SETUP_TEST_ROOT/vx-home"
mkdir -p "$vx_bin" "$vx_home"
# fake_python <version> — a python3 that prints the version the block asks for.
fake_python() {
  printf '#!/bin/sh\necho "%s"\n' "$1" >"$vx_bin/python3"
  chmod +x "$vx_bin/python3"
}
run_vx() { HOME="$vx_home" PATH="$vx_bin" /bin/bash "$vx_block" 2>&1; }

fake_python 3.9
out=$(run_vx)
assert_contains "$out" "python old version=3.9" "python3 3.9 is reported as too old for visual-xval"
assert_contains "$out" "sips missing" "a PATH without sips is reported"
assert_contains "$out" "sam not_installed" "a home without the SAM environment reports it as not installed"
fake_python 3.10
out=$(run_vx)
assert_contains "$out" "python ok version=3.10" "python3 3.10 is accepted (not read as 3.1)"
fake_python 3.13
out=$(run_vx)
assert_contains "$out" "python ok version=3.13" "python3 3.13 is accepted"
fake_python 2.7
out=$(run_vx)
assert_contains "$out" "python old version=2.7" "python 2.7 is reported as too old"
rm -f "$vx_bin/python3"
out=$(run_vx)
assert_contains "$out" "python missing" "a PATH without python3 is reported"
printf '#!/bin/sh\necho "shim: selected version is not installed" >&2\nexit 1\n' >"$vx_bin/python3"
chmod +x "$vx_bin/python3"
out=$(run_vx)
assert_contains "$out" "python missing" "Check 4 also reports a python3 shim that cannot run"
rm -f "$vx_bin/python3"

printf '#!/bin/sh\nexit 0\n' >"$vx_bin/sips"; chmod +x "$vx_bin/sips"
out=$(run_vx)
if [ -r "/System/Library/ColorSync/Profiles/sRGB Profile.icc" ]; then
  assert_contains "$out" "sips ok" "sips with the system sRGB profile is ok"
else
  assert_contains "$out" "sips no_srgb_profile" "sips without the system sRGB profile is reported"
fi

mkdir -p "$vx_home/.codex-pro/sam-env/bin"
printf '#!/bin/sh\nprintf loaded >"%s"\n' "$SETUP_TEST_ROOT/sam-loaded" >"$vx_home/.codex-pro/sam-env/bin/python"
chmod +x "$vx_home/.codex-pro/sam-env/bin/python"
out=$(run_vx)
assert_contains "$out" "sam installed" "an existing SAM environment is reported as installed"
assert_no_file "$SETUP_TEST_ROOT/sam-loaded" "the SAM check does not run the SAM interpreter"

# --image is asked of the program itself, and only for a codex-call from PATH.
printf '#!/bin/sh\necho "  --image FILE   attach an image"\n' >"$vx_bin/codex-call"; chmod +x "$vx_bin/codex-call"
out=$(PATH="$vx_bin:/usr/bin:/bin" bash "$vx_image_block" 2>&1)
assert_eq "image ok" "$out" "a PATH codex-call whose help lists --image is ok"
printf '#!/bin/sh\necho "usage: codex-call --output FILE"\n' >"$vx_bin/codex-call"
out=$(PATH="$vx_bin:/usr/bin:/bin" bash "$vx_image_block" 2>&1)
assert_eq "image unsupported" "$out" "a PATH codex-call without --image is reported as unsupported"
printf '#!/bin/sh\necho "--image is not known" >&2\n' >"$vx_bin/codex-call"
out=$(PATH="$vx_bin:/usr/bin:/bin" bash "$vx_image_block" 2>&1)
assert_eq "image unsupported" "$out" "an error text that names --image does not count as help"
# spectra-scenario: setup / The legacy PATH probe fails
printf '#!/bin/sh\necho "license not accepted" >&2\nexit 69\n' >"$vx_bin/codex-call"
out=$(PATH="$vx_bin:/usr/bin:/bin" bash "$vx_image_block" 2>&1)
assert_eq "image help_failed exit=69" "$out" "a failed PATH capability probe reports its exit status (#67)"

# ── Check 3 of the Claude Code skill: where the manifest is read (#53) ──
# Claude Code replaces only the exact text ${CLAUDE_PLUGIN_ROOT} (braces with the
# name and nothing else inside) when it loads a skill. A form with a default
# value, such as ${CLAUDE_PLUGIN_ROOT:-...}, and the form without braces are left
# as they are, and the shell that runs the block has no such variable: the first
# always gives its default, the second gives an empty text and the path starts at
# the root of the file system. The blocks are taken from the source SKILL.md, the
# text is replaced the way Claude Code does it, and the result runs with the
# variable unset, from a project that holds a manifest of its own.
check3_heading="### Check 3: Plugin manifest self-check"

# check3_problems <SKILL.md> — one line per problem in every bash block of
# Check 3 and in the rest of that section; prints nothing when all is well.
check3_problems() {
  local file="$1" count i block section inline status
  count=$(skill_block_count "$file" "$check3_heading" 2>/dev/null) || count=""
  case "$count" in
    ''|*[!0-9]*) echo "Check 3 section not found"; return ;;
    0) echo "Check 3 holds no bash block"; return ;;
  esac
  block="$SETUP_TEST_ROOT/check3-scan.sh"
  for ((i = 1; i <= count; i++)); do
    skill_block "$file" "$check3_heading" "$i" >"$block" 2>/dev/null
    if ! [ -s "$block" ] || ! bash -n "$block" 2>/dev/null; then
      echo "bash block $i is empty or not valid bash"
    fi
  done
  section="$SETUP_TEST_ROOT/check3-section.md"
  if ! python3 -I -B "$MD_FENCES" section "$file" "$check3_heading" >"$section"; then
    echo "the section could not be read"; return
  fi
  inline=$(python3 -I -B "$INLINE_PYTHON" "$section" 2>&1); status=$?
  case "$status" in
    0) ;;
    1) echo "python3 without -I -B: ${inline##*check3-section.md:}" ;;
    *) echo "the scan for inline Python did not run: $inline" ;;
  esac
  # The name in any other form: with :- or another operator, without braces, read from the environment.
  inline=$(sed 's/\${CLAUDE_PLUGIN_ROOT}//g' "$section" | /usr/bin/grep 'CLAUDE_PLUGIN_ROOT')
  [ -z "$inline" ] || echo "a form of \${CLAUDE_PLUGIN_ROOT} that is left unreplaced: $inline"
}

# prose_plugin_root_count <SKILL.md> — how often the variable is written outside
# fenced code blocks. Prints "unreadable" when the prose cannot be read, which is
# not the same as none.
prose_plugin_root_count() {
  local prose
  prose=$(python3 -I -B "$MD_FENCES" prose "$1") && [ -n "$prose" ] || { echo unreadable; return; }
  python3 -I -B -c 'import sys; print(sys.stdin.read().count("${CLAUDE_PLUGIN_ROOT"))' <<<"$prose"
}

check3_count=$(skill_block_count "$source_setup" "$check3_heading")
problems=$(check3_problems "$source_setup")
if [ -z "$problems" ]; then
  pass "every bash block of source setup Check 3 ($check3_count) is valid bash, its inline Python has -I -B, and Check 3 uses \${CLAUDE_PLUGIN_ROOT} only in the exact form"
else
  fail "every bash block of source setup Check 3 is valid bash, its inline Python has -I -B, and Check 3 uses \${CLAUDE_PLUGIN_ROOT} only in the exact form ($(printf '%s' "$problems" | tr '\n' ';'))"
fi
check3_block="$SETUP_TEST_ROOT/claude-check3.sh"
skill_block "$source_setup" "$check3_heading" 1 >"$check3_block"
assert_contains "$(cat "$check3_block")" 'plugin_root="${CLAUDE_PLUGIN_ROOT}"' "source setup Check 3 takes the plugin root from \${CLAUDE_PLUGIN_ROOT}"
# The manifest is UTF-8 and the plugin may lie in a folder with any name, whatever the locale is, and
# -I ignores PYTHONUTF8. A machine need not have a locale with another encoding, so the block itself is checked.
assert_contains "$(cat "$check3_block")" 'python3 -I -B -X utf8 - "$manifest"' "source setup Check 3 reads the manifest and prints its path as UTF-8 in any locale"

# The scan reads every block, not only the first: a second block with an old form
# of the variable or with Python that reads the project's modules is reported, and
# for that reason, not for another one.
check3_mutant="$SETUP_TEST_ROOT/check3-mutant.md"
check3_mutate() {
  python3 -I -B - "$source_setup" "$1" "$check3_heading" >"$check3_mutant" <<'PY_MUTATE'
import sys
text = open(sys.argv[1], encoding="utf-8").read()
heading = sys.argv[3] + "\n"
insert = {
    "second": "```bash\nplugin_root=\"${CLAUDE_PLUGIN_ROOT:-$(pwd)}\"\necho \"$plugin_root\"\n```\n\n",
    "fourticks": "````bash\n# a heading-like comment\nplugin_root=\"$CLAUDE_PLUGIN_ROOT\"\n````\n\n",
    "environment": "```bash\nplugin_root=$(printenv CLAUDE_PLUGIN_ROOT || pwd)\n```\n\n",
    "python": "```bash\npython3 - <<'PY'\nprint(1)\nPY\n```\n\n",
    "python-no-dash": "```bash\npython3 <<'PY'\nprint(1)\nPY\n```\n\n",
    "python-redirect": "```bash\npython3 2>/dev/null <<'PY'\nprint(1)\nPY\n```\n\n",
    "python-late-flags": "```bash\npython3 - -I -B <<'PY'\nprint(1)\nPY\n```\n\n",
    "python-second-call": "```bash\npython3 -I -B -c 'print(1)' && python3 -c 'import json'\n```\n\n",
    "python-version": "```bash\npython3.12 - <<'PY'\nprint(1)\nPY\n```\n\n",
    "python-sh": "```sh\npython3 - <<'PY'\nprint(1)\nPY\n```\n\n",
    "python-quoted-dash": "```bash\npython3 \"-\" <<'PY'\nprint(1)\nPY\n```\n\n",
    "python-variable-flags": "```bash\npython3 $flags -c 'print(1)'\n```\n\n",
    "python-looked-up": "```bash\n\"$(command -v python3)\" -c 'print(1)'\n```\n\n",
    "python-backticks": "```bash\nout=`cat x.py | python3`\n```\n\n",
}[sys.argv[2]]
# Put the extra block after the first block of the section.
start = text.index(heading)
first_close = text.index("\n```\n", text.index("```bash\n", start)) + len("\n```\n")
sys.stdout.write(text[:first_close] + "\n" + insert + text[first_close:])
PY_MUTATE
}
while IFS='|' read -r mutation reason; do
  : >"$check3_mutant"
  check3_mutate "$mutation"
  problems=$(check3_problems "$check3_mutant")
  if [ "$(grep -c . <<<"$problems")" = 1 ] && [[ $problems == "$reason"* ]]; then
    pass "a Check 3 with an extra block ($mutation) is reported, and only for that"
  else
    fail "a Check 3 with an extra block ($mutation) is reported, and only for that (got: '$(tr '\n' ';' <<<"$problems")')"
  fi
done <<'MUTATIONS'
second|a form of ${CLAUDE_PLUGIN_ROOT} that is left unreplaced: plugin_root="${CLAUDE_PLUGIN_ROOT:-
fourticks|a form of ${CLAUDE_PLUGIN_ROOT} that is left unreplaced: plugin_root="$CLAUDE_PLUGIN_ROOT"
environment|a form of ${CLAUDE_PLUGIN_ROOT} that is left unreplaced: plugin_root=$(printenv
python|python3 without -I -B:
python-no-dash|python3 without -I -B:
python-redirect|python3 without -I -B:
python-late-flags|python3 without -I -B:
python-second-call|python3 without -I -B:
python-version|python3 without -I -B:
python-sh|python3 without -I -B:
python-quoted-dash|python3 without -I -B:
python-variable-flags|python3 without -I -B:
python-looked-up|python3 without -I -B:
python-backticks|python3 without -I -B:
MUTATIONS

# Claude Code replaces the variable everywhere in the loaded skill, prose
# included, so outside the fenced code blocks the text would turn into a path
# and the sentence would no longer say anything about the variable.
prose_hits=$(prose_plugin_root_count "$source_setup")
if [ "$prose_hits" = "0" ]; then
  pass "source setup names \${CLAUDE_PLUGIN_ROOT} only inside fenced code blocks"
else
  fail "source setup names \${CLAUDE_PLUGIN_ROOT} only inside fenced code blocks ($prose_hits outside)"
fi
# A fence of four backticks that holds a three-backtick block ends at its own
# closing line, not at the inner one: the prose after it is still prose, even
# when another block follows. A tilde fence is a fence too.
fence_fixture="$SETUP_TEST_ROOT/fences.md"
cat >"$fence_fixture" <<'MD'
# Fixture

````markdown
```bash
echo "${CLAUDE_PLUGIN_ROOT}"
```
````
Prose that names ${CLAUDE_PLUGIN_ROOT} after the outer fence.

```bash
echo "${CLAUDE_PLUGIN_ROOT}"
```
MD
assert_eq "1" "$(prose_plugin_root_count "$fence_fixture")" \
  "the prose scan keeps the text after a four-backtick fence that holds a three-backtick block"
tilde_fixture="$SETUP_TEST_ROOT/tilde-fences.md"
cat >"$tilde_fixture" <<'MD'
# Fixture

~~~bash
echo "${CLAUDE_PLUGIN_ROOT}"
~~~
MD
assert_eq "0" "$(prose_plugin_root_count "$tilde_fixture")" \
  "the prose scan treats a tilde fence as a fence"
# A line that is indented further than a closing fence may be is content of the block.
indent_fixture="$SETUP_TEST_ROOT/indented-fence.md"
cat >"$indent_fixture" <<'MD'
# Fixture

```bash
cat <<'INNER'
    ```
INNER
```
Prose that names ${CLAUDE_PLUGIN_ROOT} after the block.
MD
assert_eq "1" "$(prose_plugin_root_count "$indent_fixture")" \
  "the prose scan does not end a block at a fence line that is indented by four spaces"
assert_eq "unreadable" "$(prose_plugin_root_count "$SETUP_TEST_ROOT/no-such-file.md" 2>/dev/null)" \
  "the prose scan says so when it cannot read the file"

# check3_run <plugin root> [NAME=value] — every bash block of the shipped Check 3 the way Claude Code runs it: the exact form is
# replaced, the shell has no such variable, and the current directory is the caller's.
check3_run() {
  local i root="$1"; shift
  for ((i = 1; i <= check3_count; i++)); do
    skill_block "$source_setup" "$check3_heading" "$i" |
      python3 -I -B -X utf8 -c 'import sys; sys.stdout.write(sys.stdin.read().replace("${CLAUDE_PLUGIN_ROOT}", sys.argv[1]))' "$root" \
        >"$SETUP_TEST_ROOT/claude-check3-loaded.sh"
    env -u CLAUDE_PLUGIN_ROOT "$@" /bin/bash "$SETUP_TEST_ROOT/claude-check3-loaded.sh" 2>&1
  done
}
# spectra-scenario: setup / The current directory holds the manifest of another plugin / the running plugin is codex-pro 9.9.9
check3_plugin="$SETUP_TEST_ROOT/check3 plugin"
check3_project="$SETUP_TEST_ROOT/check3 project"
check3_empty="$SETUP_TEST_ROOT/check3 empty project"
check3_manifest="$check3_plugin/.claude-plugin/plugin.json"
mkdir -p "$check3_plugin/.claude-plugin" "$check3_project/.claude-plugin" "$check3_empty"
printf '{"name":"another-plugin","version":"0.0.1"}\n' >"$check3_project/.claude-plugin/plugin.json"
assert_eq "not_found path=$check3_manifest" "$(cd "$check3_project" && check3_run "$check3_plugin")" \
  "Check 3 reports not_found for a plugin without a manifest, whatever the current directory holds"
broken_manifest_report() {
  printf '{ this is not valid json\n' >"$CLAUDE_PLUGIN_ROOT/.claude-plugin/plugin.json"
  cd "$check3_project" && check3_run "$CLAUDE_PLUGIN_ROOT"
}
out=$(with_fake_plugin_root broken_manifest_report)
assert_contains "$out" "parse_error: line 1 col " "Check 3 reports parse_error with the line for a manifest that is not JSON"
printf '{"name":"codex-pro","version":"9.9.9"}\n' >"$check3_manifest"
# home_snapshot <dir> — one line per entry under <dir>, sorted by path:
# path, type, permission bits, size, mtime in ns, and sha256 or link target. Access time is left
# out (reading changes it); symlinks are not followed.
home_snapshot() {
  python3 - "$1" <<'PY'
import hashlib, json, os, stat, sys

root = sys.argv[1]
entries = []
for current, dirs, files in os.walk(root):
    for name in dirs + files:
        entries.append(os.path.join(current, name))
for path in sorted(entries):
    info = os.lstat(path)
    if stat.S_ISLNK(info.st_mode):
        kind, detail = "link", os.readlink(path)
    elif stat.S_ISDIR(info.st_mode):
        kind, detail = "dir", ""
    elif stat.S_ISREG(info.st_mode):
        with open(path, "rb") as handle:
            kind, detail = "file", hashlib.sha256(handle.read()).hexdigest()
    else:
        kind, detail = "other", ""
    print(json.dumps([os.path.relpath(path, root), kind, oct(stat.S_IMODE(info.st_mode)),
                      info.st_size, info.st_mtime_ns, detail]))
PY
}

# Every run from here on is between the two listings of these directories.
check3_planted="$SETUP_TEST_ROOT/check3 planted project"
check3_pypath="$SETUP_TEST_ROOT/check3 planted pythonpath"
mkdir -p "$check3_planted" "$check3_pypath"
for module in json types enum re codecs; do
  printf 'raise SystemExit("planted %s module was imported")\n' "$module" >"$check3_planted/$module.py"
  printf 'raise SystemExit("planted %s module was imported")\n' "$module" >"$check3_pypath/$module.py"
done
check3_files() {
  local dir
  for dir in "$check3_planted" "$check3_pypath" "$check3_project" "$check3_empty" "$check3_plugin"; do
    printf '%s\n' "$dir"; home_snapshot "$dir"
  done
}
files_before=$(check3_files)
assert_eq "ok name=codex-pro version=9.9.9 path=$check3_manifest" "$(cd "$check3_project" && check3_run "$check3_plugin")" \
  "Check 3 as Claude Code loads it reads the running plugin's manifest, not the current directory's"
check3_nopython="$SETUP_TEST_ROOT/check3 no python"
mkdir -p "$check3_nopython"
assert_eq "python_missing path=$check3_manifest" "$(cd "$check3_empty" && check3_run "$check3_plugin" PATH="$check3_nopython")" \
  "Check 3 says so when there is no python3 to read the manifest with"
# macOS without the Command Line Tools has a /usr/bin/python3 that only asks for them.
printf '#!/bin/bash\necho "xcode-select: note: no developer tools were found" >&2\nexit 1\n' >"$check3_nopython/python3"
chmod +x "$check3_nopython/python3"
assert_eq "python_missing path=$check3_manifest" "$(cd "$check3_empty" && check3_run "$check3_plugin" PATH="$check3_nopython")" \
  "Check 3 says so when python3 is there but cannot run"
assert_eq "ok name=codex-pro version=9.9.9 path=$check3_manifest" "$(cd "$check3_empty" && check3_run "$check3_plugin")" \
  "Check 3 as Claude Code loads it finds the manifest from a project without one"

# A project that holds modules named like the standard library ones the check
# imports (json, types, enum, ...) must not change what Check 3 runs, and the
# check must leave no bytecode behind (the skill promises to write nothing).
# PYTHONPATH pointing at such a directory is ignored too.
# spectra-scenario: setup / The current directory holds modules named like the standard library / planted json, types, enum, re and codecs
out=$(cd "$check3_planted" && PYTHONPATH="$check3_pypath" check3_run "$check3_plugin")
assert_contains "$out" "ok name=codex-pro version=9.9.9 path=$check3_manifest" \
  "Check 3 does not load modules from the project directory or PYTHONPATH"
case "$out" in
  *"module was imported"*) fail "Check 3 imports none of the planted modules ($out)" ;;
  *) pass "Check 3 imports none of the planted modules" ;;
esac
assert_eq "$files_before" "$(check3_files)" "Check 3 writes nothing, no bytecode either"

# ── All three checks pass ───────────────────────────────────────
# The shipped blocks run where everything is in place. Each has to print the output that the
# table of its check turns into ✓ and N/A, and the report that the skill shows for this case
# has to have the checks, the statuses, the remediations and the summary of the one in the spec.
# The Detail cells are not compared: the skill's are in Chinese.
# spectra-scenario: setup / All checks pass / passing environment
pass_home="$SETUP_TEST_ROOT/passing home"
mkdir -p "$pass_home/.codex" "$check3_plugin/runtime" "$check3_plugin/skills/codex-setup"
printf '{"fake":"token"}\n' >"$pass_home/.codex/auth.json"
chmod 600 "$pass_home/.codex/auth.json"
: >"$check3_plugin/skills/codex-setup/SKILL.md"
printf '#!/usr/bin/env bash\n[ "${1:-}" = "--check" ] && echo "ok runtime=fixture"\n' >"$check3_plugin/runtime/codex-pro-call"
chmod +x "$check3_plugin/runtime/codex-pro-call"
check1_block="$SETUP_TEST_ROOT/claude-check1.sh"
skill_block "$source_setup" "### Check 1: OAuth token" 1 >"$check1_block"
while IFS='~' read -r check expected table_row; do
  case "$check" in
    1) out=$(HOME="$pass_home" bash "$check1_block" </dev/null 2>&1) ;;
    2) out=$(SKILL_DIR="$check3_plugin/skills/codex-setup" bash "$claude_block" </dev/null 2>&1) ;;
    3) out=$(cd "$check3_project" && check3_run "$check3_plugin" </dev/null) ;;
  esac
  table_row=$(grep -F -- "$table_row | ✓ |" "$source_setup")
  # $expected is a pattern.
  if [[ $out == $expected && $table_row == *'| N/A |' ]]; then
    pass "Check $check prints the output that its table turns into ✓ and N/A where everything is in place"
  else
    fail "Check $check prints the output that its table turns into ✓ and N/A where everything is in place (got '$out', table row '$table_row')"
  fi
done <<'PASSING'
1~readable mode=600~| `readable mode=600`
2~bundled path=*/runtime/codex-pro-call ok runtime=*~| `bundled path=... ok runtime=...`
3~ok name=codex-pro version=*~| `ok name=codex-pro version=<v> path=...`
PASSING
# passing_report <file> <heading> — check, status and remediation of each row of the report in
# that section, then its summary sentence.
passing_report() {
  python3 -I -B "$MD_FENCES" section "$1" "$2" | awk '
    /^[|] / && !/^[|] Check / { split($0, cell, / *[|] */); print cell[2] "|" cell[3] "|" cell[5] }
    /^All checks passed/'
}
expected='OAuth token|✓|N/A
Producer runtime|✓|N/A
Plugin manifest|✓|N/A
All checks passed — codex-pro ready.'
assert_eq "$expected" "$(passing_report "$source_setup" "### 完整輸出範例（全綠路徑）")" \
  "the skill's report for a passing environment has the three checks at ✓ and says ready"
assert_eq "$expected" "$(passing_report "$REPO_ROOT/openspec/specs/setup/spec.md" "##### Example: passing environment")" \
  "the spec's report for a passing environment has the same rows and the same summary"
# The example shows one report. The template and the rule for the summary are what each report is made from.
# report_rules <file> — check and status of each row of the template, then the rule for the ready summary.
report_rules() {
  python3 -I -B "$MD_FENCES" section "$1" "## Readiness Report 輸出" | awk '
    /^[|].*[|] <Check / { split($0, cell, / *[|] */); print cell[2] "|" cell[3] }
    /^- .*codex-pro ready/'
}
expected='OAuth token|<Check 1 Status>
Producer runtime|<Check 2 Producer Status>'
assert_eq "$expected"'
Plugin manifest|<Check 3 Status>
- 三項 Status 皆為 ✓ → `All checks passed — codex-pro ready.`' "$(report_rules "$source_setup")" \
  "the skill's template has the three checks, and only three times ✓ says ready"
assert_eq "$expected"'
- OAuth 與 Producer runtime 皆為 ✓ → `All checks passed — codex-pro ready.`' \
  "$(report_rules "$REPO_ROOT/skills/codex-setup/SKILL.md")" \
  "the template of the generated skill has its two checks and the same summary"

# ── Codex bundled resolver matrix ───────────────────────────────
resolver_root="$SETUP_TEST_ROOT/resolver"
bundle_root="$resolver_root/native bundle"
skill_dir="$bundle_root/skills/codex-setup"
mkdir -p "$skill_dir" "$bundle_root/bin"
bundle_root=$(cd "$bundle_root" && pwd -P)
skill_dir="$bundle_root/skills/codex-setup"
: >"$skill_dir/SKILL.md"

# A wrapper inside a path containing spaces is preferred and checked.
cat > "$bundle_root/bin/codex-pro-call" <<'STUB'
#!/usr/bin/env bash
if [ "${1:-}" = "--check" ]; then
  printf 'ok runtime=%s sha256=fixture swift=fixture\n' "$0"
  exit 0
fi
exit 99
STUB
chmod +x "$bundle_root/bin/codex-pro-call"
out=$(codex_runtime_check "$skill_dir")
assert_contains "$out" "bundled path=$bundle_root/bin/codex-pro-call" "Codex resolver prefers bundled wrapper from active skill path"
assert_contains "$out" "ok runtime=" "Codex resolver invokes wrapper --check"

# Unsupported platform and missing Swift are producer limitations, not
# package-corruption reports.
cat > "$bundle_root/bin/codex-pro-call" <<'STUB'
#!/usr/bin/env bash
printf 'error=unsupported_platform actual=Linux\n'
exit 2
STUB
chmod +x "$bundle_root/bin/codex-pro-call"
out=$(codex_runtime_check "$skill_dir")
assert_contains "$out" "unavailable source=bundled error=unsupported_platform" "unsupported platform is reported as producer unavailable"

cat > "$bundle_root/bin/codex-pro-call" <<'STUB'
#!/usr/bin/env bash
printf 'error=swift_missing\n'
exit 2
STUB
chmod +x "$bundle_root/bin/codex-pro-call"
out=$(codex_runtime_check "$skill_dir")
assert_contains "$out" "unavailable source=bundled error=swift_missing" "missing Swift is reported as producer unavailable"

# A native marker makes missing bundled runtime fail closed even when PATH has
# a tempting codex-call. The stub writes a marker if it is ever invoked.
# spectra-scenario: setup / Native package is corrupt
rm -f "$bundle_root/bin/codex-pro-call"
mkdir -p "$bundle_root/.codex-plugin" "$resolver_root/path-stub"
printf '{}\n' > "$bundle_root/.codex-plugin/plugin.json"
cat > "$resolver_root/path-stub/codex-call" <<'STUB'
#!/usr/bin/env bash
printf invoked > "$PATH_STUB_MARKER"
STUB
chmod +x "$resolver_root/path-stub/codex-call"
path_stub_marker="$resolver_root/path-stub-invoked"
out=$(PATH_STUB_MARKER="$path_stub_marker" PATH="$resolver_root/path-stub:/usr/bin:/bin" \
  codex_runtime_check "$skill_dir")
assert_contains "$out" "package corruption" "native marker makes missing wrapper fail closed"
assert_no_file "$path_stub_marker" "native corruption does not invoke PATH codex-call"
# The other two ways a wrapper can be corrupt: it reports a digest that does not match, or it may not be executed.
printf '#!/usr/bin/env bash\nprintf "error=integrity_mismatch file=codex-call\\n" >&2\nexit 2\n' >"$bundle_root/bin/codex-pro-call"
for state in "755 error=integrity_mismatch" "644 error=wrapper_missing_or_not_executable"; do
  chmod "${state%% *}" "$bundle_root/bin/codex-pro-call"
  out=$(PATH_STUB_MARKER="$path_stub_marker" PATH="$resolver_root/path-stub:/usr/bin:/bin" codex_runtime_check "$skill_dir")
  case "$out" in
    "package corruption "*"${state#* }"*) pass "a native wrapper with ${state#* } is package corruption" ;;
    *) fail "a native wrapper with ${state#* } is package corruption (got '$out')" ;;
  esac
done
assert_no_file "$path_stub_marker" "neither of them falls back to PATH codex-call"
assert_contains "$(grep -F -- '| `package corruption ...` | ✗ |' "$REPO_ROOT/skills/codex-setup/SKILL.md")" "重新安裝 codex-pro plugin；不得改走 PATH" \
  "the generated setup tells the user to reinstall a corrupt native package"
rm -f "$bundle_root/bin/codex-pro-call"

# A wrapper symlink is not an in-bundle regular executable, even when its
# external target exits 0. Native package state must reject it before either
# reporting READY or reopening the legacy PATH fallback.
symlink_wrapper_target="$resolver_root/external-codex-pro-call"
symlink_wrapper_marker="$resolver_root/symlink-wrapper-invoked"
cat > "$symlink_wrapper_target" <<'STUB'
#!/usr/bin/env bash
printf invoked > "$SYMLINK_WRAPPER_MARKER"
exit 0
STUB
chmod +x "$symlink_wrapper_target"
ln -s "$symlink_wrapper_target" "$bundle_root/bin/codex-pro-call"
out=$(SYMLINK_WRAPPER_MARKER="$symlink_wrapper_marker" \
  PATH="$resolver_root/path-stub:/usr/bin:/bin" codex_runtime_check "$skill_dir")
assert_contains "$out" "package corruption" \
  "bundled wrapper symlink is classified as package corruption"
case "$out" in
  *"bundled path="*|*"legacy PATH fallback"*)
    fail "bundled wrapper symlink is never reported READY or as legacy fallback" ;;
  *)
    pass "bundled wrapper symlink is never reported READY or as legacy fallback" ;;
esac
assert_no_file "$symlink_wrapper_marker" \
  "bundled wrapper symlink target is rejected before execution"
rm -f "$bundle_root/bin/codex-pro-call" "$symlink_wrapper_target" \
  "$symlink_wrapper_marker"

# The final wrapper entry can look regular even when its bin/ parent redirects
# outside the installed bundle. Native package state must reject that parent
# link before probing the external executable.
external_bin="$resolver_root/external-bin"
parent_wrapper_marker="$resolver_root/parent-wrapper-invoked"
mkdir -p "$external_bin"
cat > "$external_bin/codex-pro-call" <<'STUB'
#!/usr/bin/env bash
printf invoked > "$PARENT_WRAPPER_MARKER"
printf 'ok external-wrapper\n'
exit 0
STUB
chmod +x "$external_bin/codex-pro-call"
rmdir "$bundle_root/bin"
ln -s "$external_bin" "$bundle_root/bin"
out=$(PARENT_WRAPPER_MARKER="$parent_wrapper_marker" \
  PATH="$resolver_root/path-stub:/usr/bin:/bin" codex_runtime_check "$skill_dir")
assert_contains "$out" "package corruption" \
  "bundled bin parent symlink is classified as package corruption"
case "$out" in
  *"bundled path="*|*"legacy PATH fallback"*)
    fail "bundled bin parent symlink is never reported READY or as legacy fallback" ;;
  *)
    pass "bundled bin parent symlink is never reported READY or as legacy fallback" ;;
esac
assert_no_file "$parent_wrapper_marker" \
  "bundled bin parent symlink target is rejected before execution"
rm -f "$bundle_root/bin"
mkdir "$bundle_root/bin"

# A broken marker symlink is still package state. It must not disappear under
# test -e semantics and silently reopen the legacy PATH fallback.
rm -f "$bundle_root/.codex-plugin/plugin.json"
ln -s "$resolver_root/missing-native-marker" "$bundle_root/.codex-plugin/plugin.json"
out=$(PATH="$resolver_root/path-stub:/usr/bin:/bin" codex_runtime_check "$skill_dir")
assert_contains "$out" "package corruption" "broken native marker symlink still fails closed"
rm -rf "$bundle_root/.codex-plugin"

# Inventory is also a native/generated marker and must fail closed.
printf 'bin/codex-pro-call\n' > "$bundle_root/.codex-bundle-files"
out=$(PATH="$resolver_root/path-stub:/usr/bin:/bin" codex_runtime_check "$skill_dir")
assert_contains "$out" "package corruption" "bundle inventory makes missing wrapper fail closed"

# Search permission makes test -x true for a directory on POSIX. The wrapper
# must be a regular executable file, not merely an executable path.
mkdir "$bundle_root/bin/codex-pro-call"
out=$(PATH="$resolver_root/path-stub:/usr/bin:/bin" codex_runtime_check "$skill_dir")
assert_contains "$out" "error=wrapper_missing_or_not_executable" \
  "wrapper directory is classified before execution as package corruption"
rm -rf "$bundle_root/bin/codex-pro-call"

# Only an unmarked legacy mirror may use PATH compatibility.
# spectra-scenario: setup / Legacy mirror uses PATH compatibility
rm -f "$bundle_root/.codex-bundle-files"
out=$(PATH="$resolver_root/path-stub:/usr/bin:/bin" codex_runtime_check "$skill_dir")
assert_contains "$out" "legacy PATH fallback path=$resolver_root/path-stub/codex-call" "unmarked legacy mirror uses explicit PATH fallback"

out=$(PATH="/usr/bin:/bin" codex_runtime_check "$skill_dir")
assert_contains "$out" "unavailable error=runtime_unavailable" "resolver reports unavailable when no bundled or PATH runtime exists"

# ── Generated Codex setup contract ──────────────────────────────
generated_setup="$REPO_ROOT/.codex/skills/codex-setup/SKILL.md"
assert_file "$generated_setup" "generated Codex setup skill exists"
if [ -r "$generated_setup" ]; then
  generated_body=$(<"$generated_setup")
  for required_text in \
    'SKILL_DIR' \
    'BUNDLE_ROOT' \
    'bin/codex-pro-call' \
    '[ ! -L "$BUNDLE_ROOT/bin" ] && [ -d "$BUNDLE_ROOT/bin" ] && [ ! -L "$wrapper" ] && [ -f "$wrapper" ] && [ -x "$wrapper" ]' \
    '[ -L "$BUNDLE_ROOT/.codex-plugin/plugin.json" ]' \
    '[ -L "$BUNDLE_ROOT/.codex-bundle-files" ]' \
    '--check' \
    'bundled' \
    'legacy PATH fallback' \
    'package corruption' \
    'unsupported_platform' \
    'swift_missing' \
    'macOS' \
    'Xcode Command Line Tools' \
    '$codex-status' \
    '$codex-result' \
    '$codex-config' \
    '$codex-cancel'; do
    assert_contains "$generated_body" "$required_text" "generated setup documents/runtime-resolves: $required_text"
  done

  for forbidden_text in \
    'CLAUDE_PLUGIN_ROOT' \
    'CODEX_PLUGIN_ROOT' \
    'CODEX_SKILL_ROOT' \
    'CODEX_HOME' \
    '~/.codex/plugins/cache'; do
    case "$generated_body" in
      *"$forbidden_text"*) fail "generated setup does not depend on $forbidden_text" ;;
      *) pass "generated setup does not depend on $forbidden_text" ;;
    esac
  done
fi

# The hand-maintained Claude skill resolves the plugin's own runtime (#15) and
# keeps its .claude-plugin self-check; a codex-call from PATH appears only as
# the fallback for a copy without a plugin manifest.
source_body=$(<"$source_setup")
# spectra-scenario: setup / Python is missing or cannot run
for row in 'python_missing path=' 'python missing'; do
  guidance=$(grep -F "| \`$row" "$source_setup")
  assert_contains "$guidance" '找不到或無法執行' "$row accounts for broken interpreters (#64)"
  assert_contains "$guidance" 'python3 --version' "$row points to the interpreter's own diagnostic"
  assert_contains "$guidance" 'macOS' "$row limits Command Line Tools advice to macOS"
done
assert_contains "$source_body" 'wrapper="$BUNDLE_ROOT/runtime/codex-pro-call"' "Claude source setup resolves runtime/codex-pro-call"
assert_contains "$source_body" '.claude-plugin/plugin.json' "Claude source setup retains Claude manifest self-check"
case "$source_body" in
  *"cc_path=\$(command -v codex-call"*|*"codex-call wrapper PATH"*)
    fail "Claude source setup no longer has the PATH check as its runtime check" ;;
  *) pass "Claude source setup no longer has the PATH check as its runtime check" ;;
esac
path_lookups=$(grep -c 'command -v codex-call' "$source_setup")
assert_eq "1" "$path_lookups" "the only PATH lookup left in the source setup is the legacy fallback"
for vx_text in 'visual-xval: available.' 'visual-xval: unavailable' 'SAM 2.1: 未安裝，visual-xval 首次使用時會先徵求同意。' '不計入上面的 N'; do
  assert_contains "$source_body" "$vx_text" "source setup report documents: $vx_text"
done
if [ -r "$generated_setup" ]; then
  for vx_text in '### Check 3: visual-xval 前置需求' 'visual-xval: available.' 'python old version=' 'sips missing' 'sam not_installed' 'image unsupported'; do
    assert_contains "$generated_body" "$vx_text" "generated setup carries the visual-xval check: $vx_text"
  done
  # The native setup must not run the bundled runtime beyond --check: the only
  # --help probe is the PATH codex-call of an unmarked legacy mirror.
  if grep -Eq '"\$wrapper" +--help|codex-pro-call +--help' "$generated_setup"; then
    fail "generated setup does not run the bundled runtime to probe --image"
  else
    pass "generated setup does not run the bundled runtime to probe --image"
  fi
fi

# ── Read-only discipline ─────────────────────────────────────────
# The checks run with HOME pointed at a seeded temporary home, and that home is compared
# before and after. Nothing else writes there, so any difference is a write by the checks
# themselves, and the failure names the entry. This verifies "Setup performs no mutating actions".
#
# The real ~/.codex/ is not listed any more. Other Codex processes (a desktop app, an IDE
# extension, a daemon) write to it at any time; a listing that changed during the window failed
# this check although setup had written nothing (#41).

# home_snapshot_changes <before-file> <after-file> — one line per entry that was added, removed
# or changed, with what changed. Prints nothing when the two snapshots are the same.
home_snapshot_changes() {
  python3 - "$1" "$2" <<'PY'
import json, sys

def load(path):
    with open(path, encoding="utf-8") as handle:
        return {row[0]: row[1:] for row in map(json.loads, handle)}

before, after = load(sys.argv[1]), load(sys.argv[2])
fields = ("type", "mode", "size", "mtime", "content")
for name in sorted(set(before) | set(after)):
    if name not in before:
        print("added: %s" % name)
    elif name not in after:
        print("removed: %s" % name)
    elif before[name] != after[name]:
        what = [field for field, old, new in zip(fields, before[name], after[name]) if old != new]
        print("changed: %s (%s)" % (name, ", ".join(what)))
PY
}

readonly_home="$SETUP_TEST_ROOT/readonly-home"
readonly_before="$SETUP_TEST_ROOT/readonly-before.jsonl"
readonly_after="$SETUP_TEST_ROOT/readonly-after.jsonl"
mkdir -p "$readonly_home/.codex/sessions"
printf '{"fake":"token"}\n' > "$readonly_home/.codex/auth.json"
chmod 600 "$readonly_home/.codex/auth.json"
printf 'fake = "config"\n' > "$readonly_home/.codex/config.toml"
printf '{"fake":"session"}\n' > "$readonly_home/.codex/sessions/rollout.jsonl"
mkdir -p "$readonly_home/.codex-pro/sam-env/bin"
printf '#!/bin/sh\nexit 0\n' > "$readonly_home/.codex-pro/sam-env/bin/python"
chmod +x "$readonly_home/.codex-pro/sam-env/bin/python"

home_snapshot "$readonly_home" > "$readonly_before"
readonly_oauth=$(HOME="$readonly_home" bash -c 'oauth_check')
readonly_manifest=$(cd "$readonly_home" && HOME="$readonly_home" check3_run "$REPO_ROOT/plugins/codex-pro")
# The manifest check, the runtime check and the visual-xval check are the skill's own blocks. The seeded home also
# holds a SAM environment, so the "installed" branch is the one that runs.
HOME="$readonly_home" SKILL_DIR="$claude_root/skills/codex-setup" bash "$claude_block" >/dev/null 2>&1
HOME="$readonly_home" bash "$vx_block" >/dev/null 2>&1
home_snapshot "$readonly_home" > "$readonly_after"
readonly_changes=$(home_snapshot_changes "$readonly_before" "$readonly_after")

case "$readonly_oauth" in
  "readable mode="*) pass "the OAuth check read the token of the seeded home" ;;
  *) fail "the OAuth check read the token of the seeded home (reported '$readonly_oauth')" ;;
esac
assert_contains "$readonly_manifest" "ok name=codex-pro" "the manifest check read a manifest while the home was watched"
assert_eq 9 "$(wc -l < "$readonly_before" | tr -d '[:space:]')" \
  "the snapshot of the seeded home lists its nine entries"
if [ -z "$readonly_changes" ]; then
  pass "seeded home unchanged after running all four setup checks (read-only discipline)"
else
  fail "setup checks changed the seeded home — mutation detected: $(printf '%s' "$readonly_changes" | tr '\n' ';')"
fi

# The comparison itself: each kind of write is seen and named, so a failure above says which
# entry changed.
: > "$readonly_home/.codex/written-by-a-check"
chmod 644 "$readonly_home/.codex/auth.json"
printf '{"fake":"SESSION"}\n' > "$readonly_home/.codex/sessions/rollout.jsonl"
rm -f -- "$readonly_home/.codex/config.toml"
mkdir -p "$readonly_home/.codex-pro/created-by-a-check"
home_snapshot "$readonly_home" > "$readonly_after"
readonly_changes=$(home_snapshot_changes "$readonly_before" "$readonly_after")
assert_contains "$readonly_changes" "added: .codex/written-by-a-check" \
  "the read-only comparison names a file added under .codex/"
assert_contains "$readonly_changes" "added: .codex-pro/created-by-a-check" \
  "the read-only comparison names a directory created in the home"
assert_contains "$readonly_changes" "removed: .codex/config.toml" \
  "the read-only comparison names a removed file"
assert_contains "$readonly_changes" "changed: .codex/auth.json (mode" \
  "the read-only comparison names a file whose mode changed"
assert_contains "$readonly_changes" "changed: .codex/sessions/rollout.jsonl (" \
  "the read-only comparison names a file whose content changed"

# ── Check 5: sign-in route (#35) ────────────────────────────────
route_block="$SETUP_TEST_ROOT/route-check.sh"
skill_block "$source_setup" "### Check 5: 登入方式（#35）" 1 >"$route_block"
route_skill_dir="$REPO_ROOT/plugins/codex-pro/skills/codex-setup"
route_home="$SETUP_TEST_ROOT/route-home"
route_cwd="$SETUP_TEST_ROOT/route-cwd"
mkdir -p "$route_home/.codex-pro" "$route_cwd"
run_route() { ( cd "$route_cwd" && env -u OPENAI_API_KEY -u CODEX_API_KEY "$@" HOME="$route_home" SKILL_DIR="$route_skill_dir" bash "$route_block" 2>&1 ); }
out=$(run_route)
assert_contains "$out" "route=chatgpt" "sign-in route defaults to the ChatGPT sign-in"
assert_contains "$out" "api_key_env=unset" "no exported key is reported as unset"
out=$(run_route OPENAI_API_KEY=made-up-key-value)
assert_contains "$out" "route=chatgpt" "an exported key does not select the API-key route"
assert_contains "$out" "api_key_env=set" "an exported key is reported as set"
case "$out" in
  *made-up-key-value*) fail "the sign-in check never prints the key" ;;
  *) pass "the sign-in check never prints the key" ;;
esac
printf 'auth: api-key\napi_key_helper: touch %s/helper-ran\n' "$SETUP_TEST_ROOT" >"$route_home/.codex-pro/profile.yaml"
out=$(run_route)
assert_contains "$out" "route=api-key" "auth: api-key in the global profile is reported"
assert_no_file "$SETUP_TEST_ROOT/helper-ran" "the sign-in check does not run api_key_helper"
printf 'auth: "api-key"\n' >"$route_home/.codex-pro/profile.yaml"
out=$(run_route)
assert_contains "$out" "route=unresolved" "a profile that cannot be parsed leaves the route unresolved"
assert_contains "$out" "error=profile_invalid layer=global" "and the resolver's message is repeated"
# spectra-scenario: setup / Python cannot run the resolver
mkdir -p "$SETUP_TEST_ROOT/no-python"
printf '#!/bin/sh\necho "python3: this version is not installed" >&2\nexit 127\n' >"$SETUP_TEST_ROOT/no-python/python3"
chmod +x "$SETUP_TEST_ROOT/no-python/python3"
out=$(run_route PATH="$SETUP_TEST_ROOT/no-python:/usr/bin:/bin")
assert_eq "route=unresolved
python3: this version is not installed
api_key_env=unset" "$out" "a python3 that cannot run leaves its own message and no profile_invalid"
guidance=$(grep -F '| `route=unresolved`' "$source_setup")
assert_contains "$guidance" '找不到或無法執行 python3' "the report has a row for a python3 that cannot run"
native_route="$SETUP_TEST_ROOT/native-route-check.sh"
skill_block "$REPO_ROOT/skills/codex-setup/SKILL.md" "### Check 4: 登入方式（#35）" 1 >"$native_route"
if cmp -s "$route_block" "$native_route"; then
  pass "the native setup carries the same sign-in check"
else
  fail "the native setup carries the same sign-in check"
fi

report_summary "setup"
