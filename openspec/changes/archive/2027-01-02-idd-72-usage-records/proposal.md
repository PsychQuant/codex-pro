## Why

issue #72：`codex-call` 讀得到服務端回報的用量，卻不留下來。並行的審查共用一個帳戶額度，事後沒有辦法知道哪一次請求用了多少。

紀錄由上游 `codex-call`（PsychQuant/parallel-ai-agents#164）寫：每次請求幾個不再改的小檔。這裡要做的是把它讀出來，並讓送請求的 skill 標明自己是哪一件工作。

## What Changes

- 新 skill `codex-usage`：一支 Swift 腳本讀 `~/.codex-call-usage/`，列出每次請求、依日期與任務等加總、匯出 CSV 或 JSON，並把帳戶額度在同一段時間的變化列在旁邊。
- 沒有資料庫。紀錄檔本身就是只增加、不修改的帳本，再匯入一份只會多出會過期、會衝突的副本。
- 沒有回報的數字一律是未知，不是 0；服務端用了不認得的欄位時，那一筆不算完整。
- 帳戶額度的變化只列出同時跑過幾次請求，不分給任何一次。
- re-vendor 帶有紀錄功能的 `codex-call`；`codex-review`、`codex-adversarial-review`、`codex-rescue`、`codex-visual-xval` 送請求時帶上工作名稱與結果檔名。
- 草稿 PR #73 的 `tools/usage_ledger.py`（Python 加 SQLite）不採用。

## Non-Goals

- 不估算費用，也不把額度換算成 token。
- 不讀 `codex exec` 的用量（`codex-batch`、`codex-verified`）：那是 Codex CLI 自己的紀錄。
- 補不回這個功能之前的請求。

## Capabilities

### New Capabilities

- `usage`: 用量紀錄的讀取、加總、匯出與帳戶額度的對照。

### Modified Capabilities

(none)

## Impact

- Affected specs: `usage`
- Affected code:
  - New: plugins/codex-pro/skills/codex-usage/SKILL.md, plugins/codex-pro/skills/codex-usage/scripts/usage.swift, tests/usage.sh, tests/usage.py
  - Modified: bin/codex-call, bin/codex-pro-call, plugins/codex-pro/runtime, references/codex-call-provenance.json, plugins/codex-pro/skills/codex-review/SKILL.md, plugins/codex-pro/skills/codex-adversarial-review/SKILL.md, plugins/codex-pro/skills/codex-rescue/SKILL.md, plugins/codex-pro/skills/codex-visual-xval/scripts/xval.py, scripts/codex-skills.manifest, scripts/codex-bundle-resources.manifest, scripts/generate-codex-skills.sh, tests/run.sh, .github/workflows/tests.yml, README.md, CLAUDE.md, AGENTS.md, CHANGELOG.md
  - Removed: (none)
