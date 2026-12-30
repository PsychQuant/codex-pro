## Why

issue #78：安裝 SAM 環境的 `sam_env.sh install --yes` 在目前的資料夾執行 `uv`，而那是使用者的專案。`uv` 會讀目前資料夾與上層資料夾的 `uv.toml`、`pyproject.toml`，專案因此可以指定套件從哪裡下載；電腦上沒有 Python 3.13 時，也可以指定 Python 從哪裡下載。版本有鎖定，雜湊沒有，所以同版本的別的套件也會被接受。

## What Changes

- `sam_env.sh install --yes` 先切換到 `/`，再執行 `uv`。`/` 之上沒有別的資料夾，所以專案就是家目錄、或家目錄在專案裡時，也不會讀到它的設定。使用者自己的設定（`~/.config/uv`、`UV_*` 變數）照常有效。
- `uv` 以完整路徑執行。只能經由 `PATH` 的相對路徑找到的 `uv` 是專案裡的程式，視為沒有安裝。
- SAM 的模型由環境裡的完整路徑載入，不再以名稱載入：載入時名稱會先被當成資料夾，專案裡的同名資料夾因此可以替換鎖定的模型。使用者的 `HF_HUB_CACHE` 與 `HUGGINGFACE_HUB_CACHE` 也不再決定模型的位置。
- `CHANGELOG.md` 說明曾經在不信任的專案裡安裝過的人要移除什麼。
- `tests/visual-xval.sh` 在有 `uv.toml` 的專案裡執行安裝，核對 `uv` 每一步的目前資料夾。

## Non-Goals

- 不鎖定套件的雜湊。鎖定要為每個平台維護一份清單，另外評估。
- 不改變要安裝的套件、版本與下載量。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `visual-xval`: 「Built-in SAM evidence」寫明套件來源由使用者的設定決定，`uv` 在 `/` 執行，模型由環境裡的路徑載入。

## Impact

- Affected specs: `visual-xval`
- Affected code:
  - Modified: plugins/codex-pro/skills/codex-visual-xval/scripts/sam_env.sh, plugins/codex-pro/skills/codex-visual-xval/scripts/sam_track.py, plugins/codex-pro/skills/codex-visual-xval/scripts/xval.py, skills/codex-visual-xval/scripts/sam_env.sh, skills/codex-visual-xval/scripts/sam_track.py, skills/codex-visual-xval/scripts/xval.py, .codex/skills/codex-visual-xval/scripts/sam_env.sh, .codex/skills/codex-visual-xval/scripts/sam_track.py, .codex/skills/codex-visual-xval/scripts/xval.py, tests/visual-xval.sh, CHANGELOG.md
  - New: (none)
  - Removed: (none)
