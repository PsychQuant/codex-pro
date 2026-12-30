## 1. 檢查先寫

- [x] 1.1 Requirement「Test checks do not pipe into a quiet grep」：`tests/static.sh` 以 `tests/lib/pipe_grep.py` 掃描 `tests/` 的每一支腳本；規格的每一列表格、一行兩處、引號與 here-document 裡的文字、讀不完的腳本各有測試。先看到掃描指出目前的每一處。驗證：`bash tests/static.sh`。
- [x] 1.2 `tests/static.sh` 確認 `pipefail` 開著，並以 256 KB 的內容各跑 20 次「有」與「沒有」的檢查，here-string 每次都對；舊寫法的失敗次數只印出來。驗證：`bash tests/static.sh`。

## 2. 改寫每一處

- [x] 2.1 每一處 pipe 到安靜 `grep` 的檢查都改成 here-string，各測試檔的通過數不變，掃描不再指出任何一處。驗證：`bash tests/static.sh` 與各測試檔。
- [x] 2.2 三處接在指令後面的檢查，條件在指令失敗時照樣不成立；`tests/e2e.sh` 的四處遇到空內容時不當成符合。驗證：讀 diff，`bash tests/review.sh`、`bash tests/adversarial-review.sh`、`bash tests/result.sh`、`bash -n tests/e2e.sh`。
- [x] 2.3 CHANGELOG 寫明改了什麼、檢查抓得到與抓不到什麼。驗證：讀過內容。
- [x] 2.4 第二、三輪審查後：規格只要求代替 pipe 的 here-string 在指令失敗時條件照樣不成立；`e2e-tests` 的 Requirement「e2e verifies result file structure and frontmatter markers per scenario」寫明結果檔讀不到時也以 5 結束；256 KB 的測試先確認內容的長度。驗證：`bash tests/static.sh`。
- [x] 2.5 第四輪審查後：Requirement「e2e verifies result file structure and frontmatter markers per scenario」改由測試核對，不再寫「無法執行檢查」：`tests/static.sh` 以 `claude` 的替身執行 `tests/e2e.sh`，核對結果檔不存在、讀不到、少了標題與沒有內容時的結束碼；Requirement「e2e is opt-in and excluded from default tests/run.sh」寫明這種執行不送出請求。驗證：`bash tests/static.sh`。
- [x] 2.6 第五輪審查後：`claude` 的替身改成匯出的函式，不再是暫存資料夾裡的程式，所以暫存資料夾不准執行程式、路徑含冒號或是相對路徑、或 `BASH_ENV` 改了 `PATH` 時，都不會啟動真的 `claude`；別的 skill 的結果檔也在時不會被當成結果；在 git hook 裡執行時，fixture 不寫進呼叫者的 repository；`tests/e2e.sh` 建不出暫存資料夾時以 3 結束。驗證：在這幾種環境下以會記錄呼叫的 `claude` 執行 `bash tests/static.sh`，沒有任何呼叫。
