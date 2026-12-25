## Why

issue #56：`codex-status` 的表格永遠沒有任何一列。建表的程式把檔案清單當成引數收下，卻從標準輸入讀；`python3 -` 的標準輸入就是程式本身，已經讀完，所以清單永遠是空的。`tests/status.sh` 跑的是另一份抄來的程式，看不出這個錯。

## What Changes

- 建表的程式從 `sys.argv[1]` 讀檔案清單。
- `tests/status.sh` 不再抄一份邏輯：掃描、篩選、建表三個區塊，以及表頭與兩段訊息，都從出貨的 SKILL.md 取出來執行。
- 列真的印出來之後才看得到的三個問題一併處理：掃描與建表若分在兩次 Bash 呼叫執行，建表會停下並說明，不再印出沒有列的表格；檔案裡的 `|` 與控制字元不會改變表格；`.codex-pro` 本身是 symlink 時照樣列出。
- 規格寫明：表格的列來自掃描到的清單，每個檔案一列，而且測試要跑出貨的區塊。

## Non-Goals

- 不改表格的欄位、排序與每一種 skill 的摘要寫法。
- 不處理同一段程式沒有 `-I -B` 的問題，那是 issue #55。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `status`: 「Status output is a markdown table of result file frontmatter summary」加上列的來源與測試方式。

## Impact

- Affected specs: `status`
- Affected code:
  - Modified: plugins/codex-pro/skills/codex-status/SKILL.md, skills/codex-status/SKILL.md, .codex/skills/codex-status/SKILL.md, tests/status.sh, CHANGELOG.md
  - New: (none)
  - Removed: (none)
