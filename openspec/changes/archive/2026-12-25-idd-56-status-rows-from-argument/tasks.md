## 1. 一個區塊印出全部的回答

- [x] 1.1 `tests/status.sh` 從出貨的 SKILL.md 取出唯一的 Bash 區塊，在每個案例的目錄執行，並比對結束碼與全部輸出；先看到案例失敗。驗證：`bash tests/status.sh`。
- [x] 1.2 Requirement「Status output is a markdown table of result file frontmatter summary」：掃描、建表與表頭合成一個以 `python3 -I -B -X utf8` 執行的程式。案例包括規格範例的三列、五種 producer、讀不出的 frontmatter、哪些檔案算結果檔、值與檔名的跳脫、空的欄位、專案裡與模組同名的檔案。驗證：`bash tests/status.sh`。
- [x] 1.3 Requirement「Status skill registration and argument parsing」：篩選值放在區塊的第一行。案例包括五個可用的值、不認得的值、沒有符合的檔案。驗證：`bash tests/status.sh`。
- [x] 1.4 Requirement「Status handles missing or empty .codex-pro/ as informational」：同一個程式印出兩段說明。案例包括目錄不存在、目錄是空的、只有 dotfile，以及每次執行都沒有改動任何檔案。驗證：`bash tests/status.sh`。
- [x] 1.5 移除 `scripts/generate-codex-skills.sh` 裡不再適用的替換規則，重新產生兩份 Codex bundle。驗證：`bash tests/codex-skills-parity.sh`。
