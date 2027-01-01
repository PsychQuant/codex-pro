## Why

issue #72 第 3 輪驗證：先用 `--speed` 篩選再加總時，仍把只是要求過的與確認過的加在一起；規格說兩個資料夾一定有兩個名稱，同名的資料夾卻共用一個。

## What Changes

- 用 `--speed` 篩選後加總，同樣把確認過與只是要求過的分開。
- 寫明同名資料夾共用一個專案標籤。
- 沒有結束紀錄的請求，一天之後不再算進 `open_requests`。
- 補寫兩種「沒有讀進來」的原因。

## Non-Goals

- 不把資料夾路徑寫進紀錄。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `usage`: 標籤、計數、未知值與額度四項改寫。

## Impact

- Affected specs: `usage`
- Affected code:
  - New: (none)
  - Modified: plugins/codex-pro/skills/codex-usage/SKILL.md, plugins/codex-pro/skills/codex-usage/scripts/usage.swift, plugins/codex-pro/skills/codex-visual-xval/scripts/xval.py, tests/usage.py, tests/usage.sh
  - Removed: (none)
