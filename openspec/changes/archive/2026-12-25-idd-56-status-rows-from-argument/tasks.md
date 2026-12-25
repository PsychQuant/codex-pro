## 1. 表格要有列

- [x] 1.1 Requirement「Status output is a markdown table of result file frontmatter summary」：`tests/status.sh` 從出貨的 SKILL.md 取出掃描、篩選、建表三個區塊執行，逐字比對規格範例的三列，並確認每個檔案剛好一列；先看到它失敗。
- [x] 1.2 其餘三種沒有列或列錯位的情況：分開執行、值裡有 `|` 或控制字元、`.codex-pro` 是 symlink。各有一個先失敗的案例。驗證：`bash tests/status.sh`。
- [x] 1.3 建表的程式改讀 `sys.argv[1]`，重新產生兩份 Codex bundle。驗證：`bash tests/status.sh`、`bash tests/codex-skills-parity.sh`。
