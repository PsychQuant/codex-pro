## 1. Template（Requirement: Batch script generation uses bundled template）

- [x] 1.1 placeholder 全部改成單引號；prompt 改由 `prompt-template.txt` 讀入；`replace_token`、`chunk_name_for`、`output_path_for` 取代 `eval echo`、heredoc 與 `declare -A`；chunk id 與輸出路徑在開始前檢查。
- [x] 1.2 SKILL.md 寫明填寫規則（單引號與 `'\''`、prompt 另存檔案、不得加回 `eval` 或未加引號的 heredoc）。
- [x] 1.3 重新產生兩份 bundle 副本。

## 2. 測試與 pin（Requirement: Static layer enforces structural invariants）

- [x] 2.1 `tests/batch.sh` 新增 template 的三項靜態檢查與五組行為案例（以假的 `codex` 執行產生出的 script）。
- [x] 2.2 `tests/static.sh` 與 `tests/batch.sh` 的 sha256 pin 換成新的值；spec 的範例 hash 更正。驗證：`bash tests/batch.sh` 24 pass / 0 fail，`bash tests/static.sh` 全部通過。
