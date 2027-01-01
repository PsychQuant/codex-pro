## Why

issue #72 第 2 輪驗證：自動填入的專案名稱若像憑證開頭（例如資料夾叫 `sk-learn-demo`）或剛好是 32 個英數字，`codex-call` 會拒絕，請求送不出去。另外，依速度加總時看不出哪些只是要求過；最高讀數遇到中間換窗口就忘了。

## What Changes

- `--usage-project` 加上 `repo:` 開頭；名稱有被替換的字元時，後面接一段雜湊，讓不同資料夾分得開。`codex-visual-xval` 與其他 producer 用同一個規則。
- 依速度加總時，分開「服務端確認過」「只是要求過」「要求的與得到的不同」。兩邊都沒說時速度是未知。
- 同一窗口的最高讀數在換窗口與缺讀數之後仍然記得。
- 把已有的輸入檢查寫進規格。

## Non-Goals

- 不在請求前後主動讀額度；不記錄 app server 的輪次與重新連線。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `usage`: 標籤、讀取、計數、額度與匯出五項改寫。

## Impact

- Affected specs: `usage`
- Affected code:
  - New: (none)
  - Modified: plugins/codex-pro/skills/codex-usage/SKILL.md, plugins/codex-pro/skills/codex-usage/scripts/usage.swift, plugins/codex-pro/skills/codex-review/SKILL.md, plugins/codex-pro/skills/codex-adversarial-review/SKILL.md, plugins/codex-pro/skills/codex-rescue/SKILL.md, plugins/codex-pro/skills/codex-visual-xval/scripts/xval.py, AGENTS.md, tests/usage.py, tests/usage.sh, tests/codex-runtime.sh
  - Removed: (none)
