## 1. 安裝時不讀專案的 uv 設定

- [x] 1.1 `tests/visual-xval.sh` 在有 `uv.toml` 的專案裡執行安裝，核對 `uv venv` 與 `uv pip install` 的目前資料夾；`~/.codex-pro` 不能用時不執行 `uv`。先看到兩項失敗。
- [x] 1.2 Requirement「Built-in SAM evidence」：`sam_env.sh` 在執行 `uv` 之前切換到 `~/.codex-pro`，切換不了就停下。驗證：1.1 的測試；另以真的 `uv` 與本機的套件伺服器確認修正前後的請求。
- [x] 1.3 重新產生兩份 Codex bundle，更新 `CHANGELOG.md`。驗證：`bash tests/codex-skills-parity.sh`、`bash tests/static.sh`。
