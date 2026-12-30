## 1. 找不到本 skill 的目錄

- [x] 1.1 `tests/setup.sh`：兩個版本的 Check 2 在 `SKILL_DIR` 為空、沒有設定、不存在、或沒有 `SKILL.md` 時，都要說找不到目錄，不執行 `PATH` 上的 `codex-call`。先看到測試失敗。
- [x] 1.2 Requirement「Setup command produces structured readiness report」：Check 2 先確認目錄，表格加一列。驗證：1.1 的測試。
- [x] 1.3 scenario「All checks pass」寫明 mode 600。驗證：`tests/setup.sh` 的 passing environment 測試用 600 的檔案。
- [x] 1.4 重新產生兩份 Codex bundle，更新 `CHANGELOG.md`。驗證：`bash tests/codex-skills-parity.sh`、`bash tests/static.sh`。
