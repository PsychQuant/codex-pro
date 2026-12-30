## Why

issue #60：repo 沒有 GitHub Actions workflow，`bash tests/run.sh` 只在有人手動執行時才跑，而它有一部分只能在 macOS 上執行。在雲端 session（Linux）完成的 PR 因此沒有那一部分的結果。維護者已決定：public repo 以 GitHub Actions 的標準 runner 驗證。

## What Changes

- 新增 `.github/workflows/tests.yml`：每個 PR 與每次 push 到 `main`，在標準的 Linux runner 上跑 `bash tests/run.sh`；標準的 macOS runner 只跑非 Mac 不可的部分：使用者會在 macOS 上執行的那些 layer（用系統內建的 bash 3.2 與 Python 3.9；`visual-xval` 需要 3.10，用 runner 自己的 Python），`static` 與 `codex-plugin` 各有一項檢查需要系統的 bash 或 Python；以及離線的 `bash tests/codex-runtime.sh --smoke`。token 只有讀取權，不使用任何 secret，不呼叫 Codex，不跑 `tests/e2e.sh`。
- `tests/static.sh` 檢查這個 workflow 的上述性質，改掉任何一項測試就失敗。
- `bash tests/run.sh <layer>...` 只跑指定的 layer；名稱不在清單裡就以 2 結束、一個都不跑。
- `codex-setup` 的 OAuth 檢查先用 `stat -c '%a'`、再用 `stat -f '%OLp'`。原本的順序在 GNU `stat` 上會先印出幾行檔案系統資訊，權限接在後面。
- `tests/verified.sh` 確認子程序消失時，改成最多等 15 秒，不再只在 1 秒後看一次。

## Non-Goals

- 不改 `tests/run.sh` 不帶參數時的 layer 清單與結束碼規則。
- 不設 branch protection，也不要求檢查通過才能合併；那是 repo 設定，由維護者決定。
- 不讓 producer skill 支援 Linux。

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `tests`: 新增 CI 在 Linux 與 macOS 上執行自動化 layer 的 requirement；測試入口的 requirement 加上只跑指定的 layer。
- `setup`: 新增 OAuth 檢查只回報權限本身的 requirement。

## Impact

- Affected specs: `tests`, `setup`
- Affected code:
  - New: .github/workflows/tests.yml
  - Modified: plugins/codex-pro/skills/codex-setup/SKILL.md, skills/codex-setup/SKILL.md, .codex/skills/codex-setup/SKILL.md, tests/run.sh, tests/run-dispatcher.sh, tests/lib/assert.sh, tests/setup.sh, tests/static.sh, tests/codex-plugin.sh, tests/codex-runtime.sh, tests/verified.sh, tests/visual-xval.sh, CHANGELOG.md, CLAUDE.md
  - Removed: (none)
