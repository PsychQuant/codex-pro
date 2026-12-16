## Problem

issue #11 與 #38：`codex-batch` 的 script template 把使用者提供的值當成 shell 原始碼。輸出檔名 pattern 放在雙引號賦值裡，再經 `eval echo` 展開兩次；prompt 放在未加引號的 heredoc 裡；參考檔路徑、model、reasoning 放在雙引號賦值裡；chunk 名稱直接成為 `declare -A` 的原始碼。pattern 或 prompt 裡的 command substitution 會在執行產生出的 script 時被執行，pattern 也能把輸出寫到輸出目錄之外。同一個原因還造成正確性問題：LaTeX prompt 裡的 `$x$` 與反斜線會被 shell 改寫，送到 Codex 的 prompt 與使用者寫的不同，而且不報錯。

## Root Cause

template 把值填進會被 shell 解讀的位置（雙引號、未加引號的 heredoc、`eval`、陣列原始碼），沒有任何一處把值當資料。

## Proposed Solution

- Modified capability：`batch`（requirement「Batch script generation uses bundled template」）。
  - 每個 placeholder 都在單引號裡，值裡的單引號寫成 `'\''`。
  - prompt 改放在產生出的 script 旁的 `prompt-template.txt`，執行時讀入，只以字串替換處理 `${ch}` 與 `${chunk_name}` 兩個字面 token。這也避開了 heredoc 結束標記出現在 prompt 裡的問題。
  - 輸出檔名只替換 `${ch}`；結果必須是不含 `/` 的檔名，且不是既有的 symlink。chunk id 只接受字母、數字、點、底線、連字號。兩者都在任何 chunk 開始之前檢查。
  - 拿掉 `eval` 與 `declare -A`（後者順帶讓 script 能在 macOS 內建的 bash 3.2 執行，回歸測試因此能在維護者的機器上跑）。
  - 「與上游 byte-identical」的條文改寫：template 由本 repo 維護，sha256 pin 保留，用途改為「改 template 必須是刻意的」。
- Modified capability：`tests`（requirement「Static layer enforces structural invariants」）：pin 換成新的 hash，過期的範例 hash 一併更正，並寫明 `tests/batch.sh` 的行為測試。

## Non-Goals

- 不改 `codex exec --full-auto` 的呼叫方式與平行執行方式。
- 不處理 `/opt/homebrew/bin/codex` 寫死的路徑。

## Success Criteria

- `bash tests/batch.sh`：含 `$x$`、反斜線、反引號與 command substitution 的 prompt 原樣送到假的 `codex`；任何值裡的 command substitution 都沒有被執行；帶目錄的 pattern、不合法的 chunk id、symlink 輸出檔、缺少 prompt 檔各自讓 script 停下。

## Impact

- Affected code:
  - Modified: plugins/codex-pro/skills/codex-batch/references/script-template.sh, plugins/codex-pro/skills/codex-batch/SKILL.md, tests/batch.sh, tests/static.sh, README.md, CHANGELOG.md，以及兩份產生出的 bundle 副本
  - New: (none)
  - Removed: (none)
- Affected specs: openspec/specs/batch/spec.md, openspec/specs/tests/spec.md
