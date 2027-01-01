## 1. 第 1 輪驗證的修正

- [x] 1.1 Requirement「Recording never costs the caller the reply」：六個請求同時寫、兩個專案；紀錄寫不進去；中斷與不完整的回覆。驗證：`bash tests/run.sh usage`。
- [x] 1.2 Requirement「Producers label their requests」：時間格式、專案名稱、選用的標籤、舊版的處理移到區塊之前。驗證：`bash tests/run.sh codex-runtime visual-xval`。
- [x] 1.3 Requirement「Unknown is never zero」「A request is counted once」「Account limits are shown beside the requests and never divided among them」：`requested_speed`、全部改名的用量、倒退後的基準、帳戶欄。驗證：`bash tests/run.sh usage`。
- [x] 1.4 Requirement「Continuous integration runs the automated layers」：清單加上 `usage`。驗證：`bash tests/run.sh static`。
- [x] 1.5 README、CLAUDE.md、`codex-setup` 與 SKILL.md 補上 `codex-usage` 的需求，以及沒算進去的兩個 skill。
