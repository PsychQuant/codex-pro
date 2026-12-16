## Problem

issue #15：Claude Code 版的 producer skill 從 PATH 找 `codex-call`，所以要另外安裝 `parallel-ai-agents` 才能用；同一個 plugin 的原生 Codex 版卻自帶 runtime。issue #8：契約第 4 節沒有告訴 external consumer `codex-call` 沒有穩定性保證，也沒有說該怎麼釘選與檢查。issue #25：`codex-setup` 的「ready」不包含 visual-xval 另外需要的東西。

## Root Cause

0.8.0 把釘選的 snapshot 與完整性 wrapper 放進 `plugins/codex-pro/runtime/`，但只有生成的原生 bundle 使用它；來源 skill 與 setup spec 保留了舊的 PATH 契約。setup 的檢查在 visual-xval 加入之前就定了。

## Proposed Solution

維護者的決定：#15 採 A（Claude Code 版改用自帶 runtime）；#25 另列 visual-xval 的前置需求，不影響其他 skill 的 ready。

- Modified capability `setup`（「Setup command produces structured readiness report」）：第二項檢查改為自帶 runtime 的 `--check`；帶 manifest 卻沒有 wrapper 是套件損毀，不退回 PATH。
- Added requirement `setup`（「Setup reports visual-xval prerequisites」）：Python 3.10、`sips` 與 sRGB 描述檔、`--image`、SAM 是否已安裝；不計入檢查數，不改總結句。
- Modified capability `codex-native-plugin`（「Skill-relative runtime resolution」）：來源 skill 以同一套規則解析（`runtime/` 與 `.claude-plugin/plugin.json`），generator 只改寫三處差異，殘留 Claude 套件字樣時失敗。
- 契約第 4 節補上：無穩定性保證、釘選、smoke check、失敗分類；不宣告 parallel-ai-agents 的最低版本（因為不再依賴）。

## Non-Goals

- 不改 `codex-call` 本身，也不凍結它的呼叫面（PsychQuant/parallel-ai-agents#35）。
- visual-xval 的 runtime 解析在 #27 的 change 裡處理。

## Success Criteria

- 三個 producer 的原生版產生結果與改動前逐位元相同。
- `bash tests/run.sh` 除了既有的一項 Linux 專屬失敗之外全部通過。

## Impact

- Affected code:
  - Modified: plugins/codex-pro/skills/codex-review/SKILL.md, plugins/codex-pro/skills/codex-rescue/SKILL.md, plugins/codex-pro/skills/codex-adversarial-review/SKILL.md, plugins/codex-pro/skills/codex-setup/SKILL.md, plugins/codex-pro/skills/codex-config/SKILL.md, plugins/codex-pro/skills/codex-status/SKILL.md, plugins/codex-pro/references/profile-contract.md, scripts/generate-codex-skills.sh, tests/setup.sh, tests/codex-runtime.sh, tests/codex-skills-parity.sh, README.md, AGENTS.md, CLAUDE.md, CHANGELOG.md，以及產生出的副本
  - New: (none)
  - Removed: (none)
- Affected specs: openspec/specs/setup/spec.md, openspec/specs/codex-native-plugin/spec.md
