#!/usr/bin/env bash
# tests/static.sh — Layer 1: structural invariants for codex-pro artifacts.
# Verifies manifest schemas, SKILL.md frontmatter, shell syntax,
# template byte-identical preservation, and namespace consistency.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/assert.sh"

# Known-good invariants (locked by add-test-scenarios D5)
BATCH_TEMPLATE_SHA256="f545501897697c9d914d77cda2f19d83a58863904e7fc8fc4055443fb1982b78"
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
  fm_block=$(awk '/^---$/{count++; next} count==1' "$skill_md")
  if printf '%s\n' "$fm_block" | grep -q "Bash"; then
    pass "SKILL.md '$skill_name' allowed-tools contains Bash"
  else
    fail "SKILL.md '$skill_name' allowed-tools missing Bash"
  fi
done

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

# ── 4. Batch template byte-identical preservation ───────────────
template="$REPO_ROOT/plugins/$PLUGIN_NAME/skills/codex-batch/references/script-template.sh"
assert_sha256 "$template" "$BATCH_TEMPLATE_SHA256" "batch template sha256 matches reference"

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
