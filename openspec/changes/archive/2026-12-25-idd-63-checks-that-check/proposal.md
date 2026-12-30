## Why

#60 的驗證找到幾項「沒有檢查到卻算通過」的測試：呼叫不存在的檢查函式、讀別的程式的答案時對方中途停止、沒有記到行程編號就說它已經結束。測試若不能失敗，綠燈就沒有意義（#63）。

## What Changes

- 一個 layer 呼叫不存在的函式或指令時算失敗：bash 4 以上由 `tests/lib/assert.sh` 結束整個 layer，bash 3.2 由 `tests/run.sh` 讀 shell 印出的那一行判定；`tests/run-dispatcher.sh` 有對應的 fixture。
- 比較文字的檢查函式要收到三個引數，少了就算失敗。
- 做不出暫存目錄時，layer 在第一項檢查之前就停下。此前 `mktemp -d` 失敗會留下空字串，測試就把 fixture 寫進根目錄，而且繼續跑。
- 在 git hook 裡跑測試時，`GIT_DIR` 一類的變數指向呼叫者的 repository；現在 layer 一開始就清掉它們。此前 fixture 的 commit 與 `user.name` 會寫進那個 repository。
- `tests/visual-xval.sh` 的契約檢查要收到完整的答案；`tests/verified.sh` 沒有子行程編號時算失敗。
- `tests/static.sh` 的 `bash -n` 涵蓋 bundle 產生器、runtime wrapper 與每個 skill 的腳本；CI workflow 只接受可列印的 ASCII，並找出每一種跨行指令的寫法。
- `tests/codex-plugin.sh` 讀得懂 pre-release 版本的 tag、名字帶數字的 skill，與「11 skills」這種寫法；規格補上三項已經在檢查的性質。
- 補上 #12、#56、#57 最後一輪審查列出的測試缺口，並改正 #60 封存提案的 Impact 清單。

## Non-Goals

- 不改變任何 skill 的檢查結果或輸出格式。
- 不檢查 workflow 裡 `run` 以外的 key 是否跨行：那些內容由逐行比對涵蓋。
- `codex-setup` 對不能執行的 `python3` 的說明（#64）與 inline Python 的檢查（#55）由各自的 PR 處理，不在這裡。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `tests`: 沒有執行的檢查不算通過；`bash -n` 的範圍；CI workflow 的字元與跨行指令；檢核表的檢查。

## Impact

- Affected specs: `tests`
- Affected code:
  - Modified: .github/workflows/tests.yml, README.md, tests/codex-plugin.sh, tests/e2e-checklist.md, tests/lib/assert.sh, tests/lib/e2e-claude-print.sh, tests/run-dispatcher.sh, tests/run.sh, tests/setup.sh, tests/static.sh, tests/status.sh, tests/verified.sh, tests/visual-xval.sh, CHANGELOG.md, openspec/changes/archive/2026-12-25-idd-60-github-actions-suite/proposal.md
  - New: (none)
  - Removed: (none)
