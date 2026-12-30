## 1. 安裝時不讀專案的 uv 設定

- [x] 1.1 `tests/visual-xval.sh` 在有 `uv.toml` 的專案裡執行安裝，核對 `uv venv` 與 `uv pip install` 的目前資料夾；不使用只能經由 `PATH` 的相對路徑找到的 `uv`。先看到測試失敗。
- [x] 1.2 Requirement「Built-in SAM evidence」：`sam_env.sh` 在執行 `uv` 之前切換到 `/`，並以完整路徑執行 `uv`。驗證：1.1 的測試；另以真的 `uv` 與本機的套件伺服器確認修正前後的請求。
- [x] 1.3 重新產生兩份 Codex bundle，更新 `CHANGELOG.md`。驗證：`bash tests/codex-skills-parity.sh`、`bash tests/static.sh`。
- [x] 1.4 第二輪審查後：`PATH` 中較前面的相對路徑也有 `uv` 時，使用後面以完整路徑找到的那一個；`CHANGELOG.md` 的清理步驟加上 `uv cache clean`。驗證：`bash tests/visual-xval.sh`。
- [x] 1.5 第三輪審查後：先切換到 `/`，才執行第一個由 `PATH` 找到的程式，所以專案裡的 `grep` 不能再決定用哪一個 `uv`，設了 `POSIXLY_CORRECT` 時也一樣；找 `uv` 只用 bash 內建的 `type -P`。驗證：`bash tests/visual-xval.sh` 在專案裡放了 `uv` 與 `grep`，並在 `PATH` 後面多放一個 `uv`，核對用的是前面那一個。
- [x] 1.6 Requirement「Built-in SAM evidence」：`sam_track.py` 與 `sam_env.sh --check` 由環境裡的路徑載入模型。驗證：`tests/visual-xval.sh` 在有同名資料夾的專案裡執行 `track`；另以真的 `transformers` 與 `torch` 確認載入的是哪一份。
- [x] 1.7 第四輪審查後：模型一律放在、也一律讀自 `sam-env`，`HF_HUB_CACHE` 與 `HUGGINGFACE_HUB_CACHE` 不能改變位置；測試裡的專案資料夾不再叫 `bin`，以免從 `/` 找到機器自己的 `uv`。驗證：`tests/visual-xval.sh` 設了這兩個變數，核對安裝、檢查與追蹤收到的位置。
