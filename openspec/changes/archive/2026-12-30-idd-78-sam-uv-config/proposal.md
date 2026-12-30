## Why

issue #78：安裝 SAM 環境的 `sam_env.sh install --yes` 在目前的資料夾執行 `uv`，而那是使用者的專案。`uv` 會讀目前資料夾與上層資料夾的 `uv.toml`、`pyproject.toml`，專案因此可以指定套件從哪裡下載。版本有鎖定，雜湊沒有，所以同版本的別的套件也會被接受。

## What Changes

- `sam_env.sh install --yes` 先切換到 `~/.codex-pro`，再執行 `uv`。使用者自己的設定（`~/.config/uv`、`UV_*` 變數）照常有效。
- 那個資料夾不能用時，在執行 `uv` 之前停下，回報 `install_failed`。
- `tests/visual-xval.sh` 在有 `uv.toml` 的專案裡執行安裝，核對 `uv` 每一步的目前資料夾。

## Non-Goals

- 不鎖定套件的雜湊。鎖定要為每個平台維護一份清單，另外評估。
- 不改變要安裝的套件、版本與下載量。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `visual-xval`: 「Built-in SAM evidence」寫明套件來源由使用者的設定決定，`uv` 在 `~/.codex-pro` 執行。

## Impact

- Affected specs: `visual-xval`
- Affected code:
  - Modified: plugins/codex-pro/skills/codex-visual-xval/scripts/sam_env.sh, skills/codex-visual-xval/scripts/sam_env.sh, .codex/skills/codex-visual-xval/scripts/sam_env.sh, tests/visual-xval.sh, CHANGELOG.md
  - New: (none)
  - Removed: (none)
