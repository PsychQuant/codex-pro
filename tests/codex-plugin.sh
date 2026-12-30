#!/usr/bin/env bash
# tests/codex-plugin.sh — Codex native plugin static contract.
#
# This layer intentionally owns only package metadata and safe-path checks.
# Runtime behaviour and full-bundle parity are exercised by their dedicated
# layers so a failure here identifies a distribution-contract problem.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/assert.sh"

EXPECTED_NAME="codex-pro"
EXPECTED_VERSION="0.11.0"

if ! command -v python3 >/dev/null 2>&1; then
  echo "FATAL: python3 not on PATH (required for JSON contract checks)" >&2
  exit 2
fi

# The Python checker emits tab-delimited assertion records. Keeping JSON and
# path normalization in one process avoids jq as a test dependency while the
# shell remains responsible for the shared pass/fail accounting and summary.
contract_output=$(python3 - "$REPO_ROOT" "$EXPECTED_NAME" "$EXPECTED_VERSION" <<'PY' 2>&1
from __future__ import annotations

import json
import re
import sys
from pathlib import Path, PurePosixPath
from urllib.parse import urlparse

repo_root = Path(sys.argv[1]).resolve()
expected_name = sys.argv[2]
expected_version = sys.argv[3]
native_manifest_path = repo_root / ".codex-plugin" / "plugin.json"
marketplace_path = repo_root / ".agents" / "plugins" / "marketplace.json"
skills_manifest_path = repo_root / "scripts" / "codex-skills.manifest"
resource_manifest_path = repo_root / "scripts" / "codex-bundle-resources.manifest"
claude_plugin_root = repo_root / "plugins" / expected_name
semver_re = re.compile(
    r"^(0|[1-9]\d*)\."
    r"(0|[1-9]\d*)\."
    r"(0|[1-9]\d*)"
    r"(?:-(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*)(?:\."
    r"(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*))*)?"
    r"(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$"
)


def emit(ok: bool, message: str, detail: str | None = None) -> None:
    if detail and not ok:
        message = f"{message} ({detail})"
    print(("PASS" if ok else "FAIL") + "\t" + message)


def load_object(path: Path, label: str) -> dict | None:
    if not path.is_file():
        emit(False, f"{label} exists", f"missing: {path.relative_to(repo_root)}")
        return None
    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        emit(False, f"{label} contains valid JSON", str(exc))
        return None
    if not isinstance(payload, dict):
        emit(False, f"{label} contains a JSON object", f"actual={type(payload).__name__}")
        return None
    emit(True, f"{label} exists and contains a JSON object")
    return payload


def non_empty_string(value: object) -> bool:
    return isinstance(value, str) and bool(value.strip())


def nested(payload: object, *keys: object) -> object:
    current = payload
    for key in keys:
        if isinstance(key, int):
            if not isinstance(current, list) or key >= len(current):
                return None
            current = current[key]
        else:
            if not isinstance(current, dict):
                return None
            current = current.get(key)
    return current


def path_is_within(root: Path, candidate: Path) -> bool:
    try:
        candidate.relative_to(root)
    except ValueError:
        return False
    return True


def check_package_path(raw: object, field: str, *, require_directory: bool = False) -> Path | None:
    if not isinstance(raw, str) or not raw.startswith("./"):
        emit(False, f"{field} is a package-relative ./ path", f"actual={raw!r}")
        return None
    posix_path = PurePosixPath(raw)
    if posix_path.is_absolute() or ".." in posix_path.parts:
        emit(False, f"{field} remains inside the plugin root", f"actual={raw!r}")
        return None
    resolved = (repo_root / posix_path).resolve()
    if not path_is_within(repo_root, resolved):
        emit(False, f"{field} remains inside the plugin root", f"resolved={resolved}")
        return None
    emit(True, f"{field} remains inside the plugin root")
    exists = resolved.is_dir() if require_directory else resolved.exists()
    expected_kind = "directory" if require_directory else "path"
    emit(exists, f"{field} resolves to an existing {expected_kind}", f"resolved={resolved}")
    return resolved if exists else None


native = load_object(native_manifest_path, ".codex-plugin/plugin.json")
native_skills_root: Path | None = None
if native is not None:
    emit(native.get("name") == expected_name, "plugin.json name == codex-pro", f"actual={native.get('name')!r}")
    version = native.get("version")
    emit(isinstance(version, str) and semver_re.fullmatch(version) is not None,
         "plugin.json version uses strict SemVer", f"actual={version!r}")
    emit(non_empty_string(native.get("description")), "plugin.json description is non-empty")
    emit(non_empty_string(nested(native, "author", "name")), "plugin.json author.name is non-empty")

    skills_path = native.get("skills")
    emit(skills_path == "./skills/", "plugin.json skills == ./skills/", f"actual={skills_path!r}")
    native_skills_root = check_package_path(skills_path, "plugin.json skills", require_directory=True)

    for unsupported in ("apps", "mcpServers", "hooks"):
        emit(unsupported not in native, f"plugin.json omits unsupported {unsupported}")

    interface = native.get("interface")
    emit(isinstance(interface, dict), "plugin.json interface is an object")
    if isinstance(interface, dict):
        for field in (
            "displayName",
            "shortDescription",
            "longDescription",
            "developerName",
        ):
            emit(non_empty_string(interface.get(field)), f"plugin.json interface.{field} is non-empty")
        emit(interface.get("category") == "Developer Tools",
             "plugin.json interface.category == Developer Tools",
             f"actual={interface.get('category')!r}")
        capabilities = interface.get("capabilities")
        emit(
            isinstance(capabilities, list)
            and len(capabilities) >= 1
            and all(non_empty_string(value) for value in capabilities),
            "plugin.json interface.capabilities is a non-empty string array",
        )
        website = interface.get("websiteURL")
        parsed_website = urlparse(website) if isinstance(website, str) else None
        emit(
            parsed_website is not None
            and parsed_website.scheme == "https"
            and bool(parsed_website.netloc),
            "plugin.json interface.websiteURL is an absolute HTTPS URL",
            f"actual={website!r}",
        )
        prompts = interface.get("defaultPrompt")
        emit(
            isinstance(prompts, list)
            and 1 <= len(prompts) <= 3
            and all(non_empty_string(prompt) and len(prompt) <= 128 for prompt in prompts),
            "plugin.json interface.defaultPrompt contains one to three prompts of at most 128 characters",
        )

        # D6 intentionally ships without custom visual assets or brand colour.
        for field in ("brandColor", "composerIcon", "logo", "logoDark", "screenshots"):
            emit(field not in interface, f"plugin.json interface omits optional {field}")

        # If an implementation introduces a path despite the minimal-metadata
        # assertion, still report whether that path escapes or is missing.
        for field in ("composerIcon", "logo", "logoDark"):
            if field in interface:
                check_package_path(interface[field], f"plugin.json interface.{field}")
        screenshots = interface.get("screenshots")
        if isinstance(screenshots, list):
            for index, screenshot in enumerate(screenshots):
                check_package_path(screenshot, f"plugin.json interface.screenshots[{index}]")

    if native_skills_root is not None:
        expected_skills = sorted(
            line.strip()
            for line in skills_manifest_path.read_text(encoding="utf-8").splitlines()
            if line.strip() and not line.lstrip().startswith("#")
        )
        actual_skills = sorted(
            path.name
            for path in native_skills_root.iterdir()
            if path.is_dir() and (path / "SKILL.md").is_file()
        )
        emit(
            len(expected_skills) == 11,
            "scripts/codex-skills.manifest declares exactly eleven skills",
            f"actual={len(expected_skills)}",
        )
        emit(
            actual_skills == expected_skills,
            "plugin.json skills path contains exactly the manifest-listed skills",
            f"expected={expected_skills!r}, actual={actual_skills!r}",
        )


marketplace = load_object(marketplace_path, ".agents/plugins/marketplace.json")
if marketplace is not None:
    emit(marketplace.get("name") == expected_name,
         "marketplace.json name == codex-pro", f"actual={marketplace.get('name')!r}")
    plugins = marketplace.get("plugins")
    emit(isinstance(plugins, list) and len(plugins) == 1,
         "marketplace.json contains exactly one plugin entry")
    entry = plugins[0] if isinstance(plugins, list) and len(plugins) == 1 and isinstance(plugins[0], dict) else None
    emit(entry is not None, "marketplace.json plugin entry is an object")
    if entry is not None:
        emit(entry.get("name") == expected_name,
             "marketplace plugin name == codex-pro", f"actual={entry.get('name')!r}")
        source = entry.get("source")
        expected_source = {"source": "local", "path": "./"}
        emit(source == expected_source,
             "marketplace plugin source is local repository root ./", f"actual={source!r}")
        source_root = None
        if isinstance(source, dict):
            source_root = check_package_path(source.get("path"), "marketplace plugin source.path", require_directory=True)
        if source_root is not None:
            source_manifest = source_root / ".codex-plugin" / "plugin.json"
            emit(source_manifest.is_file(),
                 "marketplace source contains .codex-plugin/plugin.json",
                 f"missing={source_manifest}")
        policy = entry.get("policy")
        emit(isinstance(policy, dict), "marketplace plugin policy is an object")
        if isinstance(policy, dict):
            emit(policy.get("installation") == "AVAILABLE",
                 "marketplace policy.installation == AVAILABLE",
                 f"actual={policy.get('installation')!r}")
            emit(policy.get("authentication") == "ON_INSTALL",
                 "marketplace policy.authentication == ON_INSTALL",
                 f"actual={policy.get('authentication')!r}")
        emit(entry.get("category") == "Developer Tools",
             "marketplace plugin category == Developer Tools",
             f"actual={entry.get('category')!r}")


claude_manifest = load_object(
    repo_root / "plugins" / expected_name / ".claude-plugin" / "plugin.json",
    "plugins/codex-pro/.claude-plugin/plugin.json",
)
claude_marketplace = load_object(
    repo_root / ".claude-plugin" / "marketplace.json",
    ".claude-plugin/marketplace.json",
)

versions = [
    (".codex-plugin/plugin.json", nested(native, "version") if native is not None else None),
    (
        "plugins/codex-pro/.claude-plugin/plugin.json",
        nested(claude_manifest, "version") if claude_manifest is not None else None,
    ),
    (
        ".claude-plugin/marketplace.json plugins[0]",
        nested(claude_marketplace, "plugins", 0, "version") if claude_marketplace is not None else None,
    ),
]
for label, version in versions:
    emit(version == expected_version,
         f"{label} version == {expected_version}", f"actual={version!r}")
# spec-example: codex-native-plugin / three published manifests declare one version
emit(
    all(version is not None for _, version in versions)
    and len({version for _, version in versions}) == 1,
    "all three published manifest versions are identical",
    f"actual={dict(versions)!r}",
)

# Claude Code automatically exposes the bin/ directory of a plugin root on Bash
# PATH.  The native-only runtime sources therefore live under runtime/ and
# are mapped to bin/ only when the Codex bundles are generated.
for executable in ("codex-call", "codex-pro-call"):
    auto_path_path = claude_plugin_root / "bin" / executable
    emit(
        not auto_path_path.exists() and not auto_path_path.is_symlink(),
        f"Claude source plugin omits auto-PATH bin/{executable}",
        f"present={auto_path_path.relative_to(repo_root)}",
    )

resource_mappings: set[tuple[str, str]] = set()
mapping_errors: list[str] = []
try:
    manifest_lines = resource_manifest_path.read_text(encoding="utf-8").splitlines()
except OSError as exc:
    mapping_errors.append(str(exc))
else:
    for number, raw in enumerate(manifest_lines, 1):
        value = raw.split("#", 1)[0].strip()
        if not value:
            continue
        fields = value.split()
        if len(fields) == 1:
            source = publish = fields[0]
        elif len(fields) == 2:
            source, publish = fields
        else:
            mapping_errors.append(
                f"line {number}: expected '<source> [publish]', got {value!r}"
            )
            continue
        resource_mappings.add((source, publish))

emit(
    not mapping_errors,
    "resource manifest source-to-publish mappings are parseable",
    "; ".join(mapping_errors),
)
for source, publish in (
    ("runtime/codex-call", "bin/codex-call"),
    ("runtime/codex-pro-call", "bin/codex-pro-call"),
):
    emit(
        (source, publish) in resource_mappings,
        f"resource manifest maps {source} to native {publish}",
        f"actual={sorted(resource_mappings)!r}",
    )


def load_text(path: Path, label: str) -> str:
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as exc:
        emit(False, f"{label} exists and is readable", str(exc))
        return ""
    emit(bool(text.strip()), f"{label} exists and is non-empty")
    return text


repository_license = load_text(repo_root / "LICENSE", "repository LICENSE")
claude_package_license = load_text(
    claude_plugin_root / "LICENSE",
    "Claude package LICENSE",
)
claude_package_notices = load_text(
    claude_plugin_root / "THIRD_PARTY_NOTICES.md",
    "Claude package third-party notices",
)
emit(
    bool(repository_license) and claude_package_license == repository_license,
    "Claude package carries the complete repository MIT license text",
)
# The pinned commit comes from the provenance record, the single source of truth (#23).
pinned_commit = json.loads(
    load_text(claude_plugin_root / "references" / "codex-call-provenance.json", "runtime provenance")
    or "{}"
).get("commit") or "MISSING-PROVENANCE-COMMIT"
missing_notice_tokens = [
    token
    for token in (
        "runtime/codex-call",
        pinned_commit,
        "Copyright (c) 2026 Che Cheng",
        "[LICENSE](LICENSE)",
    )
    if token not in claude_package_notices
]
emit(
    not missing_notice_tokens,
    "Claude package notices identify the vendored runtime and local MIT text",
    f"missing={missing_notice_tokens!r}",
)


documentation = {
    "README.md": load_text(repo_root / "README.md", "README.md"),
    "AGENTS.md": load_text(repo_root / "AGENTS.md", "AGENTS.md"),
    "CHANGELOG.md": load_text(repo_root / "CHANGELOG.md", "CHANGELOG.md"),
    "profile contract": load_text(
        repo_root / "plugins" / expected_name / "references" / "profile-contract.md",
        "profile contract",
    ),
    "Codex installation e2e checklist": load_text(
        repo_root / "tests" / "e2e-checklist.md",
        "Codex installation e2e checklist",
    ),
}

# #12: the way to another version, and back. The Codex CLI refuses a second add with
# another ref, so the marketplace is removed first; the order is part of the contract.
# The placeholder is quoted: pasted as it is, a bare <version> is a shell redirection.
switch_version_steps = (
    "codex plugin remove codex-pro@codex-pro --json "
    "codex plugin marketplace remove codex-pro --json "
    "codex plugin marketplace add PsychQuant/codex-pro --ref 'v<version>' --json "
    "codex plugin add codex-pro@codex-pro --json "
    "codex plugin list --marketplace codex-pro --json"
)

required_tokens = {
    "README.md": (
        "codex plugin marketplace add PsychQuant/codex-pro",
        # #12: the stable install names the tag of this release, the latest one names main
        f"codex plugin marketplace add PsychQuant/codex-pro --ref v{expected_version} --json",
        "codex plugin marketplace add PsychQuant/codex-pro --ref main --json",
        switch_version_steps,
        "git ls-remote --tags https://github.com/PsychQuant/codex-pro 'v<version>' 'v<version>^{}'",
        'git -C "<installedRoot>" rev-parse HEAD',
        "codex plugin marketplace upgrade codex-pro",
        "codex plugin remove codex-pro@codex-pro",
        "macOS",
        "swift",
        "~/.codex/auth.json",
        "auth.openai.com/oauth/token",
        "chatgpt.com/backend-api/codex/responses",
        "parallel-ai-agents#28",
        "parallel-ai-agents#35",
        "官方 plugin directory",
        "$codex-status",
    ),
    "AGENTS.md": (
        "plugins/codex-pro/skills/<name>/SKILL.md",
        ".codex/skills/<name>/SKILL.md",
        "skills/<name>/SKILL.md",
        "scripts/generate-codex-skills.sh",
        "Consumer",
    ),
    "CHANGELOG.md": (
        "## 0.11.0",
        "Issue: [#10]",
        "self-hosted repository marketplace",
        "已知限制",
    ),
    "profile contract": (
        "SKILL_DIR",
        "BUNDLE_ROOT",
        "codex-call-provenance.json",
        "不得掃描版本 cache",
    ),
    "Codex installation e2e checklist": (
        "CODEX_PRO_E2E_WORKDIR",
        f"codex plugin marketplace add PsychQuant/codex-pro --ref v{expected_version} --json",
        "codex plugin marketplace add PsychQuant/codex-pro --ref main --json",
        f"git clone --branch v{expected_version} https://github.com/PsychQuant/codex-pro",
        # the second pattern shows an annotated tag, which Codex installs again at every start
        f"git ls-remote --tags origin 'v{expected_version}' 'v{expected_version}^{{}}'",
        f"git merge-base --is-ancestor v{expected_version} origin/main",
        "記下實際解析到的 ref 與 manifest 版本",
        "| 時機 | `--ref` | 解析到的 commit | manifest 版本 | runtime SHA-256 |",
        switch_version_steps,
        "codex plugin marketplace list --json",
        "codex plugin add",
        "新 Codex",
        "$codex-setup",
        "$codex-config",
        "$codex-review",
        "command -v codex-call",
        ".codex-pro/review-*.md",
        "marketplace upgrade",
        "plugin remove",
        "Codex App",
        "獨立 macOS 登入帳號或 disposable VM",
        "不讀 `CODEX_HOME`",
        "完全結束並重啟 Codex App",
    ),
}

for label, tokens in required_tokens.items():
    text = documentation[label]
    normalized_text = re.sub(r"\s+", " ", text)
    missing = [
        token
        for token in tokens
        if re.sub(r"\s+", " ", token) not in normalized_text
    ]
    emit(
        not missing,
        f"{label} covers the native distribution documentation contract",
        f"missing={missing!r}",
    )

# #12: no install line pins a version tag other than the one of this release, and the checklist names no other. bash 3.2 counts the quotes
# and backticks of this heredoc, so these patterns write a single one as \x27 and \x60.
stale_refs = sorted({
    f"{label}: {ref}"
    for label in ("README.md", "AGENTS.md", "Codex installation e2e checklist")
    for ref in re.findall(r"--ref \x27?(v[0-9][0-9A-Za-z.+-]*)", documentation[label])
    if ref != f"v{expected_version}"
} | {
    f"Codex installation e2e checklist: {tag}"
    for tag in re.findall(r"(?<![0-9A-Za-z])v[0-9]+\.[0-9]+\.[0-9]+(?:[-+][0-9A-Za-z.+-]*[0-9A-Za-z])?", documentation["Codex installation e2e checklist"])
    if tag != f"v{expected_version}"
})
emit(not stale_refs, "every --ref v<version> in the install documentation, and every tag in the checklist, names this release",
     f"stale={stale_refs!r}")

unquoted_placeholders = sorted({
    f"{label}: {match}"
    for label in ("README.md", "AGENTS.md", "Codex installation e2e checklist")
    for match in re.findall(r"--ref [^\x27\s]*<[^\s\x60]*", documentation[label])
})
emit(not unquoted_placeholders, "every --ref placeholder in the install documentation is quoted",
     f"unquoted={unquoted_placeholders!r}")

# #12: the skills belong to the installed commit, and a tagged version can have fewer than this tree.
# So the checklist names them once, and no install text states how many there are.
checklist_text = documentation["Codex installation e2e checklist"]
shipped_skills = sorted(path.parent.name for path in (claude_plugin_root / "skills").glob("*/SKILL.md"))
n2_steps = checklist_text.partition("### N2.")[2].partition("### N3.")[0].split("\n- [ ] ")
# spectra-scenario: tests / The checklist belongs to the commit it is in / N2 names the skills of its own commit
named_skills = sorted(set(re.findall(
    r"`\$(codex-[a-z0-9-]+)`", "".join(step for step in n2_steps if "可探索" in step))))
emit(named_skills == shipped_skills, "the N2 step that lists the skills names every shipped skill and no other",
     f"named={named_skills!r}, shipped={shipped_skills!r}")

install_texts = {
    "README.md": documentation["README.md"].partition("\n## Codex 原生安裝\n")[2].partition("\n## ")[0],
    "AGENTS.md": documentation["AGENTS.md"].partition("\n原生 CLI 安裝：\n")[2],
    "Codex installation e2e checklist": checklist_text,
}
emit(all(install_texts.values()), "the install text of each document is found",
     f"empty={[label for label, text in install_texts.items() if not text]!r}")
skill_counts = [
    f"{label}: {match}"
    for label, text in install_texts.items()
    for match in re.findall(
        r"(?:[0-9]+|[二兩三四五六七八九十][一二三四五六七八九十]*) ?(?:個\s*(?:\S+\s+)?(?:skill|名稱)|skills?\b)", text)
]
emit(not skill_counts, "no install text states a number of skills", f"found={skill_counts!r}")

# Each row of the test record is filled in by one step, and the other way round
record_rows = re.findall(r"^\| (N[0-9] [^|]*[^| ]) +\|", checklist_text, re.MULTILINE)
recorded_steps = re.findall(r"紀錄的「(N[0-9] [^」]+)」", re.sub(r"\s+", " ", checklist_text))
emit(bool(record_rows) and record_rows == recorded_steps, "the test record has one row for each step that fills it in",
     f"rows={record_rows!r}, steps={recorded_steps!r}")

profile_text = documentation["profile contract"]
emit(
    "ls -d ~/.claude/plugins/cache" not in profile_text,
    "profile contract does not scan a Claude version cache",
)

documentation_paths = {
    "README.md": repo_root / "README.md",
    "AGENTS.md": repo_root / "AGENTS.md",
    "CHANGELOG.md": repo_root / "CHANGELOG.md",
    "profile contract": repo_root / "plugins" / expected_name / "references" / "profile-contract.md",
    "Codex installation e2e checklist": repo_root / "tests" / "e2e-checklist.md",
}
markdown_link_re = re.compile(r"(?<!!)\[[^\]]+\]\(([^)]+)\)")
for label, path in documentation_paths.items():
    broken: list[str] = []
    for match in markdown_link_re.finditer(documentation[label]):
        target = match.group(1).strip()
        if target.startswith("<") and target.endswith(">"):
            target = target[1:-1]
        target = target.split(maxsplit=1)[0]
        parsed = urlparse(target)
        if parsed.scheme or parsed.netloc or target.startswith("#"):
            continue
        relative_path = parsed.path
        if not relative_path:
            continue
        candidate = (path.parent / relative_path).resolve()
        if not candidate.exists():
            broken.append(target)
    emit(
        not broken,
        f"{label} relative Markdown links resolve",
        f"broken={broken!r}",
    )
PY
)
contract_exit=$?

if [ "$contract_exit" -ne 0 ]; then
  fail "native plugin JSON contract checker completed (exit=$contract_exit)"
  printf '%s\n' "$contract_output" >&2
else
  while IFS=$'\t' read -r outcome message; do
    [ -n "$outcome" ] || continue
    case "$outcome" in
      PASS) pass "$message" ;;
      FAIL) fail "$message" ;;
      *) fail "native plugin JSON contract checker emitted an invalid record: $outcome $message" ;;
    esac
  done <<< "$contract_output"
fi

# The native package targets the macOS/Xcode toolchain, whose system Python is
# still 3.9 on supported hosts.  Execute the exact embedded checker with that
# interpreter so newer developer Pythons cannot hide annotation incompatibility.
checker_source=$(python3 - "$0" <<'PY_SOURCE'
import re
import sys

script = open(sys.argv[1], encoding="utf-8").read()
found = re.search(r"^contract_output=[^\n]*\n(.*?)\nPY$", script, re.M | re.S)
if not found:
    raise SystemExit("embedded contract checker not found")
sys.stdout.write(found.group(1))
PY_SOURCE
)
checker_source_exit=$?

if [ "$checker_source_exit" -ne 0 ] || [ -z "$checker_source" ]; then
  fail "embedded native plugin checker source is extractable"
else
  pass "embedded native plugin checker source is extractable"

  if printf '%s\n' "$checker_source" | grep -Fq ' | None' \
    && ! printf '%s\n' "$checker_source" | grep -Fxq 'from __future__ import annotations'; then
    fail "embedded native plugin checker defers PEP 604 annotations for Python 3.9"
  else
    pass "embedded native plugin checker defers PEP 604 annotations for Python 3.9"
  fi

  system_python="${CODEX_MACOS_SYSTEM_PYTHON:-/usr/bin/python3}"
  if [ ! -x "$system_python" ]; then
    fail "macOS system Python is available for native checker compatibility (checked: $system_python)"
  else
    compatibility_output=$(printf '%s\n' "$checker_source" \
      | "$system_python" - "$REPO_ROOT" "$EXPECTED_NAME" "$EXPECTED_VERSION" 2>&1)
    compatibility_exit=$?
    if [ "$compatibility_exit" -eq 0 ]; then
      pass "macOS system Python executes the native plugin checker"
    else
      compatibility_reason=$(printf '%s\n' "$compatibility_output" | head -n 1)
      fail "macOS system Python executes the native plugin checker (exit=$compatibility_exit: $compatibility_reason)"
    fi
  fi
fi

# Release gate: the repository-local schema check pinned to the upstream
# plugin-creator `plugin-json-spec.md` (#24). The Codex plugin-creator
# validator is no longer consulted: Codex CLI stopped shipping it, and it never
# appeared in the upstream openai/skills history. The pinned repository, path,
# commit and file hash are recorded in the check itself.
SCHEMA_CHECK="$SCRIPT_DIR/lib/codex_plugin_schema.py"

# schema_gate_verdict <check> <repo-root> — prints "pass" or "fail: <reason>".
# A missing or unreadable check is a failure, never a skip.
schema_gate_verdict() {
  local check="$1" root="$2" output status reason
  if [ ! -r "$check" ]; then
    printf 'fail: pinned schema check is missing (%s)\n' "$check"
    return 0
  fi
  output=$(python3 -I "$check" "$root" 2>&1 </dev/null)
  status=$?
  if [ "$status" -eq 0 ]; then
    printf 'pass\n'
  else
    reason=$(printf '%s\n' "$output" | tr '\n' ' ' | sed 's/[[:space:]]*$//')
    printf 'fail: exit=%s: %s\n' "$status" "$reason"
  fi
}

# run_schema_gate <check> <repo-root> — the release gate: exactly one pass or
# one fail. The accounting test below calls it in a subshell.
run_schema_gate() {
  local verdict
  verdict=$(schema_gate_verdict "$1" "$2")
  if [ "$verdict" = "pass" ]; then
    pass "pinned schema check accepts the native package"
  else
    fail "pinned schema check accepts the native package (${verdict#fail: })"
  fi
}

# spec-example: tests / pinned schema accepts the repository manifests
run_schema_gate "$SCHEMA_CHECK" "$REPO_ROOT"

# One temporary root for the schema tests, checked and removed on exit.
schema_tmp=$(mktemp -d "${TMPDIR:-/tmp}/codex-plugin-schema.XXXXXX") || schema_tmp=""
if [ -n "$schema_tmp" ] && [ -d "$schema_tmp" ]; then
  trap 'rm -rf "$schema_tmp"' EXIT
else
  schema_tmp=""
  fail "temporary directory for the pinned schema tests"
fi

# spec-example: tests / the gate's failure is counted
# The gate's own fail must reach the fail count, so the script's exit status:
# run it in a subshell with fresh counters against a missing checker, a checker
# that exits 1 and one that exits 0, and read back the counts it left.
gate_stub_dir="$schema_tmp/gate-stubs"
# stub file | the spec table's name for it | failures added | passes added
GATE_STUBS='missing.py|missing|1|0
fails.py|exits 1|1|0
passes.py|exits 0|0|1'
if [ -n "$schema_tmp" ] && mkdir -p "$gate_stub_dir" \
    && printf 'import sys\nsys.exit(1)\n' >"$gate_stub_dir/fails.py" \
    && printf 'import sys\nsys.exit(0)\n' >"$gate_stub_dir/passes.py" \
    && [ -s "$gate_stub_dir/fails.py" ] && [ -s "$gate_stub_dir/passes.py" ]; then
while IFS='|' read -r stub _label expect_fail expect_pass; do
  counts=$(PASS_COUNT=0 FAIL_COUNT=0; run_schema_gate "$gate_stub_dir/$stub" "$REPO_ROOT" >/dev/null; printf '%s %s' "$FAIL_COUNT" "$PASS_COUNT")
  if [ "$counts" = "$expect_fail $expect_pass" ]; then
    pass "the gate adds $expect_fail fail and $expect_pass pass for a $stub checker"
  else
    fail "the gate adds $expect_fail fail and $expect_pass pass for a $stub checker (got fail pass = $counts)"
  fi
done <<<"$GATE_STUBS"
else
  fail "the gate-accounting fixtures could be written"
fi

# The spec's gate-accounting table must list exactly the stubs above (#42).
gate_table=$(python3 -I - "$REPO_ROOT/openspec/specs/tests/spec.md" <<'PY_GATE_TABLE'
import re
import sys
text = open(sys.argv[1], encoding="utf-8").read()
start = text.index("##### Example: the gate's failure is counted")
rows = []
for line in text[start:].splitlines()[1:]:
    if line.startswith("#"):
        break
    if line.strip().startswith("|"):
        rows.append([c.strip() for c in line.strip().strip("|").split("|")])
for row in rows[2:]:
    print("|".join(row))
PY_GATE_TABLE
)
if [ "$gate_table" = "$(cut -d'|' -f2- <<<"$GATE_STUBS")" ]; then
  pass "the spec's gate-accounting table lists exactly the stubs this test runs"
else
  fail "the spec's gate-accounting table lists exactly the stubs this test runs (spec: $(tr '\n' ';' <<<"$gate_table"))"
fi

# The gate must check the root it is given: the real checker on a broken copy
# adds one failure, where a gate that ignored its argument would pass (#42).
gate_broken_root="$schema_tmp/gate-broken-root"
if [ -n "$schema_tmp" ] && [ -r "$SCHEMA_CHECK" ] \
    && mkdir -p "$gate_broken_root/.codex-plugin" "$gate_broken_root/.agents/plugins" \
    && printf '{"name": "Not Kebab"}\n' >"$gate_broken_root/.codex-plugin/plugin.json" \
    && cp "$REPO_ROOT/.agents/plugins/marketplace.json" "$gate_broken_root/.agents/plugins/marketplace.json"; then
  counts=$(PASS_COUNT=0 FAIL_COUNT=0; run_schema_gate "$SCHEMA_CHECK" "$gate_broken_root" >/dev/null; printf '%s %s' "$FAIL_COUNT" "$PASS_COUNT")
  if [ "$counts" = "1 0" ]; then
    pass "the gate checks the root it is given (one failure for a broken copy)"
  else
    fail "the gate checks the root it is given (got fail pass = $counts for a broken copy)"
  fi
else
  fail "a broken copy for the gate's repo-root test could be written"
fi

# spec-example: codex-native-plugin / pinned schema check accepts the native manifest
if [ -r "$SCHEMA_CHECK" ] && [ -n "$schema_tmp" ]; then
  quiet_file="$schema_tmp/quiet-output"
  python3 -I "$SCHEMA_CHECK" "$REPO_ROOT" >"$quiet_file" 2>&1 </dev/null
  quiet_exit=$?
  if [ "$quiet_exit" -eq 0 ] && [ ! -s "$quiet_file" ]; then
    pass "pinned schema check exits 0 and prints nothing for the native manifest"
  else
    fail "pinned schema check exits 0 and prints nothing for the native manifest (exit=$quiet_exit, $(wc -c <"$quiet_file" | tr -d ' ') bytes)"
  fi
  python3 -I "$SCHEMA_CHECK" >/dev/null 2>&1 </dev/null
  usage_exit=$?
  if [ "$usage_exit" -eq 64 ]; then
    pass "pinned schema check exits 64 on a usage error"
  else
    fail "pinned schema check exits 64 on a usage error (got $usage_exit)"
  fi
  # An empty argument must not be read as the current directory (#42).
  empty_arg_exit=$(cd "$REPO_ROOT" && python3 -I "$SCHEMA_CHECK" "" >/dev/null 2>&1 </dev/null; printf '%s' "$?")
  if [ "$empty_arg_exit" -eq 64 ]; then
    pass "pinned schema check exits 64 on an empty repo-root argument"
  else
    fail "pinned schema check exits 64 on an empty repo-root argument (got $empty_arg_exit)"
  fi
fi

# spec-example: tests / missing schema check fails the contract test
missing_verdict=$(schema_gate_verdict "$REPO_ROOT/tests/lib/does-not-exist.py" "$REPO_ROOT")
# The verdict's status word decides, not a substring of a message that holds a path.
case "$missing_verdict" in
  "fail: pinned schema check is missing ($REPO_ROOT/tests/lib/does-not-exist.py)")
    pass "a missing schema check is reported as a failure naming the file" ;;
  *) fail "a missing schema check is reported as a failure naming the file (got: $missing_verdict)" ;;
esac

# spec-example: tests / pinned schema rejects a broken manifest
# Each case mutates a temporary copy of the two manifests and expects the
# given exit code and the field name in the output.
# absent_for <case> — a message the case must NOT print (the wording a fix replaced).
absent_for() {
  case "$1" in
    name-null) printf '%s' 'plugin.json name: required' ;;
    source-source-missing) printf '%s' 'source.source: must be local' ;;
    policy-installation-missing) printf '%s' 'policy.installation: must be one of' ;;
    policy-authentication-missing) printf '%s' 'policy.authentication: must be one of' ;;
  esac
}
SCHEMA_CASES=$(cat <<'CASES'
name-missing|1|plugin.json name:
name-not-kebab|1|plugin.json name:
name-trailing-newline|1|plugin.json name:
version-number|1|plugin.json version:
version-trailing-newline|1|plugin.json version:
version-non-ascii-digit|1|plugin.json version:
version-prerelease-leading-zero|1|plugin.json version:
keywords-string|1|plugin.json keywords:
undocumented-field|1|plugin.json skill:
skills-not-relative|1|plugin.json skills:
skills-dotdot|1|plugin.json skills:
default-prompt-four|1|plugin.json interface.defaultPrompt:
default-prompt-too-long|1|plugin.json interface.defaultPrompt:
screenshot-outside-assets|1|plugin.json interface.screenshots[0]:
screenshot-dotdot|1|plugin.json interface.screenshots[0]:
policy-installation-invalid|1|plugins[0].policy.installation:
policy-authentication-invalid|1|plugins[0].policy.authentication:
source-not-local|1|plugins[0].source.source:
source-path-not-relative|1|plugins[0].source.path:
source-path-dotdot|1|plugins[0].source.path:
category-missing|1|plugins[0].category:
source-path-missing|1|plugins[0].source.path:
version-core-leading-zero|1|plugin.json version:
version-build-invalid|1|plugin.json version:
name-uppercase|1|plugin.json name:
products-not-strings|1|plugins[0].policy.products:
default-prompt-at-limit|0|
version-prerelease-build-valid|0|
name-null|1|plugin.json name: must be string
source-source-missing|1|plugins[0].source.source: required
policy-installation-missing|1|plugins[0].policy.installation: required
policy-authentication-missing|1|plugins[0].policy.authentication: required
author-not-object|1|plugin.json author: must be object
interface-not-object|1|plugin.json interface: must be object
plugins-not-array|1|marketplace.json plugins: must be array
source-not-object|1|plugins[0].source: must be object
policy-not-object|1|plugins[0].policy: must be object
version-long-integer|1|plugin.json version: must be string
key-with-newline|1|plugin.json "x\nfake":
key-lone-surrogate|1|plugin.json "\ud800":
market-not-object|1|marketplace.json: must be a JSON object
plugin-not-object|1|plugin.json: must be a JSON object
author-undocumented|1|plugin.json author.twitter:
interface-undocumented|1|plugin.json interface.tagline:
market-undocumented|1|marketplace.json owner:
market-interface-undocumented|1|marketplace.json interface.tagline:
entry-undocumented|1|plugins[0].displayName:
source-undocumented|1|plugins[0].source.ref:
policy-undocumented|1|plugins[0].policy.visibility:
screenshot-not-png|1|plugin.json interface.screenshots[0]:
screenshot-no-file-name|1|plugin.json interface.screenshots[0]:
hooks-not-relative|1|plugin.json hooks:
mcp-servers-not-relative|1|plugin.json mcpServers:
apps-not-relative|1|plugin.json apps:
composer-icon-not-relative|1|plugin.json interface.composerIcon:
logo-not-relative|1|plugin.json interface.logo:
keywords-element-number|1|plugin.json keywords:
market-name-missing|1|marketplace.json name:
market-plugins-missing|1|marketplace.json plugins:
entry-not-object|1|marketplace.json plugins[0]: must be an object
entry-name-missing|1|plugins[0].name: required
entry-source-missing|1|plugins[0].source: required
entry-policy-missing|1|plugins[0].policy: required
plugin-duplicate-key|2|plugin.json: not JSON
plugin-deep-nesting|2|plugin.json: not JSON
plugin-infinity|2|plugin.json: not JSON
plugin-not-utf8|2|plugin.json: not JSON
plugin-unreadable|2|plugin.json: not JSON
plugin-not-json|2|plugin.json: not JSON
plugin-nan|2|plugin.json: not JSON
plugin-missing|2|plugin.json: missing
market-not-json|2|marketplace.json: not JSON
CASES
)
schema_cases_expected=$(printf '%s\n' "$SCHEMA_CASES" | grep -c .)
schema_cases_ran=0
if [ -n "$schema_tmp" ] && [ -r "$SCHEMA_CHECK" ]; then
  while IFS='|' read -r case_name expect_exit expect_field; do
    [ -n "$case_name" ] || continue
    case_root="$schema_tmp/case-$case_name"
    mkdir -p "$case_root/.codex-plugin" "$case_root/.agents/plugins"
    cp "$REPO_ROOT/.codex-plugin/plugin.json" "$case_root/.codex-plugin/plugin.json"
    cp "$REPO_ROOT/.agents/plugins/marketplace.json" "$case_root/.agents/plugins/marketplace.json"
    if ! python3 -I - "$case_root" "$case_name" <<'PY_MUTATE'
import json
import sys
from pathlib import Path

root, case = Path(sys.argv[1]), sys.argv[2]
plugin_path = root / ".codex-plugin" / "plugin.json"
market_path = root / ".agents" / "plugins" / "marketplace.json"
plugin = json.loads(plugin_path.read_text(encoding="utf-8"))
market = json.loads(market_path.read_text(encoding="utf-8"))
entry = market["plugins"][0]
if case == "name-missing":
    del plugin["name"]
elif case == "name-not-kebab":
    plugin["name"] = "Codex Pro"
elif case == "name-trailing-newline":
    plugin["name"] = "codex-pro\n"
elif case == "version-trailing-newline":
    plugin["version"] = "0.11.0\n"
elif case == "version-non-ascii-digit":
    plugin["version"] = "1.2.\u0663"
elif case == "version-prerelease-leading-zero":
    plugin["version"] = "1.2.3-01"
elif case == "skills-dotdot":
    plugin["skills"] = "./../skills/"
elif case == "screenshot-dotdot":
    plugin["interface"]["screenshots"] = ["./assets/../shot.png"]
elif case == "source-path-dotdot":
    entry["source"]["path"] = "./../outside"
elif case == "source-path-missing":
    del entry["source"]["path"]
elif case == "version-core-leading-zero":
    plugin["version"] = "01.2.3"
elif case == "version-build-invalid":
    plugin["version"] = "1.2.3+a_b"
elif case == "name-uppercase":
    plugin["name"] = "Codex-pro"
elif case == "products-not-strings":
    entry["policy"]["products"] = [1]
elif case == "version-prerelease-build-valid":
    plugin["version"] = "1.2.3-rc.1+build.5"
elif case == "name-null":
    plugin["name"] = None
elif case == "policy-installation-missing":
    del entry["policy"]["installation"]
elif case == "policy-authentication-missing":
    del entry["policy"]["authentication"]
elif case == "source-source-missing":
    del entry["source"]["source"]
elif case == "author-not-object":
    plugin["author"] = "someone"
elif case == "interface-not-object":
    plugin["interface"] = "x"
elif case == "plugins-not-array":
    market["plugins"] = "codex-pro"
elif case == "source-not-object":
    entry["source"] = "./plugins/codex-pro"
elif case == "policy-not-object":
    entry["policy"] = "AVAILABLE"
elif case == "version-long-integer":
    text = json.dumps(plugin)
    plugin_path.write_text(text.replace(json.dumps(plugin["version"]), "1" + "0" * 5000, 1), encoding="utf-8")
    market_path.write_text(json.dumps(market), encoding="utf-8")
    sys.exit(0)
elif case == "default-prompt-at-limit":
    plugin["interface"]["defaultPrompt"] = ["x" * 128]
elif case == "key-with-newline":
    plugin["x\nfake"] = "y"
elif case == "key-lone-surrogate":
    plugin_path.write_text(json.dumps(plugin)[:-1] + ', "\\ud800": "y"}', encoding="utf-8")
    sys.exit(0)
elif case == "market-not-object":
    market_path.write_text("[]", encoding="utf-8")
    sys.exit(0)
elif case == "plugin-infinity":
    plugin_path.write_text('{"name": "codex-pro", "version": Infinity}', encoding="utf-8")
    sys.exit(0)
elif case == "plugin-not-utf8":
    plugin_path.write_bytes(b'{"name": "\xff"}')
    sys.exit(0)
elif case == "plugin-unreadable":
    plugin_path.unlink()
    plugin_path.mkdir()
    sys.exit(0)
elif case == "author-undocumented":
    plugin["author"]["twitter"] = "x"
elif case == "interface-undocumented":
    plugin["interface"]["tagline"] = "x"
elif case == "market-undocumented":
    market["owner"] = "x"
elif case == "market-interface-undocumented":
    market.setdefault("interface", {})["tagline"] = "x"
elif case == "entry-undocumented":
    entry["displayName"] = "x"
elif case == "source-undocumented":
    entry["source"]["ref"] = "main"
elif case == "policy-undocumented":
    entry["policy"]["visibility"] = "x"
elif case == "screenshot-not-png":
    plugin["interface"]["screenshots"] = ["./assets/shot.jpg"]
elif case == "screenshot-no-file-name":
    plugin["interface"]["screenshots"] = ["./assets/.png"]
elif case == "hooks-not-relative":
    plugin["hooks"] = "hooks.json"
elif case == "mcp-servers-not-relative":
    plugin["mcpServers"] = "mcp.json"
elif case == "apps-not-relative":
    plugin["apps"] = "app.json"
elif case == "composer-icon-not-relative":
    plugin["interface"]["composerIcon"] = "assets/icon.png"
elif case == "logo-not-relative":
    plugin["interface"]["logo"] = "assets/logo.png"
elif case == "keywords-element-number":
    plugin["keywords"] = ["codex", 1]
elif case == "market-name-missing":
    del market["name"]
elif case == "market-plugins-missing":
    del market["plugins"]
elif case == "entry-not-object":
    market["plugins"] = ["codex-pro"]
elif case == "entry-name-missing":
    del entry["name"]
elif case == "entry-source-missing":
    del entry["source"]
elif case == "entry-policy-missing":
    del entry["policy"]
elif case == "plugin-duplicate-key":
    plugin_path.write_text('{"name": "Bad Name", "name": "codex-pro"}', encoding="utf-8")
    sys.exit(0)
elif case == "plugin-deep-nesting":
    # Python 3.14 bounds the parser by the stack size, not by a fixed depth: with a 16 MB stack it
    # reads 100000 levels. A million levels fit neither 8 MB nor 16 MB (#60).
    plugin_path.write_text("[" * 1000000 + "]" * 1000000, encoding="utf-8")
    sys.exit(0)
elif case == "plugin-not-object":
    plugin_path.write_text("[]", encoding="utf-8")
    sys.exit(0)
elif case == "plugin-nan":
    plugin_path.write_text('{"name": "codex-pro", "version": NaN}', encoding="utf-8")
    sys.exit(0)
elif case == "version-number":
    plugin["version"] = 1
elif case == "keywords-string":
    plugin["keywords"] = "codex"
elif case == "undocumented-field":
    plugin["skill"] = "./skills/"
elif case == "skills-not-relative":
    plugin["skills"] = "skills/"
elif case == "default-prompt-four":
    plugin["interface"]["defaultPrompt"] = ["a", "b", "c", "d"]
elif case == "screenshot-outside-assets":
    plugin["interface"]["screenshots"] = ["./shot.png"]
elif case == "policy-installation-invalid":
    entry["policy"]["installation"] = "MAYBE"
elif case == "source-not-local":
    entry["source"]["source"] = "git"
elif case == "category-missing":
    del entry["category"]
elif case == "default-prompt-too-long":
    plugin["interface"]["defaultPrompt"] = ["x" * 129]
elif case == "policy-authentication-invalid":
    entry["policy"]["authentication"] = "SOMETIMES"
elif case == "source-path-not-relative":
    entry["source"]["path"] = "plugins/codex-pro"
elif case == "plugin-not-json":
    plugin_path.write_text("not json", encoding="utf-8")
    sys.exit(0)
elif case == "plugin-missing":
    plugin_path.unlink()
    sys.exit(0)
elif case == "market-not-json":
    market_path.write_text("not json", encoding="utf-8")
    sys.exit(0)
else:
    sys.exit(f"unknown case {case}")
plugin_path.write_text(json.dumps(plugin), encoding="utf-8")
market_path.write_text(json.dumps(market), encoding="utf-8")
PY_MUTATE
    then
      fail "pinned schema negative case '$case_name' could be prepared"
      continue
    fi
    schema_cases_ran=$((schema_cases_ran + 1))
    case_out_file="$case_root.out"
    # 8 MB of stack where the system lets ulimit set it. Some Pythons on macOS keep 16 MB; a million levels do not
    # fit in that either, so plugin-deep-nesting gives the same result.
    ( ulimit -S -s 8192 2>/dev/null; exec python3 -I "$SCHEMA_CHECK" "$case_root" ) >"$case_out_file" 2>&1 </dev/null
    case_exit=$?
    case_output=$(cat "$case_out_file")
    case_absent=$(absent_for "$case_name")
    if [ "$expect_exit" -eq 0 ]; then
      if [ "$case_exit" -eq 0 ] && [ ! -s "$case_out_file" ]; then
        pass "pinned schema accepts '$case_name' (exit 0, no output)"
      else
        case_reason=$(printf '%s\n' "$case_output" | tr '\n' ' ' | sed 's/[[:space:]]*$//')
        fail "pinned schema accepts '$case_name' (expected exit 0 and no output; got exit $case_exit: $case_reason)"
      fi
    elif [ "$case_exit" -eq "$expect_exit" ] && grep -qF -- "$expect_field" <<<"$case_output" \
        && { [ -z "$case_absent" ] || ! grep -qF -- "$case_absent" <<<"$case_output"; }; then
      pass "pinned schema rejects '$case_name' (exit $expect_exit, names $expect_field)"
    else
      case_reason=$(printf '%s\n' "$case_output" | tr '\n' ' ' | sed 's/[[:space:]]*$//')
      fail "pinned schema rejects '$case_name' (expected exit $expect_exit naming $expect_field; got exit $case_exit: $case_reason)"
    fi
  done <<<"$SCHEMA_CASES"
elif [ -n "$schema_tmp" ]; then
  fail "pinned schema negative cases need the check file ($SCHEMA_CHECK)"
fi
if [ "$schema_cases_ran" -eq "$schema_cases_expected" ]; then
  pass "pinned schema negative cases all ran ($schema_cases_ran of $schema_cases_expected)"
else
  fail "pinned schema negative cases all ran (ran $schema_cases_ran of $schema_cases_expected)"
fi

# spec-example: tests / the case table matches the test
# The spec's Example table must list exactly the cases this test runs.
# read_case_table <spec-file> — the Example table as case|exit|output lines, or
# a line in capitals for each way the table is malformed.
read_case_table() {
  python3 -I - "$1" <<'PY_TABLE'
import re
import sys
text = open(sys.argv[1], encoding="utf-8").read()
start = text.index("##### Example: pinned schema rejects a broken manifest")
lines = []
out = []
blank_since_row = False
for line in text[start:].splitlines()[1:]:
    if line.startswith("#"):
        break
    if not line.strip():
        blank_since_row = bool(lines)
        continue
    if blank_since_row:
        out.append("TABLE SPLIT BY A BLANK LINE")
        blank_since_row = False
    lines.append(line.strip())
outer = lambda line: len(line) >= 2 and line.startswith("|") and line.endswith("|")
cells = lambda line: [c.strip() for c in line.strip("|").split("|")]
if len(lines) < 2 or not outer(lines[0]) or not outer(lines[1]) \
        or cells(lines[0])[:1] != ["Case in `tests/codex-plugin.sh`"] \
        or not all(re.fullmatch(r":?-+:?", c) for c in cells(lines[1])):
    out.append("TABLE HEADER OR SEPARATOR MISSING")
elif len(cells(lines[0])) != 3 or len(cells(lines[1])) != 3:
    out.append("TABLE HEADER AND SEPARATOR MUST HAVE THREE CELLS EACH")
for line in lines[2:]:
    if not outer(line):
        out.append("ROW WITHOUT OUTER PIPES: " + line)
        continue
    row = cells(line)
    m = len(row) == 3 and re.fullmatch(r"`([^`]+)`", row[0]) and re.fullmatch(r"\d", row[1]) \
        and re.fullmatch(r"`(.*)`", row[2])
    if not m:
        out.append("UNPARSEABLE ROW: " + line)
        continue
    out.append("|".join([row[0][1:-1], row[1], row[2][1:-1]]))
print("\n".join(out))
PY_TABLE
}
spec_table=$(read_case_table "$REPO_ROOT/openspec/specs/tests/spec.md")
if [ "$spec_table" = "$SCHEMA_CASES" ]; then
  pass "the spec's case table lists exactly the cases this test runs"
else
  fail "the spec's case table lists exactly the cases this test runs (diff: $(diff <(printf '%s\n' "$spec_table") <(printf '%s\n' "$SCHEMA_CASES") | grep '^[<>]' | head -3 | tr '\n' ' '))"
fi

# The table reader itself: malformed shapes must not read as a clean table (#42).
if [ -n "$schema_tmp" ]; then
  while IFS='|' read -r shape expect; do
    shape_file="$schema_tmp/table-$shape.md"
    {
      printf '%s\n\n' '##### Example: pinned schema rejects a broken manifest'
      printf '%s\n' '| Case in `tests/codex-plugin.sh` | Exit | Output names |'
      case "$shape" in
        separator-cell-count) printf '%s\n' '| --- | --- |' ;;
        *) printf '%s\n' '| --- | --- | --- |' ;;
      esac
      case "$shape" in
        no-outer-pipes) printf '%s\n' '`a` | 1 | `x:`' ;;
        *) printf '%s\n' '| `a` | 1 | `x:` |' ;;
      esac
      [ "$shape" = "blank-line-split" ] && printf '\n'
      printf '%s\n' '| `b` | 1 | `y:` |'
    } >"$shape_file"
    got=$(read_case_table "$shape_file" | grep -E '^[A-Z ]+(:|$)' | sed 's/:.*//' | tr '\n' ';')
    if [ "$got" = "$expect" ]; then
      pass "case-table shape '$shape' reads as '${expect:-clean}'"
    else
      fail "case-table shape '$shape' reads as '${expect:-clean}' (got: '$got')"
    fi
  done <<'SHAPES'
clean|
no-outer-pipes|ROW WITHOUT OUTER PIPES;
blank-line-split|TABLE SPLIT BY A BLANK LINE;
separator-cell-count|TABLE HEADER AND SEPARATOR MUST HAVE THREE CELLS EACH;
SHAPES
fi

# Every documented field rejects a value of the wrong type. The cases are
# generated from the checker's own *_FIELDS tables, so a field added to a table
# is covered without a new row here (#42).
if [ -n "$schema_tmp" ] && [ -r "$SCHEMA_CHECK" ]; then
  sweep=$(python3 -I -B - "$SCHEMA_CHECK" "$REPO_ROOT" "$schema_tmp/type-sweep" <<'PY_SWEEP' 2>&1
import contextlib
import importlib.util
import io
import json
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("schema", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
repo, work = Path(sys.argv[2]), Path(sys.argv[3])
plugin0 = json.loads((repo / ".codex-plugin/plugin.json").read_text(encoding="utf-8"))
market0 = json.loads((repo / ".agents/plugins/marketplace.json").read_text(encoding="utf-8"))
WRONG = {mod.STRING: 1, mod.OBJECT: "x", mod.STRINGS: "x", "array": "x"}
# (table, manifest, path to the object that holds the field, printed prefix)
TABLES = [
    (mod.PLUGIN_FIELDS, "plugin", [], "plugin.json "),
    (mod.AUTHOR_FIELDS, "plugin", ["author"], "plugin.json author."),
    (mod.INTERFACE_FIELDS, "plugin", ["interface"], "plugin.json interface."),
    (mod.MARKET_FIELDS, "market", [], "marketplace.json "),
    (mod.MARKET_INTERFACE_FIELDS, "market", ["interface"], "marketplace.json interface."),
    (mod.ENTRY_FIELDS, "market", ["plugins", 0], "marketplace.json plugins[0]."),
    (mod.SOURCE_FIELDS, "market", ["plugins", 0, "source"], "marketplace.json plugins[0].source."),
    (mod.POLICY_FIELDS, "market", ["plugins", 0, "policy"], "marketplace.json plugins[0].policy."),
]
ran, bad = 0, []
for table, which, path, prefix in TABLES:
    for field, kind in table.items():
        docs = {"plugin": json.loads(json.dumps(plugin0)), "market": json.loads(json.dumps(market0))}
        holder = docs[which]
        for step in path:
            if isinstance(step, str) and step not in holder:
                holder[step] = {}
            holder = holder[step]
        holder[field] = WRONG[kind]
        root = work / f"{ran}"
        (root / ".codex-plugin").mkdir(parents=True)
        (root / ".agents/plugins").mkdir(parents=True)
        (root / ".codex-plugin/plugin.json").write_text(json.dumps(docs["plugin"]), encoding="utf-8")
        (root / ".agents/plugins/marketplace.json").write_text(json.dumps(docs["market"]), encoding="utf-8")
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            code = mod.main(["codex_plugin_schema.py", str(root)])
        want = f"{prefix}{field}: must be {kind}"
        ran += 1
        if code != 1 or want not in buffer.getvalue().splitlines():
            bad.append(f"{want} (exit {code})")
print(f"ran={ran} bad={len(bad)}" + "".join(f"; {b}" for b in bad[:3]))
PY_SWEEP
)
  case "$sweep" in
    "ran="[1-9]*" bad=0") pass "every documented field rejects a value of the wrong type (${sweep%% bad=*})" ;;
    *) fail "every documented field rejects a value of the wrong type ($sweep)" ;;
  esac
fi

# The removed Codex validator also refused template placeholder text. The
# pinned upstream document has no such rule, so this is a codex-pro check and
# lives here, not in the schema check (#42): no string in either published
# manifest holds a `[TODO` marker.
placeholder_fields() {
  python3 -I - "$1" <<'PY_PLACEHOLDER'
import json
import sys
from pathlib import Path
root = Path(sys.argv[1])
def walk(value, where):
    if isinstance(value, str):
        if "[TODO" in value:
            print(where)
    elif isinstance(value, dict):
        for key, item in value.items():
            walk(item, f"{where}.{key}")
    elif isinstance(value, list):
        for index, item in enumerate(value):
            walk(item, f"{where}[{index}]")
for rel in (".codex-plugin/plugin.json", ".agents/plugins/marketplace.json"):
    walk(json.loads((root / rel).read_text(encoding="utf-8")), rel)
PY_PLACEHOLDER
}
placeholder_hits=$(placeholder_fields "$REPO_ROOT" 2>&1)
if [ -z "$placeholder_hits" ]; then
  pass "the published manifests hold no [TODO placeholder text"
else
  fail "the published manifests hold no [TODO placeholder text (in: $(tr '\n' ' ' <<<"$placeholder_hits"))"
fi
if [ -n "$schema_tmp" ] && [ -d "$schema_tmp/case-name-not-kebab" ]; then
  placeholder_root="$schema_tmp/placeholder"
  mkdir -p "$placeholder_root/.codex-plugin" "$placeholder_root/.agents/plugins"
  cp "$REPO_ROOT/.agents/plugins/marketplace.json" "$placeholder_root/.agents/plugins/marketplace.json"
  printf '{"name": "codex-pro", "description": "[TODO: describe the plugin]"}\n' >"$placeholder_root/.codex-plugin/plugin.json"
  placeholder_hits=$(placeholder_fields "$placeholder_root" 2>&1)
  if [ "$placeholder_hits" = ".codex-plugin/plugin.json.description" ]; then
    pass "a [TODO placeholder in a manifest copy is named by its field"
  else
    fail "a [TODO placeholder in a manifest copy is named by its field (got: $placeholder_hits)"
  fi
fi

# An unexpected error inside the checker exits 3, not 1 (the rule-violation code).
internal_exit=$(python3 -I -B - "$SCHEMA_CHECK" "$REPO_ROOT" <<'PY_INTERNAL' 2>/dev/null
import importlib.util
import sys
spec = importlib.util.spec_from_file_location("schema", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
def boom(*args):
    raise RuntimeError("injected")
mod.check_plugin = boom
code = mod.main(["codex_plugin_schema.py", sys.argv[2]])
print(f"exit={code}")
PY_INTERNAL
)
internal_exit=$(sed -n 's/^exit=//p' <<<"$internal_exit")
if [ "$internal_exit" = "3" ]; then
  pass "pinned schema check exits 3 on an unexpected error"
else
  fail "pinned schema check exits 3 on an unexpected error (got ${internal_exit:-none})"
fi
# The command line goes through the same wrapper: run a copy of the checker
# with an error injected into check_plugin and read the process exit status.
if [ -n "$schema_tmp" ] && python3 -I - "$SCHEMA_CHECK" "$schema_tmp/injected_check.py" <<'PY_INJECT' 2>/dev/null; then
import sys
src = open(sys.argv[1], encoding="utf-8").read()
anchor = "def check_plugin(plugin: dict, errors: list[str]) -> None:\n"
assert src.count(anchor) == 1
open(sys.argv[2], "w", encoding="utf-8").write(src.replace(anchor, anchor + "    raise RuntimeError('injected')\n"))
PY_INJECT
  python3 -I "$schema_tmp/injected_check.py" "$REPO_ROOT" >/dev/null 2>&1 </dev/null
  cli_exit=$?
  if [ "$cli_exit" -eq 3 ]; then
    pass "the checker's command line exits 3 on an unexpected error"
  else
    fail "the checker's command line exits 3 on an unexpected error (got $cli_exit)"
  fi
else
  fail "a copy of the checker with an injected error could be prepared"
fi
[ -n "$schema_tmp" ] && rm -rf "$schema_tmp"

report_summary "codex-plugin"
exit_code=$?
exit "$exit_code"
