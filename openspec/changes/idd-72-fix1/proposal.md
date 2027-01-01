## Why

issue #72 第 1 輪驗證：三個 producer 沒有定義時間格式，含 `+08:00` 的標籤會讓 `codex-call` 拒絕送出；報表丟掉了當初要求的速度；而且沒有任何規格寫明記錄這件事本身，以及 CI 要跑 `usage` 這一層。

## What Changes

- producer 的 `<timestamp>` 固定用 UTC 的 `YYYYMMDDTHHMMSSZ`，並多帶 `--usage-project`。使用者說了 issue、輪次或席次時才帶那三個標籤，寫明允許的字元。
- 報表多一欄 `requested_speed`。表格在會誤讀時才多顯示 `account`、`speed_source` 與 `requested_speed`。
- 同一窗口的讀數倒退之後，以最高讀數為基準，所以退回去再回來不算用掉。
- 補上「記錄不影響呼叫」的要求，以及 CI 的 macOS 清單。

## Non-Goals

- 不改 `codex-call`。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `usage`: 新增記錄行為的要求；標籤、未知值、速度與額度四項改寫。
- `tests`: CI 的 macOS 層加上 `usage`。

## Impact

- Affected specs: `usage`, `tests`
- Affected code:
  - New: (none)
  - Modified: plugins/codex-pro/skills/codex-usage/SKILL.md, plugins/codex-pro/skills/codex-usage/scripts/usage.swift, plugins/codex-pro/skills/codex-review/SKILL.md, plugins/codex-pro/skills/codex-adversarial-review/SKILL.md, plugins/codex-pro/skills/codex-rescue/SKILL.md, plugins/codex-pro/skills/codex-visual-xval/scripts/xval.py, plugins/codex-pro/skills/codex-setup/SKILL.md, scripts/generate-codex-skills.sh, tests/usage.py, tests/usage.sh, tests/codex-runtime.sh, tests/visual-xval.sh, README.md, CLAUDE.md, CHANGELOG.md
  - Removed: (none)
