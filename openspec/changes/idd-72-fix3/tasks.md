## 1. 第 3 輪驗證的修正

- [x] 1.1 Requirement「A request is counted once」：`--speed` 之後加總的分組。驗證：`bash tests/run.sh usage`。
- [x] 1.2 Requirement「Producers label their requests」：SKILL.md 說明同名資料夾；目前資料夾被刪掉時 xval 仍能標示。驗證：`bash tests/run.sh usage visual-xval`。
- [x] 1.3 Requirement「Account limits are shown beside the requests and never divided among them」「Unknown is never zero」：一天之後不算；兩種沒讀進來的原因。驗證：`bash tests/run.sh usage`。
- [x] 1.4 編譯有警告時測試層失敗。
