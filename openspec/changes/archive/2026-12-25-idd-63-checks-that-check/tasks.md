## 1. 沒有執行的檢查算失敗

- [x] 1.1 `tests/lib/assert.sh` 定義 `command_not_found_handle`，`tests/run.sh` 讀 `command not found` 那一行；`tests/run-dispatcher.sh` 加上 bash 4、bash 3.2、忽略 SIGTERM 與「別的程式印出同樣的字」四種 fixture
- [x] 1.2 比較文字的三個檢查函式少於三個引數時算失敗
- [x] 1.3 `tests/visual-xval.sh` 的契約檢查要收到完整的答案，兩項過時的性質照目前的 SKILL.md 改正
- [x] 1.4 `tests/verified.sh` 沒有子行程編號時算失敗
- [x] 1.5 `tests/lib/assert.sh` 做不出暫存目錄時在第一項檢查之前停下；`tests/run-dispatcher.sh` 有 `mktemp` 失敗的 fixture
- [x] 1.6 `tests/lib/assert.sh` 清掉 `GIT_DIR` 一類的變數；`tests/run-dispatcher.sh` 有這些變數指向別的 repository 的 fixture

## 2. static layer

- [x] 2.1 `bash -n` 涵蓋 bundle 產生器、runtime wrapper 與每個 skill 的腳本
- [x] 2.2 CI workflow 只接受可列印的 ASCII；跨行指令的每一種寫法都找得到

## 3. 補上的測試與文件

- [x] 3.1 `tests/setup.sh`：雜湊不符與不能執行的原生 wrapper、Check 3 不寫入檔案；`tests/status.sh`：審查列出的情況
- [x] 3.2 `tests/codex-plugin.sh`：pre-release 版本、名字帶數字的 skill、「11 skills」
- [x] 3.3 `tests` 規格、CHANGELOG、`README.md`、`tests/e2e-checklist.md`；`tests/e2e.sh` 沒有 `timeout` 時先說明；改正 #60 封存提案的 Impact 清單
