## 1. 第 2 輪驗證的修正

- [x] 1.1 Requirement「Producers label their requests」：十一種資料夾名稱在 bash 與 zsh 產生的標籤，與 xval 的相同，釘選的 `codex-call` 都接受。驗證：`bash tests/run.sh usage codex-runtime`。
- [x] 1.2 Requirement「A request is counted once」「Unknown is never zero」：依速度分開加總；沒說的速度是未知；過大的數字。驗證：`bash tests/run.sh usage`。
- [x] 1.3 Requirement「Account limits are shown beside the requests and never divided among them」：最高讀數在換窗口與缺讀數之後仍然記得。驗證：`bash tests/run.sh usage`。
- [x] 1.4 Requirement「Usage skill reads the journal and nothing else」「An exported report is private」：識別碼欄、空的 `--group`、控制字元。驗證：`bash tests/run.sh usage`。
- [x] 1.5 SKILL.md 寫明看不到的事；AGENTS.md 與規格的用途說明改成「經 `codex-call` 的請求」；還原封存時掉的追溯區塊。
