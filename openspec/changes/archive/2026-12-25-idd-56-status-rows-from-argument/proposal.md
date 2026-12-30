## Why

issue #56：`codex-status` 的表格永遠沒有任何一列。建表的程式把檔案清單當成引數收下，卻從標準輸入讀；`python3 -` 的標準輸入就是程式本身，已經讀完，所以清單永遠是空的。`tests/status.sh` 跑的是另一份抄來的程式，看不出這個錯。

根源是 skill 拆成掃描、篩選、建表、表頭與兩段訊息，由模型自己組合，中間用 shell 變數傳值。每次 Bash 呼叫都是新的 shell，變數不會留下來；測試自己組合這些片段，也看不出組合時的錯。

## What Changes

- SKILL.md 只留一個 Bash 區塊。它掃 `.codex-pro/`、套用 `--skill`、讀 frontmatter，並印出全部的回答：表格，或是沒有結果檔時的說明。模型只填第一行的篩選值，再把輸出原樣當作回答。
- 區塊用 `python3 -I -B -X utf8` 執行：不從使用者的目錄載入模組，不留下 `__pycache__`，輸出在任何 locale 都是 UTF-8。
- 只列 `.codex-pro/` 裡的一般檔案，依檔名排序；`.codex-pro` 本身可以是 symlink。
- 檔案裡的值與檔名都不會改變表格：控制字元換成空白，反斜線與 `|` 會跳脫。空的欄位顯示 `—`，不再拿下一行當值。
- `--skill` 沒有符合的檔案時，印出一行說明。
- `tests/status.sh` 執行出貨的 SKILL.md 裡的那個區塊，並比對全部輸出。

## Non-Goals

- 不改表格的欄位、儲存格的寫法與讀不出 frontmatter 時的顯示。
- 不處理 `codex-result` 與 `codex-visual-xval` 的內嵌 Python，那是 issue #55。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `status`: 三項 requirement 改成描述單一區塊。「Status skill registration and argument parsing」寫明篩選值怎麼傳、五個可用的值，以及沒有符合的檔案時的說明；「Status output is a markdown table of result file frontmatter summary」寫明哪些檔案算結果檔、排序、跳脫與測試方式；「Status handles missing or empty .codex-pro/ as informational」改用同一個結果檔定義。

## Impact

- Affected specs: `status`
- Affected code:
  - Modified: plugins/codex-pro/skills/codex-status/SKILL.md, skills/codex-status/SKILL.md, .codex/skills/codex-status/SKILL.md, scripts/generate-codex-skills.sh, tests/status.sh, CHANGELOG.md
  - New: (none)
  - Removed: (none)
