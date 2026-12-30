## 1. 安裝時不讀專案的 uv 設定

- [x] 1.1 `tests/visual-xval.sh` 在有 `uv.toml` 的專案裡執行安裝，核對 `uv venv` 與 `uv pip install` 的目前資料夾；不使用只能經由 `PATH` 的相對路徑找到的 `uv`。先看到測試失敗。
- [x] 1.2 Requirement「Built-in SAM evidence」：`sam_env.sh` 在執行 `uv` 之前切換到 `/`，並以完整路徑執行 `uv`。驗證：1.1 的測試；另以真的 `uv` 與本機的套件伺服器確認修正前後的請求。
- [x] 1.3 重新產生兩份 Codex bundle，更新 `CHANGELOG.md`。驗證：`bash tests/codex-skills-parity.sh`、`bash tests/static.sh`。
- [x] 1.4 第二輪審查後：`PATH` 中較前面的相對路徑也有 `uv` 時，使用後面以完整路徑找到的那一個；`CHANGELOG.md` 的清理步驟加上 `uv cache clean`。驗證：`bash tests/visual-xval.sh`。
