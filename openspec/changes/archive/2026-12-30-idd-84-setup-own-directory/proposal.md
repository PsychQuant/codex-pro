## Why

issue #84：`codex-setup` 的 Check 2 從本 skill 的目錄往上找 plugin 的 runtime。`SKILL_DIR` 是空的、或指到不存在的目錄時，往上找到的是檔案系統的根目錄或空字串，那裡沒有 wrapper，也沒有 manifest，看起來就像舊式副本。`PATH` 上有 `codex-call` 時，報告因此說 runtime 可用，但這個 plugin 的 runtime 根本沒有檢查。

## What Changes

- Check 2 先確認 `SKILL_DIR` 指到的目錄裡有 `SKILL.md`。沒有就印出 `skill directory not found path=...`，Status 是 ✗，不使用 `PATH` 上的 `codex-call`。Claude Code 版與 Codex 版相同。
- 規格寫明這個情況；scenario「All checks pass」寫明 token 檔的權限是 600，因為 644 會得到 ⚠。
- `tests/setup.sh` 對兩個版本各測：空字串、沒有設定、不存在的目錄、沒有 `SKILL.md` 的目錄。

## Non-Goals

- 舊式副本（有自己的目錄，沒有 wrapper，也沒有 manifest）仍可使用 `PATH` 上的 `codex-call`。
- 其他 skill 不改：它們找不到自己的目錄時，讀不到 `resolve_profile.py`，會停下。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `setup`: 找不到本 skill 的目錄時怎麼回報；全部通過的條件寫明權限。

## Impact

- Affected specs: `setup`
- Affected code:
  - Modified: plugins/codex-pro/skills/codex-setup/SKILL.md, scripts/generate-codex-skills.sh, skills/codex-setup/SKILL.md, .codex/skills/codex-setup/SKILL.md, tests/setup.sh, CHANGELOG.md
  - New: (none)
  - Removed: (none)
