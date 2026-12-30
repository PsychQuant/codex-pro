## Why

issue #12：檢核表安裝的是 `v0.11.0`，卻要求看到十一個 skill。0.11.0 的發版 commit 只有十個，照著做會在正確的安裝上失敗。有哪些 skill 由 commit 決定，文件和規格卻都寫死一個數字；規格寫的還是「ten skills」。

## What Changes

- 檢核表寫明：測哪個 tag，就用那個 tag 的 commit 裡的檢核表。N2 列出該 commit 的每一個 skill，不寫總數。
- `README.md` 與 `AGENTS.md` 的安裝說明不寫 skill 的總數，改寫依安裝的版本而定。
- `tests/codex-plugin.sh` 檢查 N2 列出的名稱與出貨的 skill 完全相同、安裝說明沒有寫總數、測試紀錄的每一列都有步驟會填。
- 規格把「ten」改成「每一個出貨的 skill」。

## Non-Goals

- 不改 generator、manifest 與任何 skill。
- 不替 0.8.0 到 0.11.0 補推 tag，那由維護者決定。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `codex-native-plugin`: 三條 requirement 的 skill 數改成「manifest 列出的每一個」。
- `tests`: 「Full bundle parity test」不寫數字；「Codex installation e2e checklist」加上檢核表屬於哪個 commit、切換版本與測試紀錄。

## Impact

- Affected specs: `codex-native-plugin`, `tests`
- Affected code:
  - Modified: README.md, AGENTS.md, CLAUDE.md, CHANGELOG.md, tests/e2e-checklist.md, tests/codex-plugin.sh, tests/codex-skills-parity.sh
  - New: (none)
  - Removed: (none)
