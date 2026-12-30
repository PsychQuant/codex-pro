## 1. skill 清單屬於 commit

- [x] 1.1 Requirement「Codex installation e2e checklist」：`tests/codex-plugin.sh` 只看 N2 列出 skill 的那一步、檢查安裝說明沒有寫總數、比對測試紀錄的列與步驟；先看到它失敗。驗證：`bash tests/codex-plugin.sh`。
- [x] 1.2 改寫 `tests/e2e-checklist.md`、`README.md`、`AGENTS.md`、`CLAUDE.md`，讓 1.1 的檢查通過。驗證：`bash tests/codex-plugin.sh`。
- [x] 1.3 Requirement「Native Codex plugin manifest」「Complete generated Codex bundles」「Backward-compatible generator interfaces」「Full bundle parity test」：規格不寫 skill 數，`tests/codex-skills-parity.sh` 的既有檢查標上對應的 Example。驗證：`bash tests/codex-skills-parity.sh`。
