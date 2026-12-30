## Why

issue #31：`tests/*.sh` 的檢查多半寫成 `echo "$X" | grep -q PATTERN`，而這些腳本都開著 `pipefail`。`grep -q` 在第一個符合處就結束，還在寫的 `echo` 收到 SIGPIPE，整條 pipeline 因此失敗，儘管內容符合。要求「有」的檢查會無故失敗；要求「沒有」的檢查會在禁止的字出現時照樣通過。bash 的 `echo` 對 pipe 是一行寫一次，所以內容只有幾行時也會遇到，機器忙碌時（例如 CI 的 runner）更常見。

## What Changes

- `tests/` 底下每一處 pipe 到安靜 `grep` 的檢查都改成 here-string：`grep -q PATTERN <<<"$X"`。`pipefail` 保留，不加 helper。
- 三處把指令的輸出 pipe 給 `grep` 的檢查，先在同一個條件裡存成變數，指令失敗時條件照樣不成立。`tests/e2e.sh` 的四處先確認內容不是空的，`tests/static.sh` 以 `claude` 的替身核對它怎麼處理結果檔。
- `tests/static.sh` 新增檢查，掃描 `tests/` 底下的每一支 `*.sh`，指出每一處 pipe 到安靜 `grep` 的檔案與行號。它是防護，不是 shell parser：規格的表列出一定抓得到與一定不誤報的寫法，表以外的寫法不保證。
- 真的需要這種寫法的那一行，行尾要有 `# pipe-grep: allowed (<reason>)`。

## Non-Goals

- 不涵蓋 issue #43 列出的寫法，例如 `-m`、`-l`，以及 pipe 後面接群組。
- 不改出貨的 SKILL.md 裡 pipe 到安靜 `grep` 的寫法（`codex-review` 與 `codex-adversarial-review` 各有一處 `echo "$diff_out" | grep -qE …`）；那些區塊沒有開 `pipefail`。
- 不改 `| head -1` 這類只取值、不判斷結束碼的用法。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `tests`: 新增「檢查不得 pipe 到安靜的 grep」的 requirement，以及執行它的靜態檢查。
- `e2e-tests`: 結果檔讀不到時同樣以 5 結束；靜態測試只以 `claude` 的替身啟動 `tests/e2e.sh`。

## Impact

- Affected specs: `tests`, `e2e-tests`
- Affected code:
  - New: tests/lib/pipe_grep.py
  - Modified: tests/adversarial-review.sh, tests/cancel.sh, tests/codex-plugin.sh, tests/codex-skills-parity.sh, tests/config.sh, tests/e2e.sh, tests/lib/e2e-claude-print.sh, tests/result.sh, tests/review.sh, tests/static.sh, tests/verified.sh, CHANGELOG.md
  - Removed: (none)
