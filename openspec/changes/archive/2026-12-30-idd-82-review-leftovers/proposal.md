## Why

issue #82：#74 到 #77 的驗證沒有擋住合併的問題，但留下幾項小缺陷：`$` 沒有跳脫、放大輪的重試被一個本來就會重寫的檔案擋住、幾段說明與規格不符合程式，以及幾項修正拿掉之後沒有測試會失敗。

## What Changes

- `codex-status` 也跳脫 `$`；規格列出全部會跳脫的字元，並寫明連結顯示的文字就是目標。
- `codex-visual-xval`：沒有啟動的放大輪請求留下的 `prompt_zoom.md` 不再擋住下一次請求。SKILL.md 說明怎麼看 `--help` 失敗的原因、放大輪要先復原檔案才能再用，並更新 `ask` 核對的清單。
- `codex-setup` 的 Check 5 分開說明「profile 有錯」與「`python3` 不能執行」。
- 靜態測試也檢查以路徑啟動腳本的 `python3` 指令，以及三支共用程式的 `-X utf8`。
- 補上測試：帳本的每一筆紀錄、指到 run 之外的帳本鍵、使用者的檢查指令保留 `PYTHONPATH`、`--image` 的探測不讀錯誤輸出、大寫的 `WWW.`；`tests/visual-xval.sh` 不受呼叫者的 umask 影響；補上 scenario 標記與 CHANGELOG。

## Non-Goals

- 不阻止終端機程式自己加上的連結：它們在讀完 Markdown 之後才加，顯示的文字不變。
- 沒有登記在帳本裡的檔案仍不在放大輪之前核對（#68 的範圍）。
- 四份報告裡標為 Rejected 的項目不處理。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `status`: 要跳脫的字元、不含公式。
- `visual-xval`: 放大輪之前的核對、登入檢查之前執行的指令。
- `setup`: 登入方式無法判定時的說明。
- `tests`: 以路徑啟動的腳本也要有隔離的旗標。

## Impact

- Affected specs: `status`, `visual-xval`, `setup`, `tests`
- Affected code:
  - Modified: plugins/codex-pro/skills/codex-status/SKILL.md, plugins/codex-pro/skills/codex-setup/SKILL.md, plugins/codex-pro/skills/codex-visual-xval/SKILL.md, plugins/codex-pro/skills/codex-visual-xval/scripts/xval.py, the generated copies below skills/ and .codex/, tests/lib/inline_python.py, tests/setup.sh, tests/static.sh, tests/status.sh, tests/verified.sh, tests/visual-xval.sh, CHANGELOG.md
  - New: (none)
  - Removed: (none)
