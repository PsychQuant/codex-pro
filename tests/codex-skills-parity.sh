#!/usr/bin/env bash
# tests/codex-skills-parity.sh — Codex skill transformation + full bundle parity.
#
# codex-pro 的 skill 以 Claude Code plugin 格式撰寫（plugins/codex-pro/skills/），
# 但使用 Codex coding agent 的協作者讀不到那個命名空間。.codex/skills/ 是 Codex
# 實際探索的專案級路徑（openai/codex repo 自身即用此慣例）。
#
# 兩份手動維護必然漂移，所以鏡像由 scripts/generate-codex-skills.sh 單向生成，
# 由本測試擋住漂移。核心是「重新生成到暫存目錄後與 committed 產物逐檔相同」——
# 它同時證明腳本冪等，以及 committed 產物確實是最新來源產生的。從 #10 起，
# parity 不再只比 SKILL.md：根層與 .codex 兩份完整 bundle 的 nested resources、
# shared references、runtime 與 ownership inventory 也都屬於同一契約。
#
# 但那條 snapshot 比對用 generator 自己當 oracle：generator 若開始漏掉
# allowed-tools、或把 glob 前綴寫成 `$*`，重生後兩邊仍然一致而全綠。所以另有一
# 組 transformation contract 檢查，直接斷言轉換規則本身的性質，不經過 generator。

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/assert.sh"

SOURCE_BUNDLE="$REPO_ROOT/plugins/codex-pro"
SOURCE_DIR="$SOURCE_BUNDLE/skills"
MIRROR_DIR="$REPO_ROOT/.codex/skills"
DOT_CODEX_BUNDLE="$REPO_ROOT/.codex"
ROOT_BUNDLE="$REPO_ROOT"
GENERATOR="$REPO_ROOT/scripts/generate-codex-skills.sh"
MANIFEST="$REPO_ROOT/scripts/codex-skills.manifest"
RESOURCE_MANIFEST="$REPO_ROOT/scripts/codex-bundle-resources.manifest"
INVENTORY_NAME=".codex-bundle-files"
GENERATED_MARKER="GENERATED FILE — DO NOT EDIT"
CLAUDE_NAMESPACE="/codex-pro:"
CODEX_NAMESPACE_PREFIX='$codex-'

# 這五個路徑是 design 明定的最小完整 bundle。provenance 等其他新資源
# 不在這裡雙寫，而是由 resource manifest 與來源目錄的雙向比對捕捉。
declare -a REQUIRED_RESOURCES=(
  "skills/codex-batch/references/script-template.sh"
  "references/defaults.json"
  "references/profile-contract.md"
  "references/resolve_profile.py"
  "references/roles.yaml"
  "bin/codex-call"
  "bin/codex-pro-call"
)

# ── Prerequisites ────────────────────────────────────────────────
if ! command -v python3 >/dev/null 2>&1; then
  echo "FATAL: python3 not on PATH (install Xcode Command Line Tools)" >&2
  exit 2
fi

# 所有 cleanup / stale-resource 情境都只能發生在這個已驗證的暫存根目錄。
# 對真實 home 與 / 只執行 fail-before-mutation 的 destination rejection test。
if ! TEST_TMP_ROOT="$(mktemp -d)" || [ -z "$TEST_TMP_ROOT" ] || [ ! -d "$TEST_TMP_ROOT" ]; then
  echo "FATAL: could not create an isolated temporary root for bundle parity" >&2
  exit 2
fi
trap 'rm -rf -- "$TEST_TMP_ROOT"' EXIT

# copy_isolated_repo <src> <dest> — build an isolated copy of a repository for a fixture.
# When <src> is the root of a git work tree, only the files git tracks and the untracked files
# that are not ignored are copied, each with its working-tree content, mode and link target.
# Ignored files stay out: a clone can hold ignored files its user cannot read (for example an
# IDD correction archive, mode 0000 by design), and copying the whole tree with `cp -R` failed
# on them (#40). Elsewhere git cannot say what is ignored, so the whole tree is copied as before.
copy_isolated_repo() {
  local src="$1" dest="$2" src_real top
  src_real=$(cd "$src" 2>/dev/null && pwd -P) || return 1
  mkdir -p -- "$dest" || return 1
  top=$(git -C "$src_real" rev-parse --show-toplevel 2>/dev/null) || top=""
  if [ -z "$top" ] || [ "$(cd "$top" 2>/dev/null && pwd -P)" != "$src_real" ]; then
    cp -R "$src_real/." "$dest/"
    return
  fi
  git -C "$src_real" ls-files -z --cached --others --exclude-standard \
    | python3 -c '
import os, shutil, sys

src, dest = sys.argv[1], sys.argv[2]
for raw in sys.stdin.buffer.read().split(b"\0"):
    if not raw:
        continue
    rel = os.fsdecode(raw)
    source = os.path.join(src, rel)
    if not os.path.lexists(source):
        continue  # tracked, but deleted in the working tree
    if os.path.isdir(source) and not os.path.islink(source):
        continue  # a nested repository is listed as one directory entry; it is not our content
    target = os.path.join(dest, rel)
    os.makedirs(os.path.dirname(target), exist_ok=True)
    shutil.copy2(source, target, follow_symlinks=False)
' "$src_real" "$dest"
  # The status of the listing and of the copy both count.
  local -a copy_status=("${PIPESTATUS[@]}")
  [ "${copy_status[0]}" -eq 0 ] && [ "${copy_status[1]}" -eq 0 ]
}

if [ ! -d "$SOURCE_DIR" ]; then
  echo "FATAL: source skills dir missing: $SOURCE_DIR" >&2
  exit 2
fi

assert_file "$GENERATOR" "generator script exists"
assert_file "$MANIFEST" "expected-skill manifest exists"
assert_file "$RESOURCE_MANIFEST" "explicit non-SKILL resource manifest exists"

# ── 預期集合來自 manifest,不是來源目錄 ──────────────────────────
# 從來源目錄枚舉的話,來源少一個 skill 時 generator 與 test 會一起少一個然後
# 全綠 —— 兩邊用同一個枚舉來源就沒有人能發現。manifest 是外部固定點。
declare -a EXPECTED=()
while IFS= read -r line; do
  line="${line%%#*}"
  line="$(printf '%s' "$line" | tr -d '[:space:]')"
  [ -n "$line" ] && EXPECTED+=("$line")
done < "$MANIFEST"

if [ "${#EXPECTED[@]}" -eq 0 ]; then
  fail "manifest lists no skills: $MANIFEST"
else
  pass "manifest lists ${#EXPECTED[@]} expected skills"
fi

# manifest 與來源目錄必須一一對應（雙向）。
for skill in "${EXPECTED[@]}"; do
  assert_file "$SOURCE_DIR/$skill/SKILL.md" "manifest skill '$skill' exists in source"
done
while IFS= read -r d; do
  name="$(basename "$d")"
  found=0
  for skill in "${EXPECTED[@]}"; do [ "$skill" = "$name" ] && found=1 && break; done
  if [ "$found" -eq 0 ]; then
    fail "source skill '$name' is not listed in the manifest"
  fi
done < <(find "$SOURCE_DIR" -mindepth 1 -maxdepth 1 -type d | sort)

# ── 非 SKILL.md 資源集合：外部固定點 ⇄ 來源樹 ────────────────────────
# generator 與 test 若都從相同目錄枚舉，兩邊一起漏檔還是會全綠。
# resource manifest 因此必須明列 source 與 publish path，並與三個可發布來源區
#（skill-local resources、shared references、runtime）雙向相等。
EXPECTED_SKILLS_FILE="$TEST_TMP_ROOT/expected-skills"
DECLARED_RESOURCE_MAPPINGS_FILE="$TEST_TMP_ROOT/declared-resource-mappings"
DECLARED_RESOURCE_SOURCES_FILE="$TEST_TMP_ROOT/declared-resource-sources"
DECLARED_RESOURCES_FILE="$TEST_TMP_ROOT/declared-resources"
ACTUAL_SOURCE_RESOURCES_FILE="$TEST_TMP_ROOT/actual-source-resources"
EXPECTED_INVENTORY_FILE="$TEST_TMP_ROOT/expected-inventory"
RESOURCE_MANIFEST_ERROR="$TEST_TMP_ROOT/resource-manifest-error"

printf '%s\n' "${EXPECTED[@]}" | LC_ALL=C sort > "$EXPECTED_SKILLS_FILE"
: > "$DECLARED_RESOURCES_FILE"
: > "$DECLARED_RESOURCE_MAPPINGS_FILE"
: > "$DECLARED_RESOURCE_SOURCES_FILE"

if [ -r "$RESOURCE_MANIFEST" ]; then
  if python3 - "$RESOURCE_MANIFEST" "$DECLARED_RESOURCE_SOURCES_FILE" \
      "$DECLARED_RESOURCES_FILE" "$EXPECTED_SKILLS_FILE" \
      > "$DECLARED_RESOURCE_MAPPINGS_FILE" \
      2> "$RESOURCE_MANIFEST_ERROR" <<'PY'
from pathlib import Path
from pathlib import PurePosixPath
import sys

manifest = sys.argv[1]
expected_skills = set(Path(sys.argv[4]).read_text(encoding="utf-8").splitlines())
mappings = []
errors = []

for number, raw in enumerate(open(manifest, encoding="utf-8"), 1):
    value = raw.split("#", 1)[0].strip()
    if not value:
        continue
    fields = value.split()
    if len(fields) == 1:
        source = publish = fields[0]
    elif len(fields) == 2:
        source, publish = fields
    else:
        errors.append(f"line {number}: expected '<source-path> [publish-path]': {value}")
        continue
    for label, path, roots in (
        ("source", source, ("skills", "references", "runtime")),
        ("publish", publish, ("skills", "references", "bin")),
    ):
        pure = PurePosixPath(path)
        parts = path.split("/")
        if pure.is_absolute() or path.startswith("~"):
            errors.append(f"line {number}: absolute/home-relative {label} path is forbidden: {path}")
        elif any(part in ("", ".", "..") for part in parts):
            errors.append(f"line {number}: {label} path is not normalized: {path}")
        elif parts[0] not in roots:
            errors.append(f"line {number}: invalid {label} resource root: {path}")
        elif parts[0] == "skills" and (
            len(parts) < 3 or parts[1] not in expected_skills
        ):
            errors.append(
                f"line {number}: {label} skill resource must name a child file "
                f"under an expected skill: {path}"
            )
        elif parts[0] != "skills" and len(parts) < 2:
            errors.append(
                f"line {number}: {label} resource must name a child file: {path}"
            )
        elif path.endswith("/SKILL.md"):
            errors.append(f"line {number}: SKILL.md belongs to the skill manifest: {path}")
    mappings.append((source, publish))

sources = [item[0] for item in mappings]
publishes = [item[1] for item in mappings]
if publishes != sorted(publishes):
    errors.append("resource publish paths are not bytewise sorted")
if len(sources) != len(set(sources)):
    errors.append("resource source paths contain duplicates")
if len(publishes) != len(set(publishes)):
    errors.append("resource publish paths contain duplicates")
if errors:
    sys.stderr.write("; ".join(errors) + "\n")
    raise SystemExit(1)
Path(sys.argv[2]).write_text("".join(f"{path}\n" for path in sorted(sources)))
Path(sys.argv[3]).write_text("".join(f"{path}\n" for path in publishes))
print(*(f"{source}\t{publish}" for source, publish in mappings), sep="\n")
PY
  then
    pass "resource manifest source/publish mappings are normalized, unique, and sorted"
  else
    fail "resource manifest is invalid: $(tr '\n' ';' < "$RESOURCE_MANIFEST_ERROR")"
    : > "$DECLARED_RESOURCES_FILE"
  fi
fi

{
  find "$SOURCE_DIR" -type f ! -name SKILL.md -print
  [ ! -d "$SOURCE_BUNDLE/references" ] || find "$SOURCE_BUNDLE/references" -type f -print
  [ ! -d "$SOURCE_BUNDLE/runtime" ] || find "$SOURCE_BUNDLE/runtime" -type f -print
} | sed "s#^$SOURCE_BUNDLE/##" | LC_ALL=C sort > "$ACTUAL_SOURCE_RESOURCES_FILE"

assert_eq "$(cat "$ACTUAL_SOURCE_RESOURCES_FILE")" "$(cat "$DECLARED_RESOURCE_SOURCES_FILE")" \
  "resource manifest exactly matches all publishable non-SKILL source files"

for resource in "${REQUIRED_RESOURCES[@]}"; do
  if grep -Fqx "$resource" "$DECLARED_RESOURCES_FILE"; then
    pass "resource manifest declares '$resource'"
    source_resource=$(awk -F '\t' -v publish="$resource" '$2 == publish { print $1; exit }' \
      "$DECLARED_RESOURCE_MAPPINGS_FILE")
    assert_file "$SOURCE_BUNDLE/$source_resource" \
      "required source resource '$source_resource' publishes as '$resource'"
  else
    fail "resource manifest omits required path '$resource'"
  fi
done

{
  while IFS= read -r skill; do
    [ -n "$skill" ] && printf 'skills/%s/SKILL.md\n' "$skill"
  done < "$EXPECTED_SKILLS_FILE"
  cat "$DECLARED_RESOURCES_FILE"
} | LC_ALL=C sort -u > "$EXPECTED_INVENTORY_FILE"

assert_directory() {
  # assert_directory <path> <msg>
  local path="$1" msg="$2"
  if [ -d "$path" ]; then
    pass "$msg"
  else
    fail "$msg (not a directory: '$path')"
  fi
}

validate_inventory() {
  # validate_inventory <bundle-root> <label>
  local bundle="$1" label="$2" output actual
  actual="$bundle/$INVENTORY_NAME"
  [ -r "$actual" ] || return 0 # 存在性由呼叫端的 assert_file 回報。

  if output="$(python3 - "$bundle" "$actual" "$EXPECTED_INVENTORY_FILE" 2>&1 <<'PY'
from pathlib import Path, PurePosixPath
import os
import sys

bundle = Path(sys.argv[1]).resolve()
inventory = Path(sys.argv[2])
expected_file = Path(sys.argv[3])
paths = inventory.read_text(encoding="utf-8").splitlines()
expected = expected_file.read_text(encoding="utf-8").splitlines()
errors = []

if not paths:
    errors.append("inventory is empty")
if paths != sorted(paths):
    errors.append("inventory is not bytewise sorted")
if len(paths) != len(set(paths)):
    errors.append("inventory contains duplicate paths")
if paths != expected:
    missing = sorted(set(expected) - set(paths))
    extra = sorted(set(paths) - set(expected))
    if missing:
        errors.append("missing generated paths: " + ", ".join(missing))
    if extra:
        errors.append("unexpected generated paths: " + ", ".join(extra))

for value in paths:
    pure = PurePosixPath(value)
    parts = value.split("/")
    if pure.is_absolute() or value.startswith("~") or any(part in ("", ".", "..") for part in parts):
        errors.append(f"unsafe inventory path: {value}")
        continue
    target = bundle.joinpath(*parts)
    try:
        resolved = target.resolve(strict=True)
    except FileNotFoundError:
        errors.append(f"inventory path is missing: {value}")
        continue
    if os.path.commonpath((str(bundle), str(resolved))) != str(bundle):
        errors.append(f"inventory path escapes bundle root: {value}")
    elif not resolved.is_file():
        errors.append(f"inventory path is not a file: {value}")

if errors:
    sys.stderr.write("; ".join(errors))
    raise SystemExit(1)
PY
)"; then
    pass "$label ownership inventory is exact, sorted, safe, and complete"
  else
    fail "$label ownership inventory is invalid: $output"
  fi
}

validate_owned_skill_files() {
  # validate_owned_skill_files <bundle-root> <label>
  local bundle="$1" label="$2" output
  if output="$(python3 - "$bundle" "$EXPECTED_SKILLS_FILE" \
      "$EXPECTED_INVENTORY_FILE" 2>&1 <<'PY'
from pathlib import Path
import sys

bundle = Path(sys.argv[1])
skills = Path(sys.argv[2]).read_text(encoding="utf-8").splitlines()
expected = {
    path
    for path in Path(sys.argv[3]).read_text(encoding="utf-8").splitlines()
    if path.startswith("skills/")
}
actual = set()
for skill in skills:
    root = bundle / "skills" / skill
    if not root.is_dir():
        continue
    for path in root.rglob("*"):
        if path.is_file() or path.is_symlink():
            actual.add(path.relative_to(bundle).as_posix())

missing = sorted(expected - actual)
extra = sorted(actual - expected)
errors = []
if missing:
    errors.append("missing owned skill files: " + ", ".join(missing))
if extra:
    errors.append("extra owned skill files: " + ", ".join(extra))
if errors:
    sys.stderr.write("; ".join(errors))
    raise SystemExit(1)
PY
)"; then
    pass "$label expected skill directories contain exactly the manifest-owned files"
  else
    fail "$label expected skill directory recursive parity failed: $output"
  fi
}

validate_markdown_links() {
  # validate_markdown_links <bundle-root> <label>
  local bundle="$1" label="$2" output
  if output="$(python3 - "$bundle" "$EXPECTED_SKILLS_FILE" 2>&1 <<'PY'
from pathlib import Path
from urllib.parse import unquote, urlsplit
import os
import re
import sys

bundle = Path(sys.argv[1]).resolve()
expected = Path(sys.argv[2]).read_text(encoding="utf-8").splitlines()
errors = []
link_re = re.compile(r"\[[^\]]*\]\(([^)\s]+)")

for skill in expected:
    document = bundle / "skills" / skill / "SKILL.md"
    if not document.is_file():
        errors.append(f"missing SKILL.md: skills/{skill}/SKILL.md")
        continue
    text = document.read_text(encoding="utf-8")
    for raw in link_re.findall(text):
        value = raw.strip("<>")
        parsed = urlsplit(value)
        if parsed.scheme or parsed.netloc or value.startswith(("/", "#", "~")):
            continue
        relative = unquote(parsed.path)
        target = (document.parent / relative).resolve()
        if os.path.commonpath((str(bundle), str(target))) != str(bundle):
            errors.append(f"skills/{skill}/SKILL.md link escapes bundle: {value}")
        elif not target.exists():
            errors.append(f"skills/{skill}/SKILL.md has missing relative link: {value}")

if errors:
    sys.stderr.write("; ".join(errors))
    raise SystemExit(1)
PY
)"; then
    pass "$label skill-relative Markdown links all resolve inside the bundle"
  else
    fail "$label has broken skill-relative Markdown links: $output"
  fi
}

assert_bundle_contract() {
  # assert_bundle_contract <bundle-root> <label>
  local bundle="$1" label="$2" actual_skills source_resource publish_resource

  assert_directory "$bundle/skills" "$label contains skills/"
  assert_directory "$bundle/references" "$label contains references/"
  assert_directory "$bundle/bin" "$label contains bin/"
  assert_file "$bundle/$INVENTORY_NAME" "$label contains $INVENTORY_NAME"

  if [ -d "$bundle/skills" ]; then
    actual_skills="$(find "$bundle/skills" -mindepth 1 -maxdepth 1 -type d -print | sed 's#.*/##' | LC_ALL=C sort)"
  else
    actual_skills=""
  fi
  # spectra-scenario: codex-native-plugin / Fresh full-bundle regeneration matches committed outputs / both bundles hold every shipped skill
  assert_eq "$(cat "$EXPECTED_SKILLS_FILE")" "$actual_skills" "$label contains exactly the manifest-listed skill directories"

  while IFS=$'\t' read -r source_resource publish_resource; do
    [ -n "$source_resource" ] && [ -n "$publish_resource" ] || continue
    assert_file "$bundle/$publish_resource" "$label contains manifest resource '$publish_resource'"
    if [ -r "$SOURCE_BUNDLE/$source_resource" ] && [ -r "$bundle/$publish_resource" ]; then
      if cmp -s "$SOURCE_BUNDLE/$source_resource" "$bundle/$publish_resource"; then
        pass "$label resource '$publish_resource' is byte-identical to source '$source_resource'"
      else
        fail "$label resource '$publish_resource' differs from its hand-maintained source '$source_resource'"
      fi
    fi
  done < "$DECLARED_RESOURCE_MAPPINGS_FILE"

  # manifest 尚未存在時仍要精確指出已知缺口，不能因 declared set 為空而跳過。
  for resource in "${REQUIRED_RESOURCES[@]}"; do
    assert_file "$bundle/$resource" "$label contains required resource '$resource'"
  done

  validate_inventory "$bundle" "$label"
  validate_owned_skill_files "$bundle" "$label"
  validate_markdown_links "$bundle" "$label"
}

compare_bundle_files() {
  # compare_bundle_files <expected-bundle> <actual-bundle> <label>
  local expected_bundle="$1" actual_bundle="$2" label="$3" path mismatches=0

  if [ -r "$expected_bundle/$INVENTORY_NAME" ] && [ -r "$actual_bundle/$INVENTORY_NAME" ]; then
    if cmp -s "$expected_bundle/$INVENTORY_NAME" "$actual_bundle/$INVENTORY_NAME"; then
      pass "$label ownership inventories are byte-identical"
    else
      fail "$label ownership inventories differ"
    fi
  fi

  while IFS= read -r path; do
    [ -n "$path" ] || continue
    if [ ! -r "$expected_bundle/$path" ] || [ ! -r "$actual_bundle/$path" ]; then
      fail "$label cannot compare missing generated path '$path'"
      mismatches=$((mismatches + 1))
    elif ! cmp -s "$expected_bundle/$path" "$actual_bundle/$path"; then
      fail "$label generated path differs: $path"
      mismatches=$((mismatches + 1))
    fi
  done < "$EXPECTED_INVENTORY_FILE"

  [ "$mismatches" -ne 0 ] || pass "$label all inventory-owned files are byte-identical"
}

# ── 每個預期 skill 都有鏡像,且轉換性質成立 ──────────────────────
for skill in "${EXPECTED[@]}"; do
  src="$SOURCE_DIR/$skill/SKILL.md"
  mirror="$MIRROR_DIR/$skill/SKILL.md"

  assert_file "$mirror" "mirror exists for '$skill'"
  [ -r "$mirror" ] || continue

  # name 欄位必須與來源一致——轉換不得改動 skill 的識別。
  src_name=$(awk '/^---$/{c++; next} c==1 && /^name:/{sub(/^name:[[:space:]]*/,""); print; exit}' "$src")
  mir_name=$(awk '/^---$/{c++; next} c==1 && /^name:/{sub(/^name:[[:space:]]*/,""); print; exit}' "$mirror")
  assert_eq "$src_name" "$mir_name" "'$skill' name field preserved"
  assert_eq "$skill" "$mir_name" "'$skill' name field matches its directory"

  # frontmatter 欄位一律保留（含 allowed-tools）。保留最多是被 Codex 忽略,
  # 移除則在 Codex 其實支援時等於放寬權限 —— 取安全側。這條直接比對欄位集合,
  # 不經過 generator,所以 generator 日後開始刪欄位時這裡會紅。
  src_keys=$(awk '/^---$/{c++; next} c==1 && /^[a-zA-Z][a-zA-Z0-9_-]*:/{sub(/:.*/,""); print}' "$src" | sort | tr '\n' ' ')
  mir_keys=$(awk '/^---$/{c++; next} c==1 && /^[a-zA-Z][a-zA-Z0-9_-]*:/{sub(/:.*/,""); print}' "$mirror" | sort | tr '\n' ' ')
  assert_eq "$src_keys" "$mir_keys" "'$skill' frontmatter keys preserved"

  # frontmatter 必須仍是合法 YAML（marker 插錯位置最典型的後果就是壞掉的 YAML）。
  python3 - "$mirror" <<'PY' >/dev/null 2>&1 && pass "'$skill' frontmatter still parses as a YAML block" || fail "'$skill' frontmatter is malformed (marker inserted in the wrong place?)"
import re, sys
t = open(sys.argv[1], encoding="utf-8").read()
m = re.match(r"\A---\n(.*?\n)---\n", t, flags=re.DOTALL)
sys.exit(0 if m and "name:" in m.group(1) else 1)
PY

  # 前綴必須改寫乾淨——殘留一處，Codex 使用者就會照著打一個不存在的命令。
  if grep -qF "$CLAUDE_NAMESPACE" "$mirror"; then
    fail "'$skill' mirror still contains Claude namespace '$CLAUDE_NAMESPACE'"
  else
    pass "'$skill' mirror has no Claude namespace residue"
  fi

  if grep -qF "$CODEX_NAMESPACE_PREFIX" "$mirror"; then
    pass "'$skill' mirror uses Codex namespace '${CODEX_NAMESPACE_PREFIX}*'"
  else
    fail "'$skill' mirror has no '${CODEX_NAMESPACE_PREFIX}*' reference"
  fi

  # glob 形式（`/codex-pro:*`）若走具名 regex 會變成 `$*` —— 既不是 Codex 的
  # skill 命名空間,又會被讀成 shell 的 `$*`。正確對應是 `$codex-*`。
  if grep -qF '$*' "$mirror"; then
    fail "'$skill' mirror contains bare '\$*' (glob prefix mis-rewritten; want '\$codex-*')"
  else
    pass "'$skill' mirror has no bare '\$*' glob artifact"
  fi

  # generated-marker 是防手改的唯一提示——沒有它，下一個人會直接編輯生成檔。
  assert_contains "$(cat "$mirror")" "$GENERATED_MARKER" "'$skill' mirror carries generated marker"
done

# ── codex-setup 的具名特例 ───────────────────────────────────────
# 兩個 host 都從 skill 自己的位置定位 bundled runtime（#15）。Claude Code 版另有
# 專用的 manifest self-check（五項檢查）；Codex 生成版以 native markers 判斷套件
# 完整性，檢查是四項（OAuth、producer runtime、visual-xval 前置需求、登入方式）。
SETUP_MIRROR="$MIRROR_DIR/codex-setup/SKILL.md"
if [ -r "$SETUP_MIRROR" ]; then
  # 掃描列表只放 Codex 生成版不得依賴的 Claude-only token 與過期報表契約。
  for token in "CLAUDE_PLUGIN_ROOT" ".claude-plugin" "/plugin update" "五項" "<Check 3" "Check 5"; do
    if grep -qF "$token" "$SETUP_MIRROR"; then
      fail "codex-setup mirror still references Claude-only '$token'"
    else
      pass "codex-setup mirror has no '$token' residue"
    fi
  done

  # Codex 本身有原生 plugin manifest；這裡只是不沿用 Claude Code 專用 self-check。
  if grep -qF "Claude Code 專用 manifest self-check 已由 Codex bundle 完整性檢查取代" "$SETUP_MIRROR"; then
    pass "codex-setup mirror explains the native bundle integrity replacement"
  else
    fail "codex-setup mirror does not explain its native bundle integrity check"
  fi

  if grep -qF "按順序執行以下四項檢查" "$SETUP_MIRROR" && grep -qF "四項檢查完成後" "$SETUP_MIRROR"; then
    pass "codex-setup mirror's report contract says four checks"
  else
    fail "codex-setup mirror does not state the four-check contract"
  fi
fi

# ── 無我們擁有的孤兒鏡像 ─────────────────────────────────────────
# 來源刪掉某個 skill 時，鏡像若不同步刪除就會留下一個叫得出但已廢棄的命令。
# 只管「帶 generated marker」的目錄 —— 別人手寫放進 .codex/skills/ 的 skill
# 不是本專案的產物,本測試無權對它有意見。
if [ -d "$MIRROR_DIR" ]; then
  orphans=0
  while IFS= read -r d; do
    name="$(basename "$d")"
    expected=0
    for skill in "${EXPECTED[@]}"; do [ "$skill" = "$name" ] && expected=1 && break; done
    [ "$expected" -eq 1 ] && continue
    if [ -f "$d/SKILL.md" ] && grep -qF "$GENERATED_MARKER" "$d/SKILL.md"; then
      fail "orphan generated mirror '$name' is not in the manifest"
      orphans=$((orphans + 1))
    fi
  done < <(find "$MIRROR_DIR" -mindepth 1 -maxdepth 1 -type d | sort)
  [ "$orphans" -eq 0 ] && pass "no orphan generated mirrors"
fi

# ── 兩份 committed 完整 bundle ───────────────────────────────────
# .codex/ 是 repo-local Codex bundle；repo root 同時是 marketplace 安裝的
# native plugin payload。兩者都必須完整，不能再只有前者的 SKILL.md。
assert_bundle_contract "$DOT_CODEX_BUNDLE" ".codex bundle"
assert_bundle_contract "$ROOT_BUNDLE" "repository-root bundle"
compare_bundle_files "$DOT_CODEX_BUNDLE" "$ROOT_BUNDLE" "committed bundle parity"

# ── 核心：現存鏡像 == 重新生成的結果 ─────────────────────────────
# 這條同時證明兩件事：腳本冪等，且落在 repo 裡的產物確實是最新來源產生的。
# 任何人改了來源卻忘了重跑，或直接手改生成檔，這裡就會紅。
#
# 生成到暫存目錄再比對，不動 committed 產物——用 git status 判斷會在「產物尚未
# 提交」的首次執行必然誤報，等於在最該通過的時刻是紅的。
if [ -x "$GENERATOR" ]; then
  # mktemp 失敗時 tmp_out 會是空字串。generator 現在對空的 --output 值是 fatal
  # 而非 fallback,但呼叫端自己也要擋 —— 兩層都擋才不會有人改了其中一邊就破功。
  tmp_out="$TEST_TMP_ROOT/skill-only"
  if ! mkdir -p -- "$tmp_out"; then
    fail "could not create a temporary directory for fresh regeneration"
  else
    if "$GENERATOR" --output "$tmp_out" >/dev/null 2>&1; then
      # 逐 skill 比對而非整樹 diff -r：整樹比對會把「別人手寫放在
      # .codex/skills/ 的 skill」判成差異,等於宣稱這個目錄只能有我們的東西。
      mismatched=0
      for skill in "${EXPECTED[@]}"; do
        if ! diff -q "$MIRROR_DIR/$skill/SKILL.md" "$tmp_out/$skill/SKILL.md" >/dev/null 2>&1; then
          fail "'$skill' mirror differs from fresh regeneration — run $GENERATOR and commit"
          diff -u "$MIRROR_DIR/$skill/SKILL.md" "$tmp_out/$skill/SKILL.md" >&2 || true
          mismatched=$((mismatched + 1))
        fi
      done
      if [ "$mismatched" -eq 0 ]; then
        pass "all mirrors match a fresh regeneration (not stale)"
      fi

      # 冪等：對同一個**非空**目錄再跑一次,結果必須不變。上面那次是寫進空目錄,
      # 證明不了「重複執行不會累積殘留」（舊檔沒清、孤兒沒刪都屬這類）。
      if "$GENERATOR" --output "$tmp_out" >/dev/null 2>&1; then
        rerun_ok=1
        for skill in "${EXPECTED[@]}"; do
          diff -q "$MIRROR_DIR/$skill/SKILL.md" "$tmp_out/$skill/SKILL.md" >/dev/null 2>&1 || rerun_ok=0
        done
        if [ "$rerun_ok" -eq 1 ]; then
          pass "generator is idempotent (second run over a non-empty dir is a no-op)"
        else
          fail "generator is not idempotent — second run changed the output"
        fi
      else
        fail "generator exited non-zero on a second run over a non-empty dir"
      fi

      # spectra-scenario: codex-native-plugin / Legacy skill-only caller remains valid / skill-only output holds every shipped skill
      skill_only_count="$(find "$tmp_out" -type f -name SKILL.md | wc -l | tr -d '[:space:]')"
      assert_eq "${#EXPECTED[@]}" "$skill_only_count" "legacy --output still writes one SKILL.md file per expected skill"
      assert_no_file "$tmp_out/$INVENTORY_NAME" "legacy --output remains skill-only (no bundle inventory)"
    else
      fail "generator exited non-zero when writing to a temp dir"
    fi
  fi
else
  fail "generator not executable: $GENERATOR"
fi

# ── 完整 --bundle-root：fresh parity、bounded cleanup、冪等 ───────────
if [ -x "$GENERATOR" ]; then
  FULL_BUNDLE="$TEST_TMP_ROOT/full bundle"
  if "$GENERATOR" --bundle-root "$FULL_BUNDLE" >/dev/null 2>&1; then
    pass "generator accepts --bundle-root for a path containing spaces"
    assert_bundle_contract "$FULL_BUNDLE" "fresh complete bundle"
    compare_bundle_files "$FULL_BUNDLE" "$DOT_CODEX_BUNDLE" "fresh bundle vs .codex"
    compare_bundle_files "$FULL_BUNDLE" "$ROOT_BUNDLE" "fresh bundle vs repository root"

    # 前一版 inventory 有、新 manifest 沒有，代表資源已從 generator 契約移除。
    # inventory 外另放一份檔案，重生後必須原封不動。
    if [ -r "$FULL_BUNDLE/$INVENTORY_NAME" ]; then
      mkdir -p -- "$FULL_BUNDLE/notes" "$FULL_BUNDLE/references" \
        "$FULL_BUNDLE/skills/codex-batch/references"
      printf '%s\n' 'keep-this-byte-for-byte' > "$FULL_BUNDLE/notes/unowned.txt"
      printf '%s\n' 'retired shared resource' > "$FULL_BUNDLE/references/retired-generated.txt"
      printf '%s\n' 'retired nested resource' > \
        "$FULL_BUNDLE/skills/codex-batch/references/retired-template.sh"
      {
        cat "$FULL_BUNDLE/$INVENTORY_NAME"
        printf '%s\n' \
          'references/retired-generated.txt' \
          'skills/codex-batch/references/retired-template.sh'
      } | LC_ALL=C sort -u > "$TEST_TMP_ROOT/prior-inventory"
      mv "$TEST_TMP_ROOT/prior-inventory" "$FULL_BUNDLE/$INVENTORY_NAME"

      if "$GENERATOR" --bundle-root "$FULL_BUNDLE" >/dev/null 2>&1; then
        assert_no_file "$FULL_BUNDLE/references/retired-generated.txt" \
          "rerun removes a stale shared resource owned by the prior inventory"
        assert_no_file "$FULL_BUNDLE/skills/codex-batch/references/retired-template.sh" \
          "rerun replaces an owned skill directory and removes stale nested resources"
        if [ "$(cat "$FULL_BUNDLE/notes/unowned.txt" 2>/dev/null)" = 'keep-this-byte-for-byte' ]; then
          pass "rerun preserves an unrelated file outside generated ownership"
        else
          fail "rerun changed or removed an unrelated file outside generated ownership"
        fi

        IDEMPOTENT_SNAPSHOT="$TEST_TMP_ROOT/idempotent snapshot"
        mkdir -p -- "$IDEMPOTENT_SNAPSHOT"
        cp -R "$FULL_BUNDLE/." "$IDEMPOTENT_SNAPSHOT/"
        if "$GENERATOR" --bundle-root "$FULL_BUNDLE" >/dev/null 2>&1; then
          if diff -r "$IDEMPOTENT_SNAPSHOT" "$FULL_BUNDLE" >/dev/null 2>&1; then
            pass "full bundle generation is byte-for-byte idempotent"
          else
            fail "full bundle generation changes files on an identical second run"
          fi
        else
          fail "generator exits non-zero on an identical second --bundle-root run"
        fi
      else
        fail "generator exits non-zero while cleaning a prior ownership inventory"
      fi
    else
      fail "ownership cleanup could not be exercised because the fresh inventory is missing"
    fi
  else
    fail "generator lacks a working --bundle-root complete-bundle interface"
  fi
fi

# ── A whole skill retired from the manifest (#14) ─────────────────
# The ownership inventory lists files only. Removing the stale files of a retired skill used to
# leave its directories behind, empty, and the exact skill-directory check above then failed on
# every later run. The generator now removes the directories a stale file leaves empty, walking
# up from the file and stopping below skills/, references/ and bin/.
if [ -x "$GENERATOR" ]; then
  RETIRED_BUNDLE="$TEST_TMP_ROOT/retired skill bundle"
  if "$GENERATOR" --bundle-root "$RETIRED_BUNDLE" >/dev/null 2>&1 \
      && [ -r "$RETIRED_BUNDLE/$INVENTORY_NAME" ]; then
    mkdir -p -- "$RETIRED_BUNDLE/skills/codex-retired/references/nested" \
      "$RETIRED_BUNDLE/references/retired-dir/deeper"
    printf '%s\n' '---' 'name: codex-retired' '---' "<!-- $GENERATED_MARKER -->" > \
      "$RETIRED_BUNDLE/skills/codex-retired/SKILL.md"
    printf '%s\n' 'retired nested resource' > \
      "$RETIRED_BUNDLE/skills/codex-retired/references/nested/template.sh"
    printf '%s\n' 'retired shared resource' > \
      "$RETIRED_BUNDLE/references/retired-dir/deeper/resource.txt"
    {
      cat "$RETIRED_BUNDLE/$INVENTORY_NAME"
      printf '%s\n' \
        'references/retired-dir/deeper/resource.txt' \
        'skills/codex-retired/SKILL.md' \
        'skills/codex-retired/references/nested/template.sh'
    } | LC_ALL=C sort -u > "$TEST_TMP_ROOT/retired-inventory"
    mv "$TEST_TMP_ROOT/retired-inventory" "$RETIRED_BUNDLE/$INVENTORY_NAME"

    if "$GENERATOR" --bundle-root "$RETIRED_BUNDLE" >/dev/null 2>&1; then
      assert_no_file "$RETIRED_BUNDLE/skills/codex-retired" \
        "rerun removes the directory of a skill retired from the manifest"
      assert_eq "$(cat "$EXPECTED_SKILLS_FILE")" \
        "$(find "$RETIRED_BUNDLE/skills" -mindepth 1 -maxdepth 1 -type d -print | sed 's#.*/##' | LC_ALL=C sort)" \
        "bundle holds exactly the expected skill directories after a skill is retired"
      assert_no_file "$RETIRED_BUNDLE/references/retired-dir" \
        "rerun removes the directories a retired shared resource leaves empty"
      assert_directory "$RETIRED_BUNDLE/references" \
        "rerun keeps the references/ ownership root"
    else
      fail "generator exits non-zero while cleaning a retired skill"
    fi

    # A retired skill directory that also holds a file the inventory does not list: the owned
    # file goes, the other file and the directories on its path stay.
    mkdir -p -- "$RETIRED_BUNDLE/skills/codex-retired-kept/notes" \
      "$RETIRED_BUNDLE/skills/codex-retired-kept/references"
    printf '%s\n' '---' 'name: codex-retired-kept' '---' "<!-- $GENERATED_MARKER -->" > \
      "$RETIRED_BUNDLE/skills/codex-retired-kept/SKILL.md"
    printf '%s\n' 'retired nested resource' > \
      "$RETIRED_BUNDLE/skills/codex-retired-kept/references/template.sh"
    printf '%s\n' 'keep-this-byte-for-byte' > \
      "$RETIRED_BUNDLE/skills/codex-retired-kept/notes/mine.txt"
    {
      cat "$RETIRED_BUNDLE/$INVENTORY_NAME"
      printf '%s\n' \
        'skills/codex-retired-kept/SKILL.md' \
        'skills/codex-retired-kept/references/template.sh'
    } | LC_ALL=C sort -u > "$TEST_TMP_ROOT/retired-inventory"
    mv "$TEST_TMP_ROOT/retired-inventory" "$RETIRED_BUNDLE/$INVENTORY_NAME"

    if "$GENERATOR" --bundle-root "$RETIRED_BUNDLE" >/dev/null 2>&1; then
      assert_no_file "$RETIRED_BUNDLE/skills/codex-retired-kept/SKILL.md" \
        "rerun removes the owned file of a retired skill that also holds another file"
      assert_no_file "$RETIRED_BUNDLE/skills/codex-retired-kept/references" \
        "rerun removes the emptied subdirectory of that retired skill"
      assert_eq 'keep-this-byte-for-byte' \
        "$(cat "$RETIRED_BUNDLE/skills/codex-retired-kept/notes/mine.txt" 2>/dev/null)" \
        "rerun preserves a file the inventory does not list inside a retired skill directory"
    else
      fail "generator exits non-zero while cleaning a retired skill that holds another file"
    fi
  else
    fail "retired-skill cleanup could not be exercised because no fresh bundle was generated"
  fi

  # The walk itself, run on its own: it stops below an ownership root even when the root ends
  # up empty, stops at a directory that still holds something, and leaves a symlink alone.
  PRUNE_FUNCTION="$(sed -n '/^prune_empty_parents() {$/,/^}$/p' "$GENERATOR")"
  if [ -n "$PRUNE_FUNCTION" ]; then
    PRUNE_BUNDLE="$TEST_TMP_ROOT/prune walk bundle"
    PRUNE_EXTERNAL="$TEST_TMP_ROOT/prune walk external"
    mkdir -p -- "$PRUNE_BUNDLE/bin/empty/deeper" "$PRUNE_BUNDLE/references/held/empty" \
      "$PRUNE_BUNDLE/skills" "$PRUNE_EXTERNAL/empty"
    printf '%s\n' 'held' > "$PRUNE_BUNDLE/references/held/other.txt"
    ln -s -- "$PRUNE_EXTERNAL" "$PRUNE_BUNDLE/skills/link"
    (
      eval "$PRUNE_FUNCTION"
      prune_empty_parents "$PRUNE_BUNDLE" 'bin/empty/deeper/file'
      prune_empty_parents "$PRUNE_BUNDLE" 'bin/file'
      prune_empty_parents "$PRUNE_BUNDLE" 'references/held/empty/file'
      prune_empty_parents "$PRUNE_BUNDLE" 'skills/link/empty/file'
    ) >/dev/null 2>&1
    assert_no_file "$PRUNE_BUNDLE/bin/empty" "the walk removes every empty directory below the root"
    assert_directory "$PRUNE_BUNDLE/bin" "the walk keeps an ownership root that ended up empty"
    assert_no_file "$PRUNE_BUNDLE/references/held/empty" \
      "the walk removes the empty directory under a directory that holds a file"
    assert_eq 'held' "$(cat "$PRUNE_BUNDLE/references/held/other.txt" 2>/dev/null)" \
      "the walk stops at a directory that still holds a file"
    assert_directory "$PRUNE_EXTERNAL/empty" "the walk does not go through a symlinked directory"
  else
    fail "generator defines prune_empty_parents"
  fi
fi

# ── 拒絕不安全的輸出目的地 ───────────────────────────────────────
# generator 會在輸出目錄內 rm -rf 孤兒。目的地被指到 repo root 時,那個迴圈會
# 把 .git/、plugins/、scripts/ 一併當孤兒 —— 破壞不可逆,所以必須擋在刪除之前。
if [ -x "$GENERATOR" ]; then
  assert_bundle_destination_rejected() {
    local raw="$1" expected_class="$2" label="$3" status=0 output
    output=$("$GENERATOR" --bundle-root "$raw" 2>&1) || status=$?
    if [ "$status" -eq 0 ]; then
      fail "generator refuses $label as a complete-bundle destination"
      return
    fi
    pass "generator refuses $label as a complete-bundle destination"
    assert_contains "$output" "$expected_class" \
      "generator names the rejected $label destination class"
  }

  assert_bundle_destination_rejected "/" "literal filesystem root" "filesystem root"

  if [ -n "${HOME:-}" ] && [ -d "$HOME" ]; then
    assert_bundle_destination_rejected "$HOME" "current-user home" "current-user home"
  else
    fail "generator current-user home rejection test has a resolvable HOME"
  fi

  assert_bundle_destination_rejected "" "--bundle-root was given an empty value" \
    "empty --bundle-root value"

  if "$GENERATOR" --output "$REPO_ROOT" >/dev/null 2>&1; then
    fail "generator accepted the repo root as output dir (would rm -rf real content)"
  else
    pass "generator refuses the repo root as output dir"
  fi

  if "$GENERATOR" --output "" >/dev/null 2>&1; then
    fail "generator accepted an empty --output value (would silently write to .codex/skills)"
  else
    pass "generator refuses an empty --output value"
  fi

  # Skill names become child paths. Duplicate or multi-component entries must
  # fail before the output root receives any generated file.
  MANIFEST_REPO="$TEST_TMP_ROOT/manifest validation repo"
  mkdir -p -- "$MANIFEST_REPO/plugins"
  if cp -R "$REPO_ROOT/scripts" "$MANIFEST_REPO/scripts" \
      && cp -R "$SOURCE_BUNDLE" "$MANIFEST_REPO/plugins/codex-pro"; then
    # Python leaves __pycache__ next to bundled scripts it imports. It is not a resource, and it used
    # to stop the generator in the middle of a change (codex-pro#23 verify round 3, L16).
    PYC_DIR="$MANIFEST_REPO/plugins/codex-pro/skills/codex-visual-xval/scripts/__pycache__"
    mkdir -p -- "$PYC_DIR" && : > "$PYC_DIR/xval.cpython-314.pyc"
    PYC_OUTPUT="$MANIFEST_REPO/pyc output"
    PYC_STATUS=0
    PYC_TEXT=$("$MANIFEST_REPO/scripts/generate-codex-skills.sh" --output "$PYC_OUTPUT" 2>&1) || PYC_STATUS=$?
    assert_eq 0 "$PYC_STATUS" "a __pycache__ left in the source tree does not stop the generator"

    # #13: a Claude-only phrase that no rule converts must stop the generation, whichever skill it
    # is in, and the message must say what to do. Each case adds one line to a source skill.
    residue_case() {   # residue_case <skill> <line added to the source> <label in the message> <test name>
      local skill_file="$MANIFEST_REPO/plugins/codex-pro/skills/$1/SKILL.md" status=0 text
      cp -- "$skill_file" "$TEST_TMP_ROOT/residue-keep.md"
      printf '\n%s\n' "$2" >>"$skill_file"
      text=$("$MANIFEST_REPO/scripts/generate-codex-skills.sh" --output "$MANIFEST_REPO/residue output" 2>&1) || status=$?
      cp -- "$TEST_TMP_ROOT/residue-keep.md" "$skill_file"
      if [ "$status" -ne 0 ] && printf '%s' "$text" | grep -qF "host residue ($3)" \
         && printf '%s' "$text" | grep -qF "Host wording (#13)"; then
        pass "$4"
      else
        fail "$4 (status=$status): $text"
      fi
    }
    residue_case codex-status 'Use the Agent tool for this.' "Agent tool" "residue gate: a Claude Code tool name stops the generation"
    residue_case codex-result '在 Claude Code 裡會看到表格。' "Claude Code" "residue gate: the host's name stops the generation"
    residue_case codex-batch 'Start it with `run_in_background`.' "run_in_background" "residue gate: a Claude Code tool option stops the generation"
    residue_case codex-config '問題用 AskUserQuestion 提出。' "AskUserQuestion" "residue gate: a Claude Code question tool stops the generation"
    residue_case codex-cancel 'See /codex-pro:codex-status / :codex-result.' "skill name without its prefix" "residue gate: a skill name fragment stops the generation"
    residue_case codex-review 'Claude 會替你重試。' "Claude as the host" "residue gate: the host model's name stops the generation outside visual-xval"
    assert_eq 0 "$(find "$PYC_OUTPUT" -name '*.pyc' -print 2>/dev/null | wc -l | tr -d '[:space:]')" \
      "no bytecode reaches the generated skills"
    rm -rf -- "$PYC_DIR" "$PYC_OUTPUT"
    MANIFEST_OUTPUT="$MANIFEST_REPO/output"
    duplicate_skill="${EXPECTED[0]}"
    printf '%s\n' "$duplicate_skill" >> "$MANIFEST_REPO/scripts/codex-skills.manifest"
    MANIFEST_STATUS=0
    MANIFEST_OUTPUT_TEXT=$("$MANIFEST_REPO/scripts/generate-codex-skills.sh" \
      --output "$MANIFEST_OUTPUT" 2>&1) || MANIFEST_STATUS=$?
    if [ "$MANIFEST_STATUS" -ne 0 ]; then
      pass "generator rejects duplicate expected skill names"
    else
      fail "generator accepted a duplicate expected skill name"
    fi
    assert_contains "$MANIFEST_OUTPUT_TEXT" "duplicate skill names" \
      "duplicate skill rejection names the manifest class"
    assert_eq 0 "$(find "$MANIFEST_OUTPUT" -type f -print 2>/dev/null | wc -l | tr -d '[:space:]')" \
      "duplicate skill manifest is rejected before generated output"

    cp "$MANIFEST" "$MANIFEST_REPO/scripts/codex-skills.manifest"
    printf '%s\n' '../escape' >> "$MANIFEST_REPO/scripts/codex-skills.manifest"
    MANIFEST_STATUS=0
    MANIFEST_OUTPUT_TEXT=$("$MANIFEST_REPO/scripts/generate-codex-skills.sh" \
      --output "$MANIFEST_OUTPUT" 2>&1) || MANIFEST_STATUS=$?
    if [ "$MANIFEST_STATUS" -ne 0 ]; then
      pass "generator rejects unsafe multi-component skill names"
    else
      fail "generator accepted an unsafe multi-component skill name"
    fi
    assert_contains "$MANIFEST_OUTPUT_TEXT" "unsafe skill name" \
      "unsafe skill rejection names the manifest class"
    assert_eq 0 "$(find "$MANIFEST_OUTPUT" -type f -print 2>/dev/null | wc -l | tr -d '[:space:]')" \
      "unsafe skill manifest is rejected before generated output"

    cp "$MANIFEST" "$MANIFEST_REPO/scripts/codex-skills.manifest"
    python3 - "$MANIFEST_REPO/scripts/codex-bundle-resources.manifest" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
source = "skills/codex-batch/references/script-template.sh"
replacement = source + " skills/codex-review"
if text.count(source) != 1:
    raise SystemExit("fixture could not locate the batch resource mapping")
path.write_text(text.replace(source, replacement), encoding="utf-8")
PY
    RESOURCE_SHAPE_OUTPUT="$MANIFEST_REPO/resource shape bundle"
    RESOURCE_SHAPE_STATUS=0
    RESOURCE_SHAPE_TEXT=$("$MANIFEST_REPO/scripts/generate-codex-skills.sh" \
      --bundle-root "$RESOURCE_SHAPE_OUTPUT" 2>&1) || RESOURCE_SHAPE_STATUS=$?
    if [ "$RESOURCE_SHAPE_STATUS" -ne 0 ]; then
      pass "generator rejects a resource publish path that names an expected skill directory"
    else
      fail "generator accepted a resource publish path that names an expected skill directory"
    fi
    assert_contains "$RESOURCE_SHAPE_TEXT" "skill resource must name a child file" \
      "resource publish shape rejection names the skill-directory class"
    if [ ! -e "$RESOURCE_SHAPE_OUTPUT/$INVENTORY_NAME" ]; then
      pass "invalid resource publish shape is rejected before bundle inventory is written"
    else
      fail "invalid resource publish shape wrote a bundle ownership inventory"
    fi

    # SKILL.md is executable instruction content. The hand-maintained source
    # must be a regular in-bundle file, never a symlink to arbitrary content
    # outside the package tree.
    cp "$RESOURCE_MANIFEST" "$MANIFEST_REPO/scripts/codex-bundle-resources.manifest"
    SOURCE_LINK_SKILL="${EXPECTED[0]}"
    SOURCE_LINK_EXTERNAL="$MANIFEST_REPO/external source SKILL.md"
    cp "$SOURCE_DIR/$SOURCE_LINK_SKILL/SKILL.md" "$SOURCE_LINK_EXTERNAL"
    rm -f "$MANIFEST_REPO/plugins/codex-pro/skills/$SOURCE_LINK_SKILL/SKILL.md"
    ln -s "$SOURCE_LINK_EXTERNAL" \
      "$MANIFEST_REPO/plugins/codex-pro/skills/$SOURCE_LINK_SKILL/SKILL.md"
    SOURCE_LINK_OUTPUT="$MANIFEST_REPO/source symlink output"
    SOURCE_LINK_STATUS=0
    SOURCE_LINK_TEXT=$("$MANIFEST_REPO/scripts/generate-codex-skills.sh" \
      --output "$SOURCE_LINK_OUTPUT" 2>&1) || SOURCE_LINK_STATUS=$?
    if [ "$SOURCE_LINK_STATUS" -ne 0 ]; then
      pass "generator rejects a source SKILL.md symlink escape"
    else
      fail "generator followed a source SKILL.md symlink escape"
    fi
    assert_contains "$SOURCE_LINK_TEXT" "unsafe source skill" \
      "source SKILL.md symlink rejection names the source class"
    assert_eq 0 \
      "$(find "$SOURCE_LINK_OUTPUT" -type f -print 2>/dev/null | wc -l | tr -d '[:space:]')" \
      "source SKILL.md symlink is rejected before generated output"
  else
    fail "could not create isolated source fixture for skill manifest validation"
  fi
fi

# ── Verification findings：isolated RED fixtures ──────────────────
# 這些 fixture 會刻意建立 symlink、額外 owned 檔案與損壞的第二目的地；全部只在
# TEST_TMP_ROOT 或 repo copy 內執行。recursive-parity fixture 會在隔離 repo 內再跑
# 本測試一次，因此用環境旗標避免 fixture 自己遞迴建立下一層 fixture。
if [ "${CODEX_PARITY_ISOLATED_RUN:-0}" != "1" ] && [ -x "$GENERATOR" ]; then
  SYMLINK_SKILL="${EXPECTED[0]}"

  # --output 的 expected skill child 本身若是 symlink，generator 不得跟隨它把
  # SKILL.md 寫到 validated output root 外，也不得先生成其他 expected skills。
  CHILD_LINK_OUTPUT="$TEST_TMP_ROOT/output child symlink"
  CHILD_LINK_EXTERNAL="$TEST_TMP_ROOT/output child external"
  mkdir -p -- "$CHILD_LINK_OUTPUT" "$CHILD_LINK_EXTERNAL"
  printf '%s\n' 'child-link-external-sentinel' > "$CHILD_LINK_EXTERNAL/SKILL.md"
  ln -s -- "$CHILD_LINK_EXTERNAL" "$CHILD_LINK_OUTPUT/$SYMLINK_SKILL"

  CHILD_LINK_STATUS=0
  "$GENERATOR" --output "$CHILD_LINK_OUTPUT" >/dev/null 2>&1 || CHILD_LINK_STATUS=$?
  if [ "$CHILD_LINK_STATUS" -ne 0 ]; then
    pass "legacy --output rejects an expected skill child symlink"
  else
    fail "legacy --output followed an expected skill child symlink (exit 0)"
  fi
  if [ "$(cat "$CHILD_LINK_EXTERNAL/SKILL.md" 2>/dev/null)" = \
       'child-link-external-sentinel' ]; then
    pass "expected skill child symlink rejection preserves the external target"
  else
    fail "legacy --output modified the external target through an expected skill child symlink"
  fi
  assert_eq 0 \
    "$(find "$CHILD_LINK_OUTPUT" -type f -print | wc -l | tr -d '[:space:]')" \
    "expected skill child symlink is rejected before any in-root generated file"

  # expected directory是正常目錄但 SKILL.md 是 symlink 時也一樣：不得覆寫外部
  # 檔案，且 validation 必須發生在其他 skill 被寫入之前。
  SKILL_LINK_OUTPUT="$TEST_TMP_ROOT/output SKILL symlink"
  SKILL_LINK_EXTERNAL="$TEST_TMP_ROOT/output SKILL external.md"
  mkdir -p -- "$SKILL_LINK_OUTPUT/$SYMLINK_SKILL"
  printf '%s\n' 'skill-link-external-sentinel' > "$SKILL_LINK_EXTERNAL"
  ln -s -- "$SKILL_LINK_EXTERNAL" "$SKILL_LINK_OUTPUT/$SYMLINK_SKILL/SKILL.md"

  SKILL_LINK_STATUS=0
  "$GENERATOR" --output "$SKILL_LINK_OUTPUT" >/dev/null 2>&1 || SKILL_LINK_STATUS=$?
  if [ "$SKILL_LINK_STATUS" -ne 0 ]; then
    pass "legacy --output rejects an expected SKILL.md symlink"
  else
    fail "legacy --output followed an expected SKILL.md symlink (exit 0)"
  fi
  if [ "$(cat "$SKILL_LINK_EXTERNAL" 2>/dev/null)" = \
       'skill-link-external-sentinel' ]; then
    pass "expected SKILL.md symlink rejection preserves the external target"
  else
    fail "legacy --output modified the external target through an expected SKILL.md symlink"
  fi
  assert_eq 0 \
    "$(find "$SKILL_LINK_OUTPUT" -type f -print | wc -l | tr -d '[:space:]')" \
    "expected SKILL.md symlink is rejected before any in-root generated file"

  # Complete-bundle validation must apply the same rule before reading an
  # ownership marker. An external file containing the marker cannot vouch for
  # an in-bundle skill directory through a symlink.
  BUNDLE_SKILL_LINK_ROOT="$TEST_TMP_ROOT/bundle SKILL symlink"
  BUNDLE_SKILL_LINK_EXTERNAL="$TEST_TMP_ROOT/bundle SKILL external.md"
  mkdir -p -- "$BUNDLE_SKILL_LINK_ROOT/skills/$SYMLINK_SKILL"
  printf '%s\n' "$GENERATED_MARKER" > "$BUNDLE_SKILL_LINK_EXTERNAL"
  ln -s -- "$BUNDLE_SKILL_LINK_EXTERNAL" \
    "$BUNDLE_SKILL_LINK_ROOT/skills/$SYMLINK_SKILL/SKILL.md"

  BUNDLE_SKILL_LINK_STATUS=0
  "$GENERATOR" --bundle-root "$BUNDLE_SKILL_LINK_ROOT" \
    >/dev/null 2>&1 || BUNDLE_SKILL_LINK_STATUS=$?
  if [ "$BUNDLE_SKILL_LINK_STATUS" -ne 0 ]; then
    pass "complete bundle rejects an expected SKILL.md ownership symlink"
  else
    fail "complete bundle trusted an external generated marker through a SKILL.md symlink"
  fi
  assert_eq "$GENERATED_MARKER" \
    "$(cat "$BUNDLE_SKILL_LINK_EXTERNAL" 2>/dev/null)" \
    "complete-bundle SKILL.md symlink rejection preserves the external marker"

  # A managed subtree that is a regular file is invalid package state. The
  # generator must reject it during validation, before mkdir or any other
  # apply step can create sibling subtrees or rewrite existing content.
  MANAGED_FILE_BUNDLE="$TEST_TMP_ROOT/bundle managed subtree file"
  MANAGED_FILE_BEFORE="$TEST_TMP_ROOT/bundle managed subtree before"
  mkdir -p -- "$MANAGED_FILE_BUNDLE" "$MANAGED_FILE_BEFORE"
  printf '%s\n' 'references-file-sentinel' > "$MANAGED_FILE_BUNDLE/references"
  printf '%s\n' 'unowned-bundle-sentinel' > "$MANAGED_FILE_BUNDLE/unowned.txt"
  cp -R "$MANAGED_FILE_BUNDLE/." "$MANAGED_FILE_BEFORE/"

  MANAGED_FILE_STATUS=0
  MANAGED_FILE_OUTPUT=$("$GENERATOR" --bundle-root "$MANAGED_FILE_BUNDLE" \
    2>&1) || MANAGED_FILE_STATUS=$?
  if [ "$MANAGED_FILE_STATUS" -ne 0 ]; then
    pass "complete bundle rejects a managed subtree that is a regular file"
  else
    fail "complete bundle accepted a managed subtree that is a regular file"
  fi
  assert_contains "$MANAGED_FILE_OUTPUT" "bundle subtree must be a directory" \
    "managed-subtree rejection names the non-directory destination class"
  if diff -r "$MANAGED_FILE_BEFORE" "$MANAGED_FILE_BUNDLE" >/dev/null 2>&1; then
    pass "managed-subtree validation failure leaves the entire bundle destination unchanged"
  else
    fail "managed-subtree validation failure mutated the bundle destination"
  fi

  # A stale inventory entry is still unsafe when one of its nested parents is
  # a symlink to another location inside the same bundle. Following that link
  # during cleanup would delete an unowned physical file even though the
  # inventory path remains lexically below a managed subtree. Reject the whole
  # prior inventory before applying any staged content.
  STALE_PARENT_BUNDLE="$TEST_TMP_ROOT/stale inventory parent symlink bundle"
  STALE_PARENT_BEFORE="$TEST_TMP_ROOT/stale inventory parent symlink before"
  mkdir -p -- "$STALE_PARENT_BUNDLE/references" \
    "$STALE_PARENT_BUNDLE/unowned-area" "$STALE_PARENT_BEFORE"
  printf '%s\n' 'stale-parent-unowned-sentinel' > \
    "$STALE_PARENT_BUNDLE/unowned-area/sentinel.txt"
  ln -s -- ../unowned-area "$STALE_PARENT_BUNDLE/references/alias"
  printf '%s\n' 'references/alias/sentinel.txt' > \
    "$STALE_PARENT_BUNDLE/$INVENTORY_NAME"
  cp -R "$STALE_PARENT_BUNDLE/." "$STALE_PARENT_BEFORE/"

  STALE_PARENT_STATUS=0
  STALE_PARENT_OUTPUT=$("$GENERATOR" --bundle-root "$STALE_PARENT_BUNDLE" \
    2>&1) || STALE_PARENT_STATUS=$?
  if [ "$STALE_PARENT_STATUS" -ne 0 ]; then
    pass "complete bundle rejects a stale inventory entry with a nested parent symlink"
  else
    fail "complete bundle followed a nested parent symlink from stale inventory"
  fi
  assert_contains "$STALE_PARENT_OUTPUT" "unsafe inventory parent" \
    "stale parent-symlink rejection names the unsafe inventory parent class"
  assert_eq 'stale-parent-unowned-sentinel' \
    "$(cat "$STALE_PARENT_BUNDLE/unowned-area/sentinel.txt" 2>/dev/null)" \
    "stale inventory parent-symlink rejection preserves the unowned sentinel"
  if diff -r "$STALE_PARENT_BEFORE" "$STALE_PARENT_BUNDLE" >/dev/null 2>&1; then
    pass "stale inventory parent-symlink rejection leaves the entire bundle unchanged"
  else
    fail "stale inventory parent-symlink validation mutated the bundle destination"
  fi

  # A newly declared shared resource has no prior-inventory entry yet, so its
  # current destination parents need their own no-symlink validation. Merely
  # resolving inside the bundle is insufficient: an in-bundle redirect would
  # overwrite an unrelated physical file while inventory records only the
  # lexical managed path.
  EXPECTED_PARENT_REPO="$TEST_TMP_ROOT/current resource parent symlink repo"
  EXPECTED_PARENT_BUNDLE="$TEST_TMP_ROOT/current resource parent symlink bundle"
  EXPECTED_PARENT_BEFORE="$TEST_TMP_ROOT/current resource parent symlink before"
  mkdir -p -- "$EXPECTED_PARENT_REPO/plugins" \
    "$EXPECTED_PARENT_BUNDLE/references" \
    "$EXPECTED_PARENT_BUNDLE/unowned-area" "$EXPECTED_PARENT_BEFORE"
  if cp -R "$REPO_ROOT/scripts" "$EXPECTED_PARENT_REPO/scripts" \
      && cp -R "$SOURCE_BUNDLE" "$EXPECTED_PARENT_REPO/plugins/codex-pro"; then
    printf '%s\n' 'managed-current-resource' > \
      "$EXPECTED_PARENT_REPO/plugins/codex-pro/references/current-parent-resource.txt"
    python3 - \
      "$EXPECTED_PARENT_REPO/scripts/codex-bundle-resources.manifest" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
lines = path.read_text(encoding="utf-8").splitlines()
anchor = "references/resolve_profile.py"
mapping = (
    "references/current-parent-resource.txt "
    "references/redirect/sentinel.txt"
)
if lines.count(anchor) != 1:
    raise SystemExit("fixture could not locate the sorted resource anchor")
lines.insert(lines.index(anchor), mapping)
path.write_text("\n".join(lines) + "\n", encoding="utf-8")
PY
    printf '%s\n' 'current-parent-unowned-sentinel' > \
      "$EXPECTED_PARENT_BUNDLE/unowned-area/sentinel.txt"
    ln -s -- ../unowned-area \
      "$EXPECTED_PARENT_BUNDLE/references/redirect"
    cp -R "$EXPECTED_PARENT_BUNDLE/." "$EXPECTED_PARENT_BEFORE/"

    EXPECTED_PARENT_STATUS=0
    EXPECTED_PARENT_OUTPUT=$( \
      "$EXPECTED_PARENT_REPO/scripts/generate-codex-skills.sh" \
      --bundle-root "$EXPECTED_PARENT_BUNDLE" 2>&1 \
    ) || EXPECTED_PARENT_STATUS=$?
    if [ "$EXPECTED_PARENT_STATUS" -ne 0 ]; then
      pass "complete bundle rejects a current resource target with a nested parent symlink"
    else
      fail "complete bundle followed a nested parent symlink for a current resource target"
    fi
    assert_contains "$EXPECTED_PARENT_OUTPUT" "unsafe generated target" \
      "current resource parent-symlink rejection names the unsafe generated-target class"
    assert_eq 'current-parent-unowned-sentinel' \
      "$(cat "$EXPECTED_PARENT_BUNDLE/unowned-area/sentinel.txt" 2>/dev/null)" \
      "current resource parent-symlink rejection preserves the unowned sentinel"
    if diff -r "$EXPECTED_PARENT_BEFORE" "$EXPECTED_PARENT_BUNDLE" >/dev/null 2>&1; then
      pass "current resource parent-symlink rejection leaves the entire bundle unchanged"
    else
      fail "current resource parent-symlink validation mutated the bundle destination"
    fi
  else
    fail "could not create the isolated repo for current resource parent-symlink validation"
  fi

  # SKILL.md is a file write target, not a container. If an expected skill has
  # a directory at that path, mv would otherwise place its temporary output
  # inside the directory and falsely report a successful run. The
  # invalid target must be rejected before any expected skill is generated.
  SKILL_DIRECTORY_OUTPUT="$TEST_TMP_ROOT/output SKILL directory"
  SKILL_DIRECTORY_BEFORE="$TEST_TMP_ROOT/output SKILL directory before"
  mkdir -p -- "$SKILL_DIRECTORY_OUTPUT/$SYMLINK_SKILL/SKILL.md" \
    "$SKILL_DIRECTORY_BEFORE"
  printf '%s\n' 'skill-directory-sentinel' > \
    "$SKILL_DIRECTORY_OUTPUT/$SYMLINK_SKILL/SKILL.md/sentinel.txt"
  cp -R "$SKILL_DIRECTORY_OUTPUT/." "$SKILL_DIRECTORY_BEFORE/"

  SKILL_DIRECTORY_STATUS=0
  "$GENERATOR" --output "$SKILL_DIRECTORY_OUTPUT" \
    >/dev/null 2>&1 || SKILL_DIRECTORY_STATUS=$?
  if [ "$SKILL_DIRECTORY_STATUS" -ne 0 ]; then
    pass "legacy --output rejects an expected SKILL.md directory"
  else
    fail "legacy --output accepted an expected SKILL.md directory"
  fi
  if diff -r "$SKILL_DIRECTORY_BEFORE" "$SKILL_DIRECTORY_OUTPUT" >/dev/null 2>&1; then
    pass "expected SKILL.md directory rejection leaves the entire output unchanged"
  else
    fail "expected SKILL.md directory validation mutated the output"
  fi

  # A regular file may still be a hard link to an external inode. Generation
  # may replace the in-root directory entry, but must never truncate the shared
  # external inode in place.
  HARDLINK_OUTPUT="$TEST_TMP_ROOT/output SKILL hardlink"
  HARDLINK_EXTERNAL="$TEST_TMP_ROOT/output SKILL hardlink external.md"
  mkdir -p -- "$HARDLINK_OUTPUT/$SYMLINK_SKILL"
  printf '%s\n' 'hardlink-external-sentinel' > "$HARDLINK_EXTERNAL"
  ln -- "$HARDLINK_EXTERNAL" "$HARDLINK_OUTPUT/$SYMLINK_SKILL/SKILL.md"

  HARDLINK_STATUS=0
  "$GENERATOR" --output "$HARDLINK_OUTPUT" >/dev/null 2>&1 || HARDLINK_STATUS=$?
  assert_eq 0 "$HARDLINK_STATUS" \
    "legacy --output safely replaces an expected SKILL.md hard link"
  assert_eq 'hardlink-external-sentinel' \
    "$(cat "$HARDLINK_EXTERNAL" 2>/dev/null)" \
    "expected SKILL.md hard link replacement preserves the external inode"
  if grep -qF "$GENERATED_MARKER" "$HARDLINK_OUTPUT/$SYMLINK_SKILL/SKILL.md"; then
    pass "hard-linked in-root SKILL.md is replaced with generated content"
  else
    fail "hard-linked in-root SKILL.md was not replaced with generated content"
  fi

  # A newline in a direct-child directory name must never be split into a
  # second, caller-relative rm target. The external victim deliberately has a
  # generated marker so the historical line-based parser would delete it.
  ORPHAN_OUTPUT="$TEST_TMP_ROOT/output newline orphan"
  ORPHAN_CALLER="$TEST_TMP_ROOT/newline orphan caller"
  ORPHAN_NAME="${SYMLINK_SKILL}"$'\n''victim'
  mkdir -p -- "$ORPHAN_OUTPUT/$ORPHAN_NAME" "$ORPHAN_CALLER/victim"
  printf '%s\n' "$GENERATED_MARKER" > "$ORPHAN_CALLER/victim/SKILL.md"
  printf '%s\n' 'newline-orphan-external-sentinel' > \
    "$ORPHAN_CALLER/victim/sentinel.txt"

  ORPHAN_STATUS=0
  (cd "$ORPHAN_CALLER" && "$GENERATOR" --output "$ORPHAN_OUTPUT" \
    >/dev/null 2>&1) || ORPHAN_STATUS=$?
  if [ "$ORPHAN_STATUS" -ne 0 ]; then
    pass "legacy --output rejects a newline-bearing orphan directory before cleanup"
  else
    fail "legacy --output accepted a newline-bearing orphan directory"
  fi
  assert_eq 'newline-orphan-external-sentinel' \
    "$(cat "$ORPHAN_CALLER/victim/sentinel.txt" 2>/dev/null)" \
    "newline-bearing orphan cannot escape cleanup into the caller directory"

  # The isolated repositories below are built from what git tracks plus untracked files that
  # are not ignored (#40). A synthetic work tree checks the copy itself: an ignored file its
  # user cannot read neither stops the copy nor reaches it.
  COPY_SOURCE="$TEST_TMP_ROOT/isolated copy source"
  COPY_DEST="$TEST_TMP_ROOT/isolated copy dest"
  mkdir -p -- "$COPY_SOURCE/private" "$COPY_SOURCE/nested dir"
  if git init -q "$COPY_SOURCE" >/dev/null 2>&1; then
    printf '%s\n' 'private/' > "$COPY_SOURCE/.gitignore"
    printf '%s\n' 'committed' > "$COPY_SOURCE/nested dir/tracked.txt"
    printf '%s\n' 'to-be-deleted' > "$COPY_SOURCE/deleted.txt"
    printf '%s\n' '#!/bin/sh' > "$COPY_SOURCE/tool.sh"
    chmod 755 "$COPY_SOURCE/tool.sh"
    ln -s 'tool.sh' "$COPY_SOURCE/tool-link"
    git -C "$COPY_SOURCE" add -A >/dev/null 2>&1
    printf '%s\n' 'working-tree' > "$COPY_SOURCE/nested dir/tracked.txt"
    rm -f -- "$COPY_SOURCE/deleted.txt"
    printf '%s\n' 'untracked' > "$COPY_SOURCE/untracked.txt"
    printf '%s\n' 'ignored' > "$COPY_SOURCE/private/unreadable.txt"
    chmod 000 "$COPY_SOURCE/private/unreadable.txt"
    git init -q "$COPY_SOURCE/nested repo" >/dev/null 2>&1
    printf '%s\n' 'nested' > "$COPY_SOURCE/nested repo/file.txt"

    COPY_STATUS=0
    copy_isolated_repo "$COPY_SOURCE" "$COPY_DEST" >/dev/null 2>&1 || COPY_STATUS=$?
    assert_eq 0 "$COPY_STATUS" "isolated copy succeeds beside an unreadable ignored file"
    assert_no_file "$COPY_DEST/private" "isolated copy leaves ignored files out"
    assert_eq 'working-tree' "$(cat "$COPY_DEST/nested dir/tracked.txt" 2>/dev/null)" \
      "isolated copy takes a tracked file's working-tree content"
    assert_eq 'untracked' "$(cat "$COPY_DEST/untracked.txt" 2>/dev/null)" \
      "isolated copy includes an untracked file that is not ignored"
    assert_no_file "$COPY_DEST/deleted.txt" \
      "isolated copy skips a tracked file deleted in the working tree"
    if [ -x "$COPY_DEST/tool.sh" ]; then
      pass "isolated copy keeps the executable bit"
    else
      fail "isolated copy keeps the executable bit"
    fi
    assert_eq 'tool.sh' "$(readlink "$COPY_DEST/tool-link" 2>/dev/null)" \
      "isolated copy keeps a tracked symlink as a symlink"
    assert_no_file "$COPY_DEST/nested repo" \
      "isolated copy skips an untracked nested repository"
    assert_no_file "$COPY_DEST/.git" "isolated copy does not carry the git directory"
    chmod 644 "$COPY_SOURCE/private/unreadable.txt"
  else
    fail "could not create the synthetic work tree for the isolated copy cases"
  fi

  # Outside a git work tree the helper copies the whole directory.
  PLAIN_SOURCE="$TEST_TMP_ROOT/isolated plain source"
  PLAIN_DEST="$TEST_TMP_ROOT/isolated plain dest"
  mkdir -p -- "$PLAIN_SOURCE/sub"
  printf '%s\n' 'plain' > "$PLAIN_SOURCE/sub/file.txt"
  PLAIN_STATUS=0
  copy_isolated_repo "$PLAIN_SOURCE" "$PLAIN_DEST" >/dev/null 2>&1 || PLAIN_STATUS=$?
  assert_eq 0 "$PLAIN_STATUS" "isolated copy of a directory outside git succeeds"
  assert_eq 'plain' "$(cat "$PLAIN_DEST/sub/file.txt" 2>/dev/null)" \
    "isolated copy of a directory outside git copies the whole tree"

  # 黑箱驗證 recursive parity：在隔離 repo 的 generator-owned expected skill
  # 目錄塞入 inventory／manifest 都沒列的額外檔案。內層 parity 必須非零且點名
  # 該路徑；只比 inventory 的舊實作會錯誤回報全綠。
  # spectra-scenario: tests / Extra file in an owned skill directory is detected / one extra file fails the parity test
  RECURSIVE_REPO="$TEST_TMP_ROOT/recursive parity repo"
  if copy_isolated_repo "$REPO_ROOT" "$RECURSIVE_REPO"; then
    EXTRA_OWNED_PATH="skills/$SYMLINK_SKILL/unexpected-owned.txt"
    printf '%s\n' 'must-be-detected-by-recursive-parity' > \
      "$RECURSIVE_REPO/$EXTRA_OWNED_PATH"

    RECURSIVE_STATUS=0
    RECURSIVE_OUTPUT=$(CODEX_PARITY_ISOLATED_RUN=1 \
      bash "$RECURSIVE_REPO/tests/codex-skills-parity.sh" 2>&1) || RECURSIVE_STATUS=$?
    if [ "$RECURSIVE_STATUS" -ne 0 ]; then
      pass "recursive parity rejects an extra file in an expected owned skill directory"
    else
      fail "recursive parity ignored an extra file in an expected owned skill directory"
    fi
    assert_contains "$RECURSIVE_OUTPUT" "$EXTRA_OWNED_PATH" \
      "recursive parity names the extra owned skill path"
  else
    fail "could not create the isolated repo for recursive parity regression"
  fi

  # default mode 的兩個 committed destinations 必須先整組驗證。隔離 copy 先讓
  # source 產生可觀察的新輸出，再破壞第二個（repo-root）inventory；若 generator
  # 先 apply .codex 才驗 root，第一份 snapshot 就會被改掉。
  DEFAULT_REPO="$TEST_TMP_ROOT/default validation repo"
  if copy_isolated_repo "$REPO_ROOT" "$DEFAULT_REPO"; then
    DEFAULT_MARKER='<!-- isolated default validation source mutation -->'
    printf '\n%s\n' "$DEFAULT_MARKER" >> \
      "$DEFAULT_REPO/plugins/codex-pro/skills/$SYMLINK_SKILL/SKILL.md"
    printf '%s\n' '../fixture-escape' >> "$DEFAULT_REPO/$INVENTORY_NAME"

    DOT_BEFORE="$TEST_TMP_ROOT/default dot-codex before"
    ROOT_BEFORE="$TEST_TMP_ROOT/default root bundle before"
    mkdir -p -- "$DOT_BEFORE" "$ROOT_BEFORE"
    cp -R "$DEFAULT_REPO/.codex/." "$DOT_BEFORE/"
    cp -R "$DEFAULT_REPO/skills" "$ROOT_BEFORE/skills"
    cp -R "$DEFAULT_REPO/references" "$ROOT_BEFORE/references"
    cp -R "$DEFAULT_REPO/bin" "$ROOT_BEFORE/bin"
    cp "$DEFAULT_REPO/$INVENTORY_NAME" "$ROOT_BEFORE/$INVENTORY_NAME"

    DEFAULT_STATUS=0
    "$DEFAULT_REPO/scripts/generate-codex-skills.sh" >/dev/null 2>&1 || DEFAULT_STATUS=$?
    if [ "$DEFAULT_STATUS" -ne 0 ]; then
      pass "default mode rejects an invalid second bundle destination"
    else
      fail "default mode accepted an invalid second bundle destination"
    fi

    if diff -r "$DOT_BEFORE" "$DEFAULT_REPO/.codex" >/dev/null 2>&1; then
      pass "invalid second destination leaves the first .codex bundle unchanged"
    else
      fail "default mode mutated the first .codex bundle before validating the second destination"
    fi

    ROOT_UNCHANGED=1
    for component in skills references bin; do
      diff -r "$ROOT_BEFORE/$component" "$DEFAULT_REPO/$component" >/dev/null 2>&1 \
        || ROOT_UNCHANGED=0
    done
    cmp -s "$ROOT_BEFORE/$INVENTORY_NAME" "$DEFAULT_REPO/$INVENTORY_NAME" \
      || ROOT_UNCHANGED=0
    if [ "$ROOT_UNCHANGED" -eq 1 ]; then
      pass "invalid second destination leaves the root bundle unchanged"
    else
      fail "default mode changed the invalid root bundle during validation"
    fi
  else
    fail "could not create the isolated repo for default destination validation"
  fi

  # A non-directory managed subtree in the second default destination must be
  # discovered while both destinations are still in prepare/validation. Mutate
  # the source first so an incorrectly early apply to .codex is observable.
  DEFAULT_SUBTREE_REPO="$TEST_TMP_ROOT/default managed subtree repo"
  if copy_isolated_repo "$REPO_ROOT" "$DEFAULT_SUBTREE_REPO"; then
    DEFAULT_SUBTREE_MARKER='<!-- isolated managed subtree source mutation -->'
    printf '\n%s\n' "$DEFAULT_SUBTREE_MARKER" >> \
      "$DEFAULT_SUBTREE_REPO/plugins/codex-pro/skills/$SYMLINK_SKILL/SKILL.md"
    mv -- "$DEFAULT_SUBTREE_REPO/references" \
      "$TEST_TMP_ROOT/default managed subtree original references"
    printf '%s\n' 'root-references-file-sentinel' > \
      "$DEFAULT_SUBTREE_REPO/references"

    DEFAULT_SUBTREE_DOT_BEFORE="$TEST_TMP_ROOT/default managed dot-codex before"
    DEFAULT_SUBTREE_ROOT_BEFORE="$TEST_TMP_ROOT/default managed root bundle before"
    mkdir -p -- "$DEFAULT_SUBTREE_DOT_BEFORE" "$DEFAULT_SUBTREE_ROOT_BEFORE"
    cp -R "$DEFAULT_SUBTREE_REPO/.codex/." "$DEFAULT_SUBTREE_DOT_BEFORE/"
    cp -R "$DEFAULT_SUBTREE_REPO/skills" "$DEFAULT_SUBTREE_ROOT_BEFORE/skills"
    cp "$DEFAULT_SUBTREE_REPO/references" "$DEFAULT_SUBTREE_ROOT_BEFORE/references"
    cp -R "$DEFAULT_SUBTREE_REPO/bin" "$DEFAULT_SUBTREE_ROOT_BEFORE/bin"
    cp "$DEFAULT_SUBTREE_REPO/$INVENTORY_NAME" \
      "$DEFAULT_SUBTREE_ROOT_BEFORE/$INVENTORY_NAME"

    DEFAULT_SUBTREE_STATUS=0
    DEFAULT_SUBTREE_OUTPUT=$("$DEFAULT_SUBTREE_REPO/scripts/generate-codex-skills.sh" \
      2>&1) || DEFAULT_SUBTREE_STATUS=$?
    if [ "$DEFAULT_SUBTREE_STATUS" -ne 0 ]; then
      pass "default mode rejects a regular-file managed subtree in its second destination"
    else
      fail "default mode accepted a regular-file managed subtree in its second destination"
    fi
    assert_contains "$DEFAULT_SUBTREE_OUTPUT" "bundle subtree must be a directory" \
      "default managed-subtree rejection names the non-directory destination class"

    if diff -r "$DEFAULT_SUBTREE_DOT_BEFORE" \
        "$DEFAULT_SUBTREE_REPO/.codex" >/dev/null 2>&1; then
      pass "invalid root managed subtree leaves the first .codex bundle unchanged"
    else
      fail "default mode mutated .codex before rejecting the root managed subtree"
    fi

    DEFAULT_SUBTREE_ROOT_UNCHANGED=1
    diff -r "$DEFAULT_SUBTREE_ROOT_BEFORE/skills" \
      "$DEFAULT_SUBTREE_REPO/skills" >/dev/null 2>&1 \
      || DEFAULT_SUBTREE_ROOT_UNCHANGED=0
    cmp -s "$DEFAULT_SUBTREE_ROOT_BEFORE/references" \
      "$DEFAULT_SUBTREE_REPO/references" \
      || DEFAULT_SUBTREE_ROOT_UNCHANGED=0
    diff -r "$DEFAULT_SUBTREE_ROOT_BEFORE/bin" \
      "$DEFAULT_SUBTREE_REPO/bin" >/dev/null 2>&1 \
      || DEFAULT_SUBTREE_ROOT_UNCHANGED=0
    cmp -s "$DEFAULT_SUBTREE_ROOT_BEFORE/$INVENTORY_NAME" \
      "$DEFAULT_SUBTREE_REPO/$INVENTORY_NAME" \
      || DEFAULT_SUBTREE_ROOT_UNCHANGED=0
    if [ "$DEFAULT_SUBTREE_ROOT_UNCHANGED" -eq 1 ]; then
      pass "invalid root managed subtree leaves the root bundle unchanged"
    else
      fail "default mode mutated the root bundle while rejecting its managed subtree"
    fi
  else
    fail "could not create the isolated repo for default managed-subtree validation"
  fi
fi

# ── Summary ─────────────────────────────────────────────────────
report_summary "codex-skills-parity"
exit_code=$?
exit "$exit_code"
